#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
SRC66=/opt/qcom66/kernel
OUT_WIN=/mnt/c/op618_work/display_66align_20261213
WORK=/dev/shm/haptics_build

rm -rf "$WORK"
mkdir -p "$WORK/inc/linux/qpnp" "$WORK/inc/linux/soc/qcom" "$WORK/inc/trace/events" "$WORK/src"

cp "$SRC66/include/linux/qpnp/qpnp-pbs.h" "$WORK/inc/linux/qpnp/"
cp "$SRC66/include/linux/soc/qcom/qcom_hv_haptics.h" "$WORK/inc/linux/soc/qcom/"
cat > "$WORK/inc/linux/soc/qcom/battery_charger.h" <<'EOF'
#ifndef _COMPAT_BATTERY_CHARGER_H
#define _COMPAT_BATTERY_CHARGER_H
#endif
EOF
cat > "$WORK/inc/trace/events/qcom_haptics.h" <<'EOF'
#ifndef _COMPAT_TRACE_QCOM_HAPTICS_H
#define _COMPAT_TRACE_QCOM_HAPTICS_H
#define trace_qcom_haptics_status(name, d0, d1) do {} while (0)
#define trace_qcom_haptics_play(en) do {} while (0)
#define trace_qcom_haptics_fifo_hw_status(a, b, c, d) do {} while (0)
#define trace_qcom_haptics_fifo_prgm_status(a, b, c) do {} while (0)
#endif
EOF

cp "$SRC66/drivers/soc/qcom/qpnp-pbs.c" "$WORK/src/"
cp "$SRC66/drivers/input/misc/qcom-hv-haptics.c" "$WORK/src/"
cp "$SRC66/drivers/input/misc/qcom-hv-haptics-debugfs.c" "$WORK/src/"

python3 - "$WORK/src/qcom-hv-haptics.c" "$WORK/src/qpnp-pbs.c" <<'PY'
import sys, re
p_hap, p_pbs = sys.argv[1], sys.argv[2]

s = open(p_hap).read()
# 1. Include linux/vmalloc.h
s = s.replace('#include <linux/slab.h>', '#include <linux/slab.h>\n#include <linux/vmalloc.h>', 1)
# 2. Linux 6.18 hrtimer_setup()
old_hr = """\thrtimer_init(&chip->hbst_off_timer, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
\tchip->hbst_off_timer.function = haptics_disable_hbst_timer;"""
new_hr = """\thrtimer_setup(&chip->hbst_off_timer, haptics_disable_hbst_timer,
\t\t      CLOCK_MONOTONIC, HRTIMER_MODE_REL);"""
assert old_hr in s, "hrtimer_init pattern not found"
s = s.replace(old_hr, new_hr, 1)
# 3. Linux 6.18 platform_driver.remove returns void
old_rem = "static int haptics_remove(struct platform_device *pdev)"
assert old_rem in s, "haptics_remove not found"
idx = s.index(old_rem)
end = s.index("\n}\n", idx)
rem_body = s[idx:end+3].replace(old_rem, "static void haptics_remove(struct platform_device *pdev)", 1)
rem_body = re.sub(r'\n\treturn 0;\n\}$', '\n}', rem_body)
s = s[:idx] + rem_body + s[end+3:]
open(p_hap, 'w').write(s)

# Check if qpnp-pbs.c has int remove
sp = open(p_pbs).read()
if 'static int qpnp_pbs_remove(' in sp:
    i2 = sp.index('static int qpnp_pbs_remove(')
    e2 = sp.index('\n}\n', i2)
    rb = sp[i2:e2+3].replace('static int qpnp_pbs_remove(', 'static void qpnp_pbs_remove(', 1)
    rb = re.sub(r'\n\treturn 0;\n\}$', '\n}', rb)
    sp = sp[:i2] + rb + sp[e2+3:]
    open(p_pbs, 'w').write(sp)
PY

cat > "$WORK/src/Kbuild" <<EOF
obj-m := qpnp-pbs.o qcom-hv-haptics.o
ccflags-y += -I$WORK/inc -DCONFIG_QPNP_PBS=1 -DCONFIG_INPUT_QCOM_HV_HAPTICS=1 -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable
EOF

make -C "$KSRC" O="$KOUT" M="$WORK/src" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 modules
llvm-strip --strip-debug "$WORK/src/qpnp-pbs.ko" "$WORK/src/qcom-hv-haptics.ko"

echo "=== Verify CRCs ==="
python3 - "$KOUT/vmlinux.symvers" "$KOUT/Module.symvers" "$WORK/src/Module.symvers" "$WORK/src/qpnp-pbs.ko" "$WORK/src/qcom-hv-haptics.ko" <<'PY'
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
        print(f"CRC FAIL: {ko}: {bad}")
        ok = False
    else:
        print(f"CRC PASS: {ko} ({len(lines)} imports)")
sys.exit(0 if ok else 1)
PY

cp "$WORK/src/qpnp-pbs.ko" "$OUT_WIN/qpnp-pbs.ko"
cp "$WORK/src/qcom-hv-haptics.ko" "$OUT_WIN/qcom-hv-haptics.ko"
sha256sum "$OUT_WIN/qpnp-pbs.ko" "$OUT_WIN/qcom-hv-haptics.ko"
ls -lh "$OUT_WIN/qpnp-pbs.ko" "$OUT_WIN/qcom-hv-haptics.ko"
rm -rf "$WORK"
