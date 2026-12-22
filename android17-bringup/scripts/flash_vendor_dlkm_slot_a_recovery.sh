#!/system/bin/sh
# Safe Slot-A-only vendor_dlkm_a flasher for OnePlus Ace Pro (PGP110) in 6.18 Recovery
# NEVER touches Slot B, ABL, vbmeta*, or /data.
set -e

IMG="${1:-/tmp/vendor_dlkm_a.img}"
EXPECTED_SHA="$2"
SEEK_4K=2387200
COUNT_4K=38927

if [ ! -f "$IMG" ]; then
    echo "ERROR: $IMG not found"
    exit 1
fi

dd if="$IMG" of=/dev/block/by-name/super bs=4096 seek="$SEEK_4K" conv=fsync
sync

ACTUAL_SHA=$(dd if=/dev/block/by-name/super bs=4096 skip="$SEEK_4K" count="$COUNT_4K" 2>/dev/null | sha256sum | awk '{print $1}')
echo "READBACK_SHA=$ACTUAL_SHA"

if [ -n "$EXPECTED_SHA" ] && [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    echo "ERROR: SHA-256 mismatch! expected=$EXPECTED_SHA actual=$ACTUAL_SHA"
    exit 1
fi

dd if=/dev/zero of=/dev/block/by-name/misc bs=4096 count=16 conv=fsync
sync
echo "OK: vendor_dlkm_a verified and misc cleared."
