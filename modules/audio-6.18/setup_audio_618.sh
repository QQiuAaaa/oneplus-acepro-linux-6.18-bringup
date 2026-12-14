#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
SRC510=/opt/op_src/vendor/qcom/opensource/audio-kernel
DST=/var/tmp/audio-kernel-6.18

if [ ! -d "$DST" ]; then
  echo "=== Copying 5.10 audio-kernel to $DST ==="
  cp -a "$SRC510" "$DST"
  rm -rf "$DST/oplus"
fi

echo "=== Kbuild files ==="
cat "$DST/Kbuild"
echo "--- ipc/Kbuild ---"
cat "$DST/ipc/Kbuild" | head -n 45
echo "--- dsp/Kbuild ---"
cat "$DST/dsp/Kbuild" | head -n 65
echo "--- soc/Kbuild ---"
cat "$DST/soc/Kbuild" | head -n 55
