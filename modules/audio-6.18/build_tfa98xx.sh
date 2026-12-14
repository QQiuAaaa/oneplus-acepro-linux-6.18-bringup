#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DST=/var/tmp/audio-kernel-6.18
OPLUS_AUD=/opt/op_src/vendor/oplus/kernel/audio
WORK=/dev/shm/tfa_build

rm -rf "$WORK"
mkdir -p "$WORK/tfa"
cp -a "$OPLUS_AUD/asoc/codecs/tfa98xx-v6/." "$WORK/tfa/"

# Fix 6.18 i2c_driver.probe (1 arg) / remove (void) in tfa98xx_v6.c
python3 - "$WORK/tfa/tfa98xx_v6.c" "$WORK/tfa/tfa_container_v6.c" "$WORK/tfa/tfa_dsp_v6.c" <<'PY'
import sys, re
from pathlib import Path

for fp in sys.argv[1:]:
    p = Path(fp)
    s = p.read_text()
    s = s.replace('strlcpy(', 'strscpy(')
    s = s.replace('PDE_DATA(', 'pde_data(')
    s = s.replace('FW_ACTION_HOTPLUG', 'FW_ACTION_UEVENT')
    s = s.replace('SND_SOC_DAIFMT_CBS_CFS', 'SND_SOC_DAIFMT_CBC_CFC')
    s = s.replace('SND_SOC_DAIFMT_MASTER_MASK', 'SND_SOC_DAIFMT_CLOCK_PROVIDER_MASK')
    s = s.replace('struct bin_attribute *', 'const struct bin_attribute *')
    s = s.replace('GPIOF_DIR_IN', '1')
    s = re.sub(r'devm_gpio_free\([^;]+\);', '/* devm auto-frees */', s)
    s = s.replace('SLAB_MEM_SPREAD', '0')
    # 6.18 i2c_driver remove returns void
    m = re.search(r'static int tfa98xx_i2c_remove\(struct i2c_client \*(\w+)\)', s)
    if m:
        idx = m.start()
        end = s.index('\n}\n', idx)
        body = s[idx:end+3].replace('static int tfa98xx_i2c_remove(', 'static void tfa98xx_i2c_remove(', 1)
        body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
        s = s[:idx] + body + s[end+3:]
    # 6.18 i2c_driver probe takes single arg (struct i2c_client *)
    s = re.sub(r'static int tfa98xx_i2c_probe\(struct i2c_client \*(\w+),\s*const struct i2c_device_id \*(\w+)\)',
               r'static int tfa98xx_i2c_probe(struct i2c_client *\1)', s)
    p.write_text(s)
PY

cat > "$WORK/tfa/Kbuild" <<EOF
obj-m := tfa98xx-v6_dlkm.o
tfa98xx-v6_dlkm-y := tfa98xx_v6.o tfa_container_v6.o tfa_dsp_v6.o tfa_init_v6.o
ccflags-y += -I$WORK/tfa -I$DST/include -I$DST/include/uapi -I$DST/compat618/inc -DCONFIG_SND_SOC_TFA98XX=1 -DOPLUS_ARCH_EXTENDS=1 -DOPLUS_FEATURE_SPEAKER_MUTE=1 -Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -Wno-implicit-fallthrough
EOF

make -C "$KSRC" O="$KOUT" M="$WORK/tfa" KBUILD_EXTRA_SYMBOLS="$DST/Module.symvers" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 modules
llvm-strip --strip-debug "$WORK/tfa/tfa98xx-v6_dlkm.ko"

python3 - "$KOUT/vmlinux.symvers" "$KOUT/Module.symvers" "$DST/Module.symvers" "$WORK/tfa/tfa98xx-v6_dlkm.ko" <<'PY'
import sys, subprocess
vsv, msv, lsv, ko = sys.argv[1:]
syms = {}
for sv in (vsv, msv, lsv):
    with open(sv) as f:
        for line in f:
            p = line.strip().split('\t')
            if len(p) >= 2:
                syms[p[1]] = int(p[0], 16)
out = subprocess.check_output(['modprobe', '--show-modversions', ko], text=True)
lines = [l.strip().split() for l in out.splitlines() if l.strip()]
bad = [(p[1], p[0], hex(syms.get(p[1], -1))) for p in lines if p[1] not in syms or syms[p[1]] != int(p[0], 16)]
if bad:
    print(f"CRC FAIL: tfa98xx-v6_dlkm.ko: {bad[:10]}")
    sys.exit(1)
print(f"CRC PASS: tfa98xx-v6_dlkm.ko ({len(lines)} imports)")
PY

cp "$WORK/tfa/tfa98xx-v6_dlkm.ko" /mnt/c/op618_work/display_66align_20261213/audio_kos/
sha256sum /mnt/c/op618_work/display_66align_20261213/audio_kos/tfa98xx-v6_dlkm.ko
rm -rf "$WORK"
