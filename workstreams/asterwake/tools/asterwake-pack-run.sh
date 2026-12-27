#!/usr/bin/env bash
# Inside the packer container (asterwake-pack.sh): upstream's linux-pack.sh setup, then the
# pack. Arguments are upstream's (the game file, then pack_android.py options such as
# -j 4 -J 6, --program 1, --out DIR).
#
# The container's Python is 3.12; the packer wants 3.14: its shader build runs one worker
# interpreter per core through concurrent.interpreters (and compression.zstd), which 3.12
# lacks - without them the shader build runs on one core for its Python half. So the
# packer's venv is made from a pinned python-build-standalone 3.14.11 (the pin the
# BananaNative community build carries; sha256 checked).
set -euo pipefail
PE=${NX_PACK_ENV:-$HOME/.local/share/asterwake/packer}
PYV=3.14.11
PYB=20261215
PYSHA=0d5e1d3b73331d78d11d2d8653f20fb6efb1ac2fac62845cd7fdd87dc2da2758
PY=$PE/python-$PYV
cd /w/src
linux/tools/linux-pack.sh setup
if ! python3 -c 'import concurrent.interpreters' 2>/dev/null; then
  if [ ! -x "$PY/bin/python3" ]; then
    curl -fsSL -o "$PE/python.tar.gz" \
      "https://github.com/astral-sh/python-build-standalone/releases/download/$PYB/cpython-$PYV%2B$PYB-aarch64-unknown-linux-gnu-install_only_stripped.tar.gz"
    echo "$PYSHA  $PE/python.tar.gz" | sha256sum -c - >/dev/null
    rm -rf "$PY.part"; mkdir "$PY.part"
    tar -xzf "$PE/python.tar.gz" -C "$PY.part" --strip-components=1; rm -f "$PE/python.tar.gz"
    rm -rf "$PY"; mv "$PY.part" "$PY"
  fi
  if [ ! "$PE/venv/bin/python" -ef "$PY/bin/python3" ]; then
    rm -rf "$PE/venv" "$PE/venv.part"
    "$PY/bin/python3" -m venv "$PE/venv.part"
    "$PE/venv.part/bin/python" -m pip -q install --only-binary :all: \
      "capstone==5.0.9" "lz4==4.4.5" "zbic==1.0.1.post1"
    mv "$PE/venv.part" "$PE/venv"
  fi
fi
# the library form (asterwake-bare.sh xlate-lib): SPIRV-Tools' shared library staged by it
if [ -f /w/home/share/libSPIRV-Tools-shared.so ]; then
  export SPIRV_VAL=/w/home/share/libSPIRV-Tools-shared.so
fi
exec linux/tools/linux-pack.sh "$@"
