#!/bin/bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/sbin:/usr/bin:/bin
source=/var/tmp/android17-6.18
work=/var/tmp/cape-charging-report-20261212
output=/mnt/c/op618_work/display_compat_rollback_20261212
baseline=$output/vendor_dlkm_6.18_wifi_bt_keys_20261212.img
candidate=$work/vendor_dlkm_charging_report.img
mkdir -p "$work/base" "$work/candidate"
cleanup() {
    if mountpoint -q "$work/candidate"; then umount "$work/candidate"; fi
    if mountpoint -q "$work/base"; then umount "$work/base"; fi
}
trap cleanup EXIT
printf '%s  %s\n' bbcd0c48d4ae9f086806981df2c565cee6026c2f2d6e4a5da6558735584357c1 "$baseline" | sha256sum -c -
mount -t ext4 -o loop,ro,noload "$baseline" "$work/base"
python3 - "$work" <<'PY'
from pathlib import Path
import subprocess
import sys

work = Path(sys.argv[1])
needed = {
    'pmic_glink_write', 'pmic_glink_register_client',
    'pmic_glink_unregister_client', 'qcom_register_ssr_notifier',
}
providers = {}
for name in ('pmic_glink', 'qcom_common'):
    module = work / 'base/lib/modules' / (name + '.ko')
    text = subprocess.check_output(['modprobe', '--show-exports', module], text=True)
    for line in text.splitlines():
        crc, symbol = line.split()
        if symbol in needed:
            providers[symbol] = f'{crc}\t{symbol}\t{name}\tEXPORT_SYMBOL_GPL\t\n'
assert set(providers) == needed, (set(providers), needed)
(work / 'providers.symvers').write_text(''.join(providers.values()))
PY
install -m 755 /mnt/c/op618_work/cape_charging_modpost_20261212.sh "$work/modpost-with-providers.sh"
make -C "$source" O="$source/out-gki" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j8 \
    MODPOST="$work/modpost-with-providers.sh" \
    drivers/power/oplus/v1/oplus_chg.ko > "$work/link.log" 2>&1
llvm-strip --strip-debug -o "$work/oplus_chg.ko" \
    "$source/out-gki/drivers/power/oplus/v1/oplus_chg.ko"
modprobe --show-modversions "$work/base/lib/modules/oplus_chg.ko" | sort > "$work/versions-before.txt"
modprobe --show-modversions "$work/oplus_chg.ko" | sort > "$work/versions-after.txt"
diff -u "$work/versions-before.txt" "$work/versions-after.txt"
nm -u "$work/base/lib/modules/oplus_chg.ko" | sort > "$work/imports-before.txt"
nm -u "$work/oplus_chg.ko" | sort > "$work/imports-after.txt"
diff -u "$work/imports-before.txt" "$work/imports-after.txt"
cp --reflink=auto "$baseline" "$candidate"
mount -t ext4 -o loop,rw "$candidate" "$work/candidate"
install -o 0 -g 0 -m 644 "$work/oplus_chg.ko" "$work/candidate/lib/modules/oplus_chg.ko"
setfattr -n security.selinux -v 'u:object_r:vendor_file:s0' "$work/candidate/lib/modules/oplus_chg.ko"
diff -qr --no-dereference "$work/base" "$work/candidate" > "$work/image-diff.txt" || test $? = 1
cat "$work/image-diff.txt"
test "$(wc -l < "$work/image-diff.txt")" = 1
grep -q '/lib/modules/oplus_chg.ko' "$work/image-diff.txt"
sync
umount "$work/candidate"
e2fsck -fn "$candidate" > "$work/fsck.log" 2>&1
test "$(stat -c %s "$candidate")" = 159444992
cp "$candidate" "$output/vendor_dlkm_6.18_charging_report_20261212.img"
sha256sum "$work/oplus_chg.ko" "$output/vendor_dlkm_6.18_charging_report_20261212.img" | tee "$work/SHA256SUMS"
