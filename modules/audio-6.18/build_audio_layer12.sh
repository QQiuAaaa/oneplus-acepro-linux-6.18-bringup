#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DST=/var/tmp/audio-kernel-6.18
LOG=/dev/shm/audio_layer12.log

# Add MODULE_IMPORT_NS("DMA_BUF"); to dsp/msm_audio_ion.c
grep -q 'MODULE_IMPORT_NS("DMA_BUF")' "$DST/dsp/msm_audio_ion.c" || echo 'MODULE_IMPORT_NS("DMA_BUF");' >> "$DST/dsp/msm_audio_ion.c"

cat > "$DST/Kbuild" <<'EOF'
obj-y := ipc/ dsp/ soc/
EOF

make -k -C "$KSRC" O="$KOUT" M="$DST" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 \
    MODNAME=qti_audio AUDIO_ROOT="$DST" CONFIG_ARCH_WAIPIO=y \
    EXTRA_CFLAGS="-Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -I$DST/include -I$DST/include/uapi -I$DST/include/uapi/audio -I$DST/compat618/inc -include $DST/config/waipioautoconf.h -include $DST/compat618/audio_618_compat.h" \
    modules > "$LOG" 2>&1 || true

echo "=== Layer 1+2 (ipc + dsp + soc) errors ==="
grep -E ' error: |fatal error:|ERROR: modpost' "$LOG" | head -n 60 || true
echo "=== Built .ko so far ==="
find "$DST" -name '*.ko' | sort
