#!/system/bin/sh
BL=/sys/class/backlight/panel0-backlight
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -e "$BL/brightness" ] && break
    sleep 1
done
if [ -e "$BL/brightness" ]; then
    chown system:graphics "$BL/brightness"
    chmod 0666 "$BL/brightness"
    chcon u:object_r:vendor_sysfs_graphics:s0 "$BL/brightness" "$BL/max_brightness" "$BL/actual_brightness" "$BL/bl_power"
fi
