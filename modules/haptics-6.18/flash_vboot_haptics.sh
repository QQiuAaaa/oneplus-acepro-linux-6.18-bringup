#!/system/bin/sh
set -e
VBOOT_HASH="664c39e390c59af40336466cab5f9fd458448d77251d6b4e47a34727ea714d77"
VBOOT_SIZE=11481088
H=$(sha256sum /tmp/vendor_boot_a_haptics.img | awk '{print $1}')
echo "pushed_vboot=$H"
[ "$H" = "$VBOOT_HASH" ]
dd if=/tmp/vendor_boot_a_haptics.img of=/dev/block/by-name/vendor_boot_a bs=4M conv=fsync
sync
RH=$(head -c $VBOOT_SIZE /dev/block/by-name/vendor_boot_a | sha256sum | awk '{print $1}')
echo "readback_vboot=$RH"
[ "$RH" = "$VBOOT_HASH" ]
rm -f /tmp/vendor_boot_a_haptics.img
echo "VBOOT_HAPTICS_PASS"
