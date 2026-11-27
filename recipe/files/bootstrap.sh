#!/bin/bash
# Box check, glibc/CUDA header fix, patched Maya fork, engine build.
# Idempotent: safe to re-run.
set -u
MAYA_DIR="${MAYA_DIR:-/opt/maya}"
FORK="${FORK:-https://github.com/Encapsulate/project-maya.git}"
BRANCH="${BRANCH:-v100-iq1m}"
die() { echo "ERROR: $*" >&2; exit 1; }

echo "== 1/5 hardware and toolchain"
gpu=$(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>/dev/null | head -1)
[ -n "$gpu" ] || die "no NVIDIA GPU visible"
echo "   GPU: $gpu"
echo "$gpu" | grep -qi v100 || echo "   note: this recipe is tuned for a V100; continuing anyway"
ram=$(free -g | awk 'NR==2{print $2}')
[ "$ram" -ge 110 ] || die "need >= 110 GB RAM, have ${ram} GB"
command -v nvcc >/dev/null || die "no nvcc on PATH (install CUDA 12.8 or 12.9; CUDA 13 cannot build for Volta)"
nvcc --version | grep -q 'release 1[23]' || echo "   warning: unexpected nvcc version"
command -v g++-13 >/dev/null || die "g++-13 missing: sudo apt-get install -y g++-13"
command -v cmake >/dev/null && command -v ninja >/dev/null || die "cmake and ninja required"
python3 -c 'import sys,venv; sys.exit(0 if sys.version_info >= (3,10) else 1)' || die "python >= 3.10 with venv required"

echo "== 2/5 systemd-oomd"
if systemctl is-active --quiet systemd-oomd; then
  sudo systemctl stop systemd-oomd && echo "   stopped for the session (it kills the load otherwise)"
fi

echo "== 3/5 glibc / CUDA header fix"
H="/usr/include/$(gcc -dumpmachine)/bits/mathcalls.h"
if grep -q 'extern _Mdouble_ __MATH_PRECNAME (cospi,)' "$H" 2>/dev/null; then
  echo "   already patched"
else
  sudo cp -n "$H" "$H.bak-maya"
  sudo python3 - "$H" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
for fn in ("cospi", "sinpi", "rsqrt"):
    old = f"__MATHCALL_VEC ({fn},, (_Mdouble_ __x));"
    new = ("#ifdef __cplusplus\n"
           f"extern _Mdouble_ __MATH_PRECNAME ({fn},) (_Mdouble_ __x);\n"
           "#else\n" + old + "\n#endif")
    if old in s:
        s = s.replace(old, new)
p.write_text(s)
PY
  echo "   patched $H (backup: $H.bak-maya)"
fi

echo "== 4/5 the engine source (patched fork, branch $BRANCH)"
if [ -d "$MAYA_DIR/.git" ]; then
  git -C "$MAYA_DIR" fetch origin "$BRANCH" && git -C "$MAYA_DIR" checkout "$BRANCH" && git -C "$MAYA_DIR" pull --ff-only
else
  sudo mkdir -p "$MAYA_DIR" && sudo chown "$USER" "$MAYA_DIR"
  git clone -b "$BRANCH" "$FORK" "$MAYA_DIR" || die "clone failed"
fi

echo "== 5/5 build (about 8 minutes)"
cd "$MAYA_DIR" || die "cannot enter $MAYA_DIR"
./setup.sh --host-compiler g++-13 --no-start 2>&1 | tail -20
[ -x build/maya-ds4 ] || die "build did not produce build/maya-ds4"
echo
echo "engine: $MAYA_DIR/build/maya-ds4"
echo "next:  ./files/fetch-model.sh /path/with/120GB"
