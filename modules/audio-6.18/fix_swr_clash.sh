#!/usr/bin/env bash
set -euo pipefail
DLKM=/mnt/c/op618_work/display_66align_20261213/vendor_dlkm_a_final.img
WORK=/dev/shm/fix_swr_clash

umount "$WORK/mnt" 2>/dev/null || true
rm -rf "$WORK"
mkdir -p "$WORK/mnt"
cp "$DLKM" "$WORK/dlkm.img"

mount -o loop,rw "$WORK/dlkm.img" "$WORK/mnt"
echo "=== Before: check regmap-sdw in modules.load ==="
grep -E 'regmap-sdw|soundwire|wcd' "$WORK/mnt/lib/modules/modules.load" || true

# Remove regmap-sdw.ko from modules.load so soundwire-bus.ko is never pulled in to collide with swr_dlkm.ko's /sys/bus/soundwire
grep -vE '^(regmap-sdw\.ko|soundwire-bus\.ko|snd-soc-wcd-classh\.ko|snd-soc-wcd-common\.ko|snd-soc-wcd-mbhc\.ko|snd-soc-wcd938x-sdw\.ko|snd-soc-wcd938x\.ko)$' \
    "$WORK/mnt/lib/modules/modules.load" > "$WORK/modules.load.new"
mv "$WORK/modules.load.new" "$WORK/mnt/lib/modules/modules.load"
chmod 0644 "$WORK/mnt/lib/modules/modules.load"
chown 0:0 "$WORK/mnt/lib/modules/modules.load"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/modules.load"

# Also check if any other module in modules.load depends on soundwire-bus
echo "=== Any remaining soundwire-bus deps in modules.load? ==="
python3 - "$WORK/mnt/lib/modules" <<'PY'
import sys, os
d = sys.argv[1]
load = set(open(os.path.join(d, 'modules.load')).read().splitlines())
for line in open(os.path.join(d, 'modules.dep')):
    if 'soundwire-bus' in line:
        mod = os.path.basename(line.split(':')[0])
        if mod in load:
            print("STILL PULLS soundwire-bus:", mod)
PY

sync
umount "$WORK/mnt"

e2fsck -fn "$WORK/dlkm.img"
mount -o loop,ro "$WORK/dlkm.img" "$WORK/mnt"
getfattr -n security.selinux "$WORK/mnt/lib/modules/modules.load"
umount "$WORK" /dev/shm/fix_swr_clash/mnt 2>/dev/null || umount "$WORK/mnt"

cp "$WORK/dlkm.img" "$DLKM"
sha256sum "$DLKM"
rm -rf "$WORK"
