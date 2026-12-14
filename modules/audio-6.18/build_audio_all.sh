#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DST=/var/tmp/audio-kernel-6.18
LOG=/dev/shm/audio_all.log

# Add struct soc_multi_mixer_control (used by QTI 5.10 codecs) to audio_618_compat.h
cat > "$DST/compat618/audio_618_compat.h" <<'EOF'
#ifndef _AUDIO_618_COMPAT_H
#define _AUDIO_618_COMPAT_H
#include <linux/version.h>
#include <linux/string.h>
#ifndef strlcpy
#define strlcpy strscpy
#endif
struct soc_multi_mixer_control {
	int min, max, platform_max, count;
	unsigned int reg, rreg, shift, rshift, invert;
};
#endif
EOF

cat > "$DST/Kbuild" <<'EOF'
obj-y := ipc/ dsp/ soc/ asoc/ asoc/codecs/ asoc/codecs/lpass-cdc/ asoc/codecs/wsa883x/ asoc/codecs/wcd938x/
EOF

make -k -C "$KSRC" O="$KOUT" M="$DST" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 \
    MODNAME=qti_audio AUDIO_ROOT="$DST" CONFIG_ARCH_WAIPIO=y \
    EXTRA_CFLAGS="-Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -I$DST/include -I$DST/include/uapi -I$DST/include/uapi/audio -I$DST/compat618/inc -include $DST/config/waipioautoconf.h -include $DST/compat618/audio_618_compat.h" \
    modules > "$LOG" 2>&1 || true

echo "=== Total errors ==="
grep -c ' error: ' "$LOG" || true
echo "=== Unique errors ==="
grep -E ' error: |fatal error:|ERROR: modpost' "$LOG" | head -n 55 || true
echo "=== Built .ko count ==="
find "$DST" -name '*.ko' | sort
