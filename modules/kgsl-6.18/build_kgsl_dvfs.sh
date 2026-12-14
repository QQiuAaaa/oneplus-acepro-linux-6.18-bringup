#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DLKM=/mnt/c/op618_work/display_66align_20261213/vendor_dlkm_a_final.img
OUT_WIN=/mnt/c/op618_work/display_66align_20261213
WORK=/dev/shm/kgsl_dvfs_build

rm -rf "$WORK"
mkdir -p "$WORK/src" "$WORK/mnt"
cp -a /var/tmp/kgsl-6.18/. "$WORK/src/"
rm -f "$WORK/src"/*.o "$WORK/src"/*.ko "$WORK/src"/*.mod "$WORK/src"/*.mod.c "$WORK/src"/.*.cmd "$WORK/src"/modules.order "$WORK/src"/Module.symvers

echo "=== [1] Build msm_kgsl.ko from /var/tmp/kgsl-6.18 in RAM ==="
make -C "$KSRC" O="$KOUT" M="$WORK/src" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 \
    EXTRA_CFLAGS='-Wno-missing-prototypes -Wno-error -DCONFIG_QCOM_KGSL_IDLE_TIMEOUT=80 -DCONFIG_QCOM_KGSL_SORT_POOL=1 -DCONFIG_QCOM_KGSL_CONTEXT_DEBUG=1 -DCONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=1 -DCONFIG_QCOM_ADRENO_DEFAULT_GOVERNOR=\"msm-adreno-tz\" -I'"$WORK/src/include"' -I'"$WORK/src/include/uapi"' -I'"$WORK/src/compat_inc"' -I'"$KSRC/drivers/devfreq"' -include '"$WORK/src/kgsl_618_compat.h" \
    modules
llvm-strip --strip-debug "$WORK/src/msm_kgsl.ko"

echo "=== [2] Verify all imported CRCs ==="
python3 - "$KOUT/vmlinux.symvers" "$KOUT/Module.symvers" "$WORK/src/msm_kgsl.ko" <<'PY'
import sys, subprocess
vsv, msv, ko = sys.argv[1:]
syms = {}
for sv in (vsv, msv):
    with open(sv) as f:
        for line in f:
            p = line.strip().split('\t')
            if len(p) >= 2:
                syms[p[1]] = int(p[0], 16)
out = subprocess.check_output(['modprobe', '--show-modversions', ko], text=True)
lines = [l.strip().split() for l in out.splitlines() if l.strip()]
bad = [(p[1], p[0], hex(syms.get(p[1], -1))) for p in lines if p[1] not in syms or syms[p[1]] != int(p[0], 16)]
print(f"CRC check: total={len(lines)}, bad={len(bad)}")
if bad:
    print("BAD:", bad[:15])
    sys.exit(1)
print("CRC PASS")
PY

echo "=== [3] Function-level diff vs current live msm_kgsl.ko ==="
mount -o loop,ro "$DLKM" "$WORK/mnt"
python3 - "$WORK/mnt/lib/modules/msm_kgsl.ko" "$WORK/src/msm_kgsl.ko" <<'PY'
import sys, subprocess
def get_funcs(ko):
    out = subprocess.check_output(['llvm-nm', '--print-size', '--size-sort', ko], text=True)
    d = {}
    for l in out.splitlines():
        p = l.split()
        if len(p) == 4 and p[2] in ('t', 'T'):
            d[p[3]] = int(p[1], 16)
    return d
a, b = get_funcs(sys.argv[1]), get_funcs(sys.argv[2])
added = sorted(set(b) - set(a))
removed = sorted(set(a) - set(b))
changed = sorted((k, a[k], b[k]) for k in (set(a) & set(b)) if a[k] != b[k])
print(f"ADDED ({len(added)}): {added}")
print(f"REMOVED ({len(removed)}): {removed}")
print(f"CHANGED ({len(changed)}): {changed}")
PY
umount "$WORK/mnt"

cp "$WORK/src/msm_kgsl.ko" "$OUT_WIN/msm_kgsl_dvfs.ko"
sha256sum "$OUT_WIN/msm_kgsl_dvfs.ko"
ls -lh "$OUT_WIN/msm_kgsl_dvfs.ko"
rm -rf "$WORK"
