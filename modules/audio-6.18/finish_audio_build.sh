#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DST=/var/tmp/audio-kernel-6.18

# 1. Sync waipioautoconf.h with disabled unused codecs
sed -i -E 's|^#define CONFIG_SND_SOC_WCD937X.*|/* disabled */|g; s|^#define CONFIG_SND_SOC_MSM_HDMI_CODEC_RX.*|/* disabled */|g; s|^#define CONFIG_SND_SWR_HAPTICS.*|/* disabled */|g' "$DST/config/waipioautoconf.h"

# 2. Stub msm_gpio_mpm_wake_set in compat qcom-pinctrl.h
cat > "$DST/compat618/inc/linux/pinctrl/qcom-pinctrl.h" <<'EOF'
#ifndef _COMPAT_QCOM_PINCTRL_H
#define _COMPAT_QCOM_PINCTRL_H
#include <linux/types.h>
static inline int msm_gpio_mpm_wake_set(unsigned int gpio, bool on) { return 0; }
#endif
EOF

# 3. Clean & rebuild affected objects + MODPOST
rm -f "$DST/asoc/waipio.o" "$DST/asoc/codecs/msm-cdc-pinctrl.o"
make -C "$KSRC" O="$KOUT" M="$DST" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 \
    MODNAME=qti_audio AUDIO_ROOT="$DST" CONFIG_ARCH_WAIPIO=y \
    EXTRA_CFLAGS="-Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -I$DST/include -I$DST/include/uapi -I$DST/include/uapi/audio -I$DST/compat618/inc -include $DST/config/waipioautoconf.h -include $DST/compat618/audio_618_compat.h" \
    modules

echo "=== Stripping & CRC-verifying ALL built audio .ko modules ==="
mkdir -p /mnt/c/op618_work/display_66align_20261213/audio_kos
rm -f /mnt/c/op618_work/display_66align_20261213/audio_kos/*.ko
KOS=$(find "$DST" -name '*.ko' | sort)
for ko in $KOS; do
  llvm-strip --strip-debug "$ko"
  cp "$ko" /mnt/c/op618_work/display_66align_20261213/audio_kos/
done

python3 - "$KOUT/vmlinux.symvers" "$KOUT/Module.symvers" "$DST/Module.symvers" $KOS <<'PY'
import sys, subprocess
vsv, msv, lsv, *kos = sys.argv[1:]
syms = {}
for sv in (vsv, msv, lsv):
    with open(sv) as f:
        for line in f:
            p = line.strip().split('\t')
            if len(p) >= 2:
                syms[p[1]] = int(p[0], 16)
ok = True
for ko in kos:
    out = subprocess.check_output(['modprobe', '--show-modversions', ko], text=True)
    lines = [l.strip().split() for l in out.splitlines() if l.strip()]
    bad = [(p[1], p[0], hex(syms.get(p[1], -1))) for p in lines if p[1] not in syms or syms[p[1]] != int(p[0], 16)]
    if bad:
        print(f"CRC FAIL: {ko}: {bad[:5]}")
        ok = False
    else:
        print(f"CRC PASS: {ko.split('/')[-1]} ({len(lines)} imports)")
print(f"TOTAL AUDIO MODULES: {len(kos)}, ALL_PASS={ok}")
sys.exit(0 if ok else 1)
PY
