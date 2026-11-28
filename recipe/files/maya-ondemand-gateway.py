#!/usr/bin/env python3
"""On-demand front for Project Maya.

Maya copies ~100 GB of experts into RAM on every start, so a cold pick used to
answer with a connection error. This fronts the unit on a stable port, starts it
when a request arrives and holds the request until /health says ok, then proxies.

Unlike ctx-reload-gateway it never restarts for a context change: Maya's window
is fixed in maya-ds4.json, so the picker's 16K/32K/64K entries are client-side
limits only.

Usage: maya-ondemand-gateway.py --listen 8260 --unit maya-dsv41 --backend 8210
"""
from __future__ import annotations

import argparse
import http.client
import json
import os
import pathlib
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOCK = threading.Lock()
STATE = {"note": None}
UNIT = ""
BACKEND = 0
CONFLICTS: list[str] = []
RESERVE_MIB = 26000
BUS = f"unix:path=/run/user/{os.getuid()}/bus"
LOAD_TIMEOUT = 900.0


def dbus(verb: str) -> None:
    subprocess.run(
        ["dbus-send", "--session", "--print-reply", "--dest=org.freedesktop.systemd1",
         "/org/freedesktop/systemd1", f"org.freedesktop.systemd1.Manager.{verb}",
         f"string:{UNIT}.service", "string:replace"],
        env={**os.environ, "DBUS_SESSION_BUS_ADDRESS": BUS},
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120, check=False,
    )


def healthy(timeout: float = 2.0) -> bool:
    end = time.time() + timeout
    ticks = 0
    while time.time() < end:
        ticks += 1
        if ticks % 5 == 0:
            state = subprocess.run(["systemctl", "--user", "is-active", UNIT],
                                   text=True, capture_output=True, timeout=10).stdout.strip()
            if state == "failed":
                return False
        try:
            conn = http.client.HTTPConnection("127.0.0.1", BACKEND, timeout=3)
            conn.request("GET", "/health")
            body = conn.getresponse().read().decode("utf-8", "replace")
            conn.close()
            if '"ok"' in body:
                return True
        except (OSError, http.client.HTTPException):
            pass
        if time.time() < end:
            time.sleep(2)
    return False


