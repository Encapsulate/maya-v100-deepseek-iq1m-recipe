#!/bin/bash
# Install and enable the engine unit and the on-demand gateway.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
UNIT_DIR="$HOME/.config/systemd/user"
mkdir -p "$UNIT_DIR"

install -m 0644 "$HERE/maya-dsv41.service" "$UNIT_DIR/"
install -m 0755 "$HERE/maya-ondemand-gateway.py" /opt/maya/files/maya-ondemand-gateway.py 2>/dev/null || {
  sudo mkdir -p /opt/maya/files
  sudo install -m 0755 "$HERE/maya-ondemand-gateway.py" /opt/maya/files/maya-ondemand-gateway.py
}
install -m 0644 "$HERE/maya-gw.service" "$UNIT_DIR/"

systemctl --user daemon-reload
systemctl --user enable maya-dsv41.service maya-gw.service
systemctl --user start maya-gw.service

echo "installed: maya-dsv41 (engine, 8210), maya-gw (gateway, 8260)"
echo "the gateway starts the engine on the first request; expect a 2-5 minute load"
echo "verify with: $HERE/verify.sh"