def gpu_pids() -> dict[int, int]:
    """pid -> MiB for every process holding the GPU."""
    try:
        out = subprocess.run(["nvidia-smi", "--query-compute-apps=pid,used_memory",
                              "--format=csv,noheader,nounits"],
                             text=True, capture_output=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return {}
    found = {}
    for line in out.splitlines():
        bits = [b.strip() for b in line.split(",")]
        if len(bits) >= 2 and bits[0].isdigit():
            try:
                found[int(bits[0])] = int(bits[1])
            except ValueError:
                pass
    return found


def is_maya(pid: int) -> bool:
    try:
        cmd = pathlib.Path(f"/proc/{pid}/cmdline").read_bytes()
    except OSError:
        return False
    return b"maya-ds4" in cmd


def others_holding() -> int:
    """MiB held by everything that is not this model."""
    return sum(mib for pid, mib in gpu_pids().items() if not is_maya(pid))


def kill_others() -> None:
    """Clear the card: stop known units, then kill any remaining GPU tenant."""
    for unit in CONFLICTS:
        subprocess.run(["systemctl", "--user", "stop", unit], capture_output=True, timeout=150)
    # Strata workers are spawned by a serve.server terminal, not a unit.
    for pattern in ("strata-dsv41 --serve", "/strata/terminal/.*serve.server"):
        subprocess.run(["pkill", "-f", pattern], capture_output=True, timeout=30)
    strays = [pid for pid in gpu_pids() if not is_maya(pid)]
    for sig in ("TERM", "KILL"):
        if not strays:
            break
        subprocess.run(["kill", f"-{sig}", *map(str, strays)], capture_output=True, timeout=30)
        time.sleep(4)
        strays = [pid for pid in gpu_pids() if not is_maya(pid)]


def evict() -> None:
    kill_others()


def free_vram(need_mib: int, timeout: float = 90.0) -> None:
    end = time.time() + timeout
    while time.time() < end:
        try:
            out = subprocess.run(["nvidia-smi", "--query-gpu=memory.total,memory.used",
                                  "--format=csv,noheader,nounits"],
                                 text=True, capture_output=True, timeout=10).stdout.strip()
            if out:
                total, used = (int(x) for x in out.splitlines()[0].split(","))
                if total - used >= need_mib:
                    return
        except (OSError, ValueError, subprocess.SubprocessError):
            return
        time.sleep(2)


def ensure() -> None:
    """Guarantee a clean card, then a healthy backend on it.

    The engine plans its VRAM split once, at load, so a tenant that appeared
    after the last load costs expert cache until the next restart. Whenever
    something else holds the card the model is restarted onto the freed space,
    so it always gets the whole GPU.
    """
    with LOCK:
        held = others_holding()
        healthy_now = healthy(2)
        if healthy_now and held < 1024:
            return
        STATE["note"] = "clearing the GPU" if held else "starting the model"
        sys.stderr.write(f"[maya-gw] clearing {held} MiB of tenants, then loading\n")
        sys.stderr.flush()
        try:
            evict()
            free_vram(28000)
            if healthy_now:
                # replan onto the space the tenants were holding
                dbus("StopUnit")
                time.sleep(4)
                free_vram(28000)
            dbus("StartUnit")
            if not healthy(LOAD_TIMEOUT):
                sys.stderr.write("[maya-gw] backend did not become healthy\n")
        finally:
            STATE["note"] = None


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def _send_json(self, code: int, payload: dict) -> None:
        blob = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(blob)))
        self.end_headers()
        self.wfile.write(blob)

    def do_GET(self):
        if self.path.startswith("/gw-status"):
            self._send_json(200, {"healthy": healthy(1), "note": STATE["note"]})
            return
        # probes (the portal's bench and assistant pages) wake the model too
        if self.path.startswith(("/health", "/v1/models")):
            ensure()
        self._proxy("GET", None)

    def do_POST(self):
        length = int(self.headers.get("content-length") or 0)
        raw = self.rfile.read(length) if length else b""
        ensure()
        self._proxy("POST", raw)

    def _proxy(self, method: str, raw: bytes | None):
        try:
            conn = http.client.HTTPConnection("127.0.0.1", BACKEND, timeout=3600)
            headers = {k: v for k, v in self.headers.items()
                       if k.lower() not in ("host", "content-length", "connection")}
            conn.request(method, self.path, body=raw, headers=headers)
            resp = conn.getresponse()
        except OSError as exc:
            self._send_json(503, {"error": {"message": f"backend unavailable: {exc}"}})
            return
        self.send_response(resp.status)
        for key, value in resp.getheaders():
            if key.lower() not in ("transfer-encoding", "content-length", "connection"):
                self.send_header(key, value)
        self.send_header("transfer-encoding", "chunked")
        self.end_headers()
        try:
            while True:
                chunk = resp.read(8192)
                if not chunk:
                    break
                self.wfile.write(b"%x\r\n" % len(chunk) + chunk + b"\r\n")
                self.wfile.flush()
            self.wfile.write(b"0\r\n\r\n")
            self.wfile.flush()
        except OSError:
            pass
        finally:
            conn.close()


def main() -> int:
    global UNIT, BACKEND, CONFLICTS, RESERVE_MIB
    ap = argparse.ArgumentParser()
    ap.add_argument("--listen", type=int, required=True)
    ap.add_argument("--unit", required=True)
    ap.add_argument("--backend", type=int, required=True)
    ap.add_argument("--conflicts", default="")
    ap.add_argument("--reserve-mib", type=int, default=26000)
    a = ap.parse_args()
    UNIT, BACKEND = a.unit, a.backend
    CONFLICTS = [u.strip() for u in a.conflicts.split(",") if u.strip()]
    RESERVE_MIB = a.reserve_mib
    ThreadingHTTPServer(("127.0.0.1", a.listen), Handler).serve_forever()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
