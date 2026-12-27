#!/usr/bin/env bash
set -euo pipefail

SCRATCH="/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup"
AUTHOR_DIR="/mnt/d/Users/QQQiuAaaa/Downloads/oneplus_acepro_6.18_bootable_5img_20261215"
WORK="/var/tmp/vendor_a_618b_work"
OUT_IMG="$SCRATCH/out_images_merged/vendor_a_618b.img"
MAX_BYTES=745316352

mkdir -p /mnt/stock_vendor /mnt/author_vendor /mnt/verify_vendor
mountpoint -q /mnt/stock_vendor  || mount -o loop,ro -t erofs "$SCRATCH/device_backup_a/vendor_a_bak.img" /mnt/stock_vendor
mountpoint -q /mnt/author_vendor || mount -o loop,ro -t erofs "$AUTHOR_DIR/vendor_a.img" /mnt/author_vendor

rm -rf "$WORK"
mkdir -p "$WORK"

echo "=== 1. Copying stock vendor_a with full attributes & xattrs ==="
cp -a --preserve=all /mnt/stock_vendor/. "$WORK/"

# Quick sanity check that xattr survived on /var/tmp
python3 - << 'PY'
import os
x = os.getxattr('/var/tmp/vendor_a_618b_work/bin/hw/vendor.qti.hardware.display.composer-service', 'security.selinux')
assert x == b'u:object_r:hal_graphics_composer_default_exec:s0', f"unexpected xattr: {x}"
print("xattr preserved OK:", x)
PY

echo "=== 2. Applying minimal 6.18 vendor_a adaptations ==="
# 2a. Disable SoundTrigger HAL (2.3) + mock hal prop (remove disabled/replaced SDM & HIDL BT binaries & unused debug CILs to make room for drm_hwcomposer)
rm -f "$WORK/lib/hw/android.hardware.soundtrigger@2.3-impl.so" "$WORK/lib64/hw/android.hardware.soundtrigger@2.3-impl.so"
rm -f "$WORK/etc/selinux/vendor_sepolicy_debug.cil" "$WORK/etc/selinux/plat_pub_versioned_debug.cil"
rm -f "$WORK/lib/libsdmcore.so" "$WORK/lib64/libsdmcore.so" \
      "$WORK/lib/libsdmextension.so" "$WORK/lib64/libsdmextension.so" \
      "$WORK/lib/libsdm-color.so" "$WORK/lib64/libsdm-color.so" \
      "$WORK/lib/libsdm-colormgr-algo.so" "$WORK/lib64/libsdm-colormgr-algo.so" \
      "$WORK/lib/hw/vulkan.adreno.so.tango"
cp -a --preserve=all /mnt/author_vendor/etc/vintf/manifest/manifest_non_qmaa.xml "$WORK/etc/vintf/manifest/manifest_non_qmaa.xml"

# 2b. build.prop: enable hardware UBWC (disable_ubwc=0) + soundtrigger mock hal (preserve xattr/mode/uid/gid)
python3 - << 'PY'
p = '/var/tmp/vendor_a_618b_work/build.prop'
s = open(p, 'r', encoding='utf-8').read()
s = s.replace('vendor.gralloc.disable_ubwc=1', 'vendor.gralloc.disable_ubwc=0')
s = s.replace('debug.sf.disable_client_composition_cache=1', 'debug.sf.disable_client_composition_cache=0')
s = s.replace('debug.sf.enable_gl_backpressure=1', 'debug.sf.enable_gl_backpressure=0')
if 'debug.soundtrigger_middleware.use_mock_hal' not in s:
    if not s.endswith('\n'):
        s += '\n'
    s += 'debug.soundtrigger_middleware.use_mock_hal=3\n'
open(p, 'w', encoding='utf-8').write(s)
PY

# 2b2. Patch lib64/libgrallocutils.so in-place (1 insn) so GetDRMFormat reports DRM_FORMAT_MOD_QCOM_COMPRESSED for UBWC RGBA/RGBX
python3 - << 'PY'
import struct
p = '/var/tmp/vendor_a_618b_work/lib64/libgrallocutils.so'
with open(p, 'r+b') as f:
    f.seek(0xb3b4)
    cur = struct.unpack('<I', f.read(4))[0]
    assert cur == 0xb9000048, f"unexpected libgrallocutils.so insn at 0xb3b4: {hex(cur)}"
    f.seek(0xb3b4)
    f.write(struct.pack('<I', 0x1400000d))  # b 0xb3e8 (check PRIV_FLAGS_UBWC_ALIGNED -> DRM_FORMAT_MOD_QCOM_COMPRESSED)
print("Patched libgrallocutils.so UBWC DRM modifier in-place OK!")
PY

# 2b3. Clean band-mask-respecting wifi_get_usable_channels() in libwifi-hal.so (0x2a298) & libwifi-hal-qcom.so (0x27268)
cat > /tmp/usable_ch.c << 'EOF'
#include <stdint.h>
struct wifi_usable_channel {
    uint32_t freq;
    uint32_t width;
    uint32_t iface_mode_mask;
};
int wifi_get_usable_channels_impl(void *h, uint32_t band_mask, uint32_t iface_mode_mask,
                                  uint32_t filter_mask, uint32_t max_size,
                                  uint32_t *size, struct wifi_usable_channel *ch) {
    (void)h; (void)filter_mask;
    if (!size || !ch) return -4;
    uint32_t n = 0;
    uint32_t im = iface_mode_mask ? iface_mode_mask : 0x3fu;
    if (band_mask & 1u) {
        for (uint32_t f = 2412; f <= 2462 && n < max_size; f += 5) {
            ch[n].freq = f; ch[n].width = 0; ch[n].iface_mode_mask = im; n++;
        }
    }
    if (band_mask & 2u) {
        for (uint32_t f = 5180; f <= 5240 && n < max_size; f += 20) {
            ch[n].freq = f; ch[n].width = 0; ch[n].iface_mode_mask = im; n++;
        }
        for (uint32_t f = 5745; f <= 5825 && n < max_size; f += 20) {
            ch[n].freq = f; ch[n].width = 0; ch[n].iface_mode_mask = im; n++;
        }
    }
    *size = n;
    return 0;
}
EOF
/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin/clang \
  --target=aarch64-linux-android34 -Oz -fno-stack-protector -fno-plt -fno-jump-tables \
  -mbranch-protection=bti -c /tmp/usable_ch.c -o /tmp/usable_ch.o
/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-objcopy \
  -O binary --only-section=.text /tmp/usable_ch.o /tmp/usable_ch.bin
python3 - << 'PY'
code = open('/tmp/usable_ch.bin', 'rb').read()
assert 32 <= len(code) <= 320, f"unexpected usable_ch.bin size: {len(code)}"
for path, off in [
    ('/var/tmp/vendor_a_618b_work/lib64/libwifi-hal.so', 0x2a298),
    ('/var/tmp/vendor_a_618b_work/lib64/libwifi-hal-qcom.so', 0x27268),
]:
    with open(path, 'r+b') as f:
        f.seek(off)
        f.write(code)
print(f"Patched wifi_get_usable_channels ({len(code)} bytes) in libwifi-hal*.so OK!")
PY

# 2b4. Clean hostapd ACS bypass for ath11k (2.4GHz ch 6 + 5GHz ch 36 80MHz seg0=42 Wi-Fi 6, exact byte-length replacements)
python3 - << 'PY'
p = '/var/tmp/vendor_a_618b_work/bin/hw/hostapd'
d = bytearray(open(p, 'rb').read())
repls = [
    (
        b'channel=0\nacs_exclude_dfs=%d\nht_capab=[HT40+]\nvht_oper_chwidth=1\nhe_oper_chwidth=1\nfreqlist=%s\n',
        b'channel=36\n#s_exclude_dfs=%d\nht_capab=[HT40+]\nvht_oper_chwidth=1\nhe_oper_chwidth=1\n#reqlist=%s\n',
    ),
    (
        b'channel=0\nacs_exclude_dfs=%d\nht_capab=[HT40+]\nvht_oper_chwidth=1\nhe_oper_chwidth=1\nfreqlist=%s\x00',
        b'channel=36\n#s_exclude_dfs=%d\nht_capab=[HT40+]\nvht_oper_chwidth=1\nhe_oper_chwidth=1\n#reqlist=%s\x00',
    ),
    (
        b'channel=0\nacs_exclude_dfs=%d\nht_capab=[HT20]\nfreqlist=%s\x00',
        b'channel=6\n#cs_exclude_dfs=%d\nht_capab=[HT20]\n#reqlist=%s\x00',
    ),
    (
        b'channel=0\nacs_exclude_dfs=%d\nfreqlist=%s\n%s',
        b'channel=36\nvht_oper_chwidth=1\x00             ',
    ),
    (
        b'channel=0\nacs_exclude_dfs=%d\nfreqlist=%s',
        b'channel=36\nvht_oper_chwidth=1\x00          ',
    ),
    (
        b'he_bss_color=%d\nhe_oper_chwidth=1',
        b'he_bss_color=%d\nhe_oper_chwidth=0',
    ),
    (
        b'ht_capab=[HT40+]\nvht_oper_chwidth=%d\nhe_oper_chwidth=%d\x00ht_capab=[HT40+]\nvht_oper_chwidth=2\nhe_oper_chwidth=2\n\x00',
        b'ht_capab=[HT40+]\nhe_oper_chwidth=1\nvht_oper_centr_freq_seg0_idx=42\nhe_oper_centr_freq_seg0_idx=42\x00' + b'\x00' * 13,
    ),
]
for old, new in repls:
    assert len(old) == len(new), f"len mismatch {len(old)} != {len(new)}"
    d = d.replace(old, new)
open(p, 'wb').write(d)
print("Patched hostapd ACS bypass (2.4GHz ch 6 + 5GHz ch 36 80MHz seg0=42 Wi-Fi 6) OK!")
PY

# 2b4b. Patch android.hardware.wifi@1.0-service:
#  1) setScanModeInternal() -> SUCCESS (0) instead of ERROR_NOT_SUPPORTED (4)
#  2) NOP canCurrentModeSupportIfaceOfTypeWithCurrentIfaces(P2P) check at 0x33890 in createP2pIfaceInternal()
#     so ColorOS's STA+AP+P2P combination succeeds instead of tearing down SoftAP (wlan2) & triggering WifiSelfRecovery!
python3 - << 'PY'
import struct
p = '/var/tmp/vendor_a_618b_work/bin/hw/android.hardware.wifi@1.0-service'
with open(p, 'r+b') as f:
    f.seek(0x7c788)
    cur = struct.unpack('<I', f.read(4))[0]
    assert cur == 0x52800080, f"unexpected insn at 0x7c788: {hex(cur)}"
    f.seek(0x7c788)
    f.write(struct.pack('<I', 0x52800000))  # mov w0, #0 (WifiStatusCode::SUCCESS)

    f.seek(0x33890)
    cur2 = struct.unpack('<I', f.read(4))[0]
    assert cur2 == 0x36000b00, f"unexpected insn at 0x33890: {hex(cur2)}"
    f.seek(0x33890)
    f.write(struct.pack('<I', 0xd503201f))  # nop (allow createP2pIface alongside STA+AP!)
print("Patched wifi@1.0-service setScanModeInternal + createP2pIface STA+AP+P2P OK!")
PY

# 2b5. Rank SW avc/hevc encoder above QTI HW encoder for screenrecord while KEEPING c2.qti.* intact for Camera!
python3 - << 'PY'
import re
for p in [
    '/var/tmp/vendor_a_618b_work/etc/media_codecs.xml',
    '/var/tmp/vendor_a_618b_work/etc/media_codecs_cape.xml',
    '/var/tmp/vendor_a_618b_work/etc/media_codecs_cape_vendor.xml',
]:
    s = open(p, 'r', encoding='utf-8').read()
    s = s.replace('<MediaCodec name="c2.qti.avc.encoder" type="video/avc">',
                  '<MediaCodec name="c2.qti.avc.encoder" type="video/avc" rank="1000">')
    s = s.replace('<MediaCodec name="c2.qti.hevc.encoder" type="video/hevc">',
                  '<MediaCodec name="c2.qti.hevc.encoder" type="video/hevc" rank="1000">')
    open(p, 'w', encoding='utf-8').write(s)

gp = '/var/tmp/vendor_a_618b_work/etc/media_codecs_google_c2_video.xml'
gs = open(gp, 'r', encoding='utf-8').read()
gs = gs.replace('<MediaCodec name="c2.android.avc.encoder" type="video/avc">',
                '<MediaCodec name="c2.android.avc.encoder" type="video/avc" rank="10">')
gs = gs.replace('<MediaCodec name="c2.android.hevc.encoder" type="video/hevc">',
                '<MediaCodec name="c2.android.hevc.encoder" type="video/hevc" rank="10">')
gs = re.sub(r'(<MediaCodec name="c2\.android\.avc\.encoder".*?<Limit name="size" min="[^"]*" max=")2048x2048(")',
            r'\g<1>4096x4096\g<2>', gs, flags=re.S)
gs = re.sub(r'(<MediaCodec name="c2\.android\.hevc\.encoder".*?<Limit name="size" min="[^"]*" max=")[^"]*(")',
            r'\g<1>4096x4096\g<2>', gs, flags=re.S)
open(gp, 'w', encoding='utf-8').write(gs)
print("Patched media_codecs encoder ranks (SW rank=10, QTI rank=1000 kept intact) OK!")
PY

# 2c. Full open-source multi-plane + UBWC drm_hwcomposer (HWC3 V5, patched client_z_order + silent cursor warn + UBWC offsets[0]=0) + backlight ueventd
cp -a --preserve=all /mnt/author_vendor/bin/hw/vendor.qti.hardware.display.composer-service "$WORK/bin/hw/vendor.qti.hardware.display.composer-service"
cp /var/tmp/drmhwc_arm64_ci/hwc3-drm.ubwc.patched "$WORK/bin/hw/vendor.qti.hardware.display.composer-service"
chown 0:2000 "$WORK/bin/hw/vendor.qti.hardware.display.composer-service"
chmod 0755 "$WORK/bin/hw/vendor.qti.hardware.display.composer-service"
python3 -c "import os; os.setxattr('$WORK/bin/hw/vendor.qti.hardware.display.composer-service', 'security.selinux', b'u:object_r:hal_graphics_composer_default_exec:s0')"

mkdir -p "$WORK/lib64/hwc3_drm"
chown 0:0 "$WORK/lib64/hwc3_drm"
chmod 0755 "$WORK/lib64/hwc3_drm"
python3 -c "import os; os.setxattr('$WORK/lib64/hwc3_drm', 'security.selinux', b'u:object_r:vendor_file:s0')"
for so in /var/tmp/drmhwc_arm64_ci/priv_libs/*.so; do
  bn=$(basename "$so")
  cp "$so" "$WORK/lib64/hwc3_drm/$bn"
  patchelf --set-rpath '/vendor/lib64/hwc3_drm:/vendor/lib64' "$WORK/lib64/hwc3_drm/$bn"
  chown 0:0 "$WORK/lib64/hwc3_drm/$bn"
  chmod 0644 "$WORK/lib64/hwc3_drm/$bn"
  python3 -c "import os; os.setxattr('$WORK/lib64/hwc3_drm/$bn', 'security.selinux', b'u:object_r:vendor_file:s0')"
done

cp -a --preserve=all /mnt/author_vendor/etc/init/vendor.qti.hardware.display.composer-service.rc "$WORK/etc/init/vendor.qti.hardware.display.composer-service.rc"
cp -a --preserve=all /mnt/author_vendor/etc/vintf/manifest/vendor.qti.hardware.display.composer-service.xml "$WORK/etc/vintf/manifest/vendor.qti.hardware.display.composer-service.xml"
python3 - << 'PY'
import os
p = '/var/tmp/vendor_a_618b_work/etc/vintf/manifest/vendor.qti.hardware.display.composer-service.xml'
s = open(p, 'r', encoding='utf-8').read().replace('<version>1</version>', '<version>5</version>')
open(p, 'w', encoding='utf-8').write(s)
os.chmod(p, 0o644)
os.setxattr(p, 'security.selinux', b'u:object_r:vendor_configs_file:s0')
PY
cat >> "$WORK/etc/ueventd.rc" << 'EOF'

/sys/devices/platform/soc/ae00000.display-subsystem/ae94000.dsi/ae94000.dsi.0/backlight/ae94000.dsi.0 brightness 0660 system graphics
/sys/devices/platform/soc/ae00000.display-subsystem/ae94000.dsi/ae94000.dsi.0/backlight/ae94000.dsi.0 bl_power 0666 system graphics
EOF

# Add /vendor_dlkm/lib/firmware/ to ueventd firmware_directories so ath11k/hci_uart firmware loads natively via ueventd
python3 - << 'PY'
p = '/var/tmp/vendor_a_618b_work/etc/ueventd.rc'
s = open(p, 'r', encoding='utf-8').read()
if '/vendor_dlkm/lib/firmware/' not in s:
    s = s.replace('firmware_directories /mnt/vendor/persist/copy/', 'firmware_directories /vendor_dlkm/lib/firmware/ /mnt/vendor/persist/copy/')
    open(p, 'w', encoding='utf-8').write(s)
PY

# 2d. Bluetooth AIDL v1
cp -a --preserve=all /mnt/author_vendor/bin/hw/android.hardware.bluetooth-service.cape "$WORK/bin/hw/android.hardware.bluetooth-service.cape"
cp -a --preserve=all /mnt/author_vendor/etc/init/android.hardware.bluetooth-service.cape.rc "$WORK/etc/init/android.hardware.bluetooth-service.cape.rc"
cat >> "$WORK/etc/selinux/vendor_file_contexts" << 'EOF'

/vendor/bin/hw/android\.hardware\.bluetooth-service\.cape u:object_r:hal_bluetooth_default_exec:s0
EOF

python3 - << 'PY'
bt_block = """    <hal format="aidl">
        <name>android.hardware.bluetooth</name>
        <version>1</version>
        <fqname>IBluetoothHci/default</fqname>
    </hal>
</manifest>"""
for name in ('manifest_cape.xml', 'manifest_taro.xml', 'manifest_diwali.xml', 'manifest_ukee.xml'):
    p = f'/var/tmp/vendor_a_618b_work/etc/vintf/{name}'
    s = open(p, 'r', encoding='utf-8').read()
    if '<fqname>IBluetoothHci/default</fqname>' not in s:
        s = s.replace('</manifest>', bt_block)
        open(p, 'w', encoding='utf-8').write(s)
PY

# 2e. SELinux rules
cat >> "$WORK/etc/selinux/vendor_sepolicy.cil" << 'EOF'

; Reuse the stock graphics sysfs label for the exact Cape backlight control.
(genfscon sysfs /devices/platform/soc/ae00000.display-subsystem/ae94000.dsi/ae94000.dsi.0/backlight/ae94000.dsi.0/brightness (u object_r vendor_sysfs_graphics ((s0) (s0))))
(allow kernel_32_0 vendor_firmware_file (system (firmware_load)))
(allow hal_bluetooth_default self (bluetooth_socket (create read write bind ioctl getopt setopt shutdown getattr)))
(allow hal_bluetooth_default self (capability (net_admin net_raw)))
EOF

# 2f. sensors.ssc.so timeout fix
cp -a --preserve=all /mnt/author_vendor/lib/sensors.ssc.so "$WORK/lib/sensors.ssc.so"
cp -a --preserve=all /mnt/author_vendor/lib64/sensors.ssc.so "$WORK/lib64/sensors.ssc.so"

# 2g. fstab.qcom without AVB
cp -a --preserve=all /mnt/author_vendor/etc/fstab.qcom "$WORK/etc/fstab.qcom"

# 2h. Workaround missing /proc/devinfo/lcd (manufacture=unknown) so OplusDisplayBrightnessModel loads BOE1024 curve
cat >> "$WORK/etc/init/hw/init.qti.kernel.rc" << 'EOF'

on post-fs-data
    copy /my_product/vendor/etc/display_brightness_config_BOE1024.xml /data/system/display_brightness_config_unknown.xml
    chmod 0644 /data/system/display_brightness_config_unknown.xml
    chown system system /data/system/display_brightness_config_unknown.xml
    restorecon /data/system/display_brightness_config_unknown.xml
EOF

# 2i. Bake global SWFD single-instruction patch into camera.qcom.so (replaces 98-camera-swfd.sh)
python3 - << 'PY'
import struct
p = '/var/tmp/vendor_a_618b_work/lib64/hw/camera.qcom.so'
off = 0x14cead8
old_insn = 0xb9411388  # ldr w8, [x28, #0x110]
new_insn = 0x1400000b  # b +0x2c (unconditional m_bNeedSWFD = 1)
with open(p, 'r+b') as f:
    f.seek(off)
    cur = struct.unpack('<I', f.read(4))[0]
    assert cur == old_insn, f"unexpected camera.qcom.so insn at {hex(off)}: {hex(cur)}"
    f.seek(off)
    f.write(struct.pack('<I', new_insn))
print("Patched camera.qcom.so global SWFD in-place OK!")
PY

# 2j. Native panel0-backlight permissions & SELinux genfscon (replaces 98-panel-backlight.sh)
cat >> "$WORK/etc/ueventd.rc" << 'EOF'
/sys/devices/platform/soc/ae00000.display-subsystem/ae94000.dsi/ae94000.dsi.0/backlight/panel0-backlight brightness 0666 system graphics
EOF

# 2k. Native 6.18 Modem + IPA/RMNET init service + SELinux rules (replaces 99-modem-boot.sh)
cat >> "$WORK/etc/selinux/vendor_sepolicy.cil" << 'EOF'

; Native panel0-backlight sysfs label + Linux 6.18 netlink_route_socket nlmsg xperm & modem init shell support
(genfscon sysfs /devices/platform/soc/ae00000.display-subsystem/ae94000.dsi/ae94000.dsi.0/backlight/panel0-backlight (u object_r vendor_sysfs_graphics ((s0) (s0))))
(typepermissive vendor_netmgrd)
(typepermissive hal_tetheroffload_default)
(typepermissive vendor_qti_init_shell)
(typepermissive hal_graphics_composer_default)
EOF

cat >> "$WORK/etc/selinux/vendor_file_contexts" << 'EOF'
/vendor/bin/init\.cape_618_modem\.sh u:object_r:vendor_qti_init_shell_exec:s0
/vendor/bin/init\.cape_618_p2p\.sh u:object_r:vendor_qti_init_shell_exec:s0
EOF

cat > "$WORK/bin/init.cape_618_modem.sh" << 'EOF'
#!/vendor/bin/sh
export PATH=/vendor/bin:/system/bin:/system/xbin

case "$(uname -r)" in
  6.18*) ;;
  *) exit 0 ;;
esac

# 1. Wait up to 45s for firmware_mnt, uio0 (rmtfs v1.0), and rmt_storage
i=0
while [ $i -lt 45 ]; do
  if [ -f /vendor/firmware_mnt/image/modem.mdt ] && [ -c /dev/uio0 ] && pgrep -f rmt_storage >/dev/null 2>&1; then
    break
  fi
  sleep 1
  i=$((i + 1))
done
sleep 2

# 2. Boot MPSS (modem.mdt)
for d in /sys/class/remoteproc/remoteproc*; do
  [ -r "$d/name" ] || continue
  name="$(cat "$d/name" 2>/dev/null)"
  case "$name" in
    modem|4080000.remoteproc*)
      state="$(cat "$d/state" 2>/dev/null)"
      if [ "$state" != "running" ]; then
        echo "init.cape_618_modem: starting $d ($name, state=$state)" > /dev/kmsg
        echo start > "$d/state" 2>/dev/kmsg
        sleep 3
      fi
      ;;
  esac
done

# 3. Load Qualcomm IPA + RMNET modules from /vendor_dlkm/lib/modules/
for ko in ipa_fmwk.ko gsim.ko ipam.ko ipanetm.ko rmnet_ctl.ko rmnet_core.ko; do
  if [ -f "/vendor_dlkm/lib/modules/$ko" ]; then
    insmod "/vendor_dlkm/lib/modules/$ko" 2>/dev/kmsg || true
  fi
done
sleep 1
ip link set rmnet_ipa0 up 2>/dev/null || true

# 4. Restart IPA/RMNET/IMS daemons once rmnet_ipa0 is UP
stop vendor.ipacm 2>/dev/null || true
stop vendor.netmgrd 2>/dev/null || true
sleep 1
start vendor.ipacm 2>/dev/null || true
start vendor.netmgrd 2>/dev/null || true
sleep 3
stop vendor.imsdaemon 2>/dev/null || true
sleep 1
start vendor.imsdaemon 2>/dev/null || true
echo "init.cape_618_modem: modem + IPA + RMNET ready" > /dev/kmsg
EOF
chown 0:2000 "$WORK/bin/init.cape_618_modem.sh"
chmod 0755 "$WORK/bin/init.cape_618_modem.sh"
python3 -c "import os; os.setxattr('$WORK/bin/init.cape_618_modem.sh', 'security.selinux', b'u:object_r:vendor_qti_init_shell_exec:s0')"

cat > "$WORK/bin/init.cape_618_p2p.sh" << 'EOF'
#!/vendor/bin/sh
export PATH=/vendor/bin:/system/bin:/system/xbin

case "$(uname -r)" in
  6.18*) ;;
  *) exit 0 ;;
esac

# Pre-create p2p0 on ath11k before WifiP2pService / wpa_supplicant initializes (needed for OShare / Wi-Fi Direct)
i=0
while [ $i -lt 30 ]; do
  if [ -d /sys/class/net/wlan0 ]; then
    break
  fi
  sleep 1
  i=$((i + 1))
done

if [ -d /sys/class/net/wlan0 ] && [ ! -d /sys/class/net/p2p0 ]; then
  iw dev wlan0 interface add p2p0 type __p2pcl 2>/dev/kmsg || true
  ip link set dev p2p0 address 02:03:7f:12:34:56 2>/dev/kmsg || true
  echo "init.cape_618_p2p: created p2p0 on ath11k" > /dev/kmsg
fi
EOF
chown 0:2000 "$WORK/bin/init.cape_618_p2p.sh"
chmod 0755 "$WORK/bin/init.cape_618_p2p.sh"
python3 -c "import os; os.setxattr('$WORK/bin/init.cape_618_p2p.sh', 'security.selinux', b'u:object_r:vendor_qti_init_shell_exec:s0')"

cat > "$WORK/etc/init/init.cape_618.rc" << 'EOF'
on early-boot
    wait /dev/dri/card0 15

on boot
    chmod 0666 /sys/class/backlight/panel0-backlight/brightness
    chmod 0666 /sys/class/backlight/ae94000.dsi.0/bl_power
    write /sys/class/kgsl/kgsl-3d0/default_pwrlevel 9
    start vendor.cape_618_p2p

service vendor.cape_618_p2p /vendor/bin/init.cape_618_p2p.sh
    class late_start
    user root
    group root wifi net_admin net_raw
    disabled
    oneshot

service vendor.cape_618_modem /vendor/bin/init.cape_618_modem.sh
    class late_start
    user root
    group root system radio wakelock graphics
    disabled
    oneshot

on property:sys.boot_completed=1
    chmod 0666 /sys/class/backlight/panel0-backlight/brightness
    chmod 0666 /sys/class/backlight/ae94000.dsi.0/bl_power
    write /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/top-app/cpu.uclamp.min 20
    write /dev/cpuctl/display/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/display/cpu.uclamp.min 30
    write /dev/cpuctl/foreground/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/foreground/cpu.uclamp.min 10
    write /sys/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us 500
    write /sys/devices/system/cpu/cpufreq/policy4/schedutil/rate_limit_us 500
    write /sys/devices/system/cpu/cpufreq/policy7/schedutil/rate_limit_us 500
    write /sys/class/kgsl/kgsl-3d0/bus_split 0
    write /sys/class/kgsl/kgsl-3d0/default_pwrlevel 9
    stop time_daemon
    stop vendor.msm_irqbalance
    stop vendor.per_mgr
    stop vendor.per_proxy
    stop vendor.ss_ramdump
    stop display-color-hal-1-0
    stop oplusHmbirdBpfManager
    start vendor.cape_618_modem
EOF
chown 0:0 "$WORK/etc/init/init.cape_618.rc"
chmod 0644 "$WORK/etc/init/init.cape_618.rc"
python3 -c "import os; os.setxattr('$WORK/etc/init/init.cape_618.rc', 'security.selinux', b'u:object_r:vendor_configs_file:s0')"

# 2l. Disable crash-looping vendor daemons incompatible with Linux 6.18 (eliminates 5s wakeups & flags_health_check spam)
# Also fix init.kernel.post_boot.sh to match soc_id 530/531 (cape) when mainline socinfo lacks /sys/devices/soc0/chip_family
python3 - << 'PY'
p = '/var/tmp/vendor_a_618b_work/bin/init.kernel.post_boot.sh'
s = open(p, 'r', encoding='utf-8').read()
old = """if [ -f /sys/devices/soc0/chip_family ]; then
\tchipfamily=`cat /sys/devices/soc0/chip_family`
fi"""
new = """if [ -f /sys/devices/soc0/chip_family ]; then
\tchipfamily=`cat /sys/devices/soc0/chip_family`
elif [ -f /sys/devices/soc0/soc_id ]; then
\tsocid=`cat /sys/devices/soc0/soc_id`
\tcase "$socid" in
\t\t530|531) chipfamily="0x82" ;;
\tesac
fi"""
assert old in s, "init.kernel.post_boot.sh chip_family block not found"
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
print("Patched init.kernel.post_boot.sh to invoke init.kernel.post_boot-cape.sh via soc_id 530/531 OK!")
PY

python3 - << 'PY'
import glob, re

targets = {
    'time_daemon',
    'vendor.msm_irqbalance',
    'vendor.per_mgr',
    'vendor.per_proxy',
    'vendor.ss_ramdump',
    'vendor.qrtr-ns',
    'display-color-hal-1-0',
}

rc_files = [
    '/var/tmp/vendor_a_618b_work/etc/init/init.time_daemon.rc',
    '/var/tmp/vendor_a_618b_work/etc/init/vendor.display.color@1.0-service.rc',
    '/var/tmp/vendor_a_618b_work/etc/init/hw/init.qcom.rc',
    '/var/tmp/vendor_a_618b_work/etc/init/hw/init.qti.kernel.rc',
    '/var/tmp/vendor_a_618b_work/etc/init/hw/init.target.rc',
]

for p in rc_files:
    try:
        lines = open(p, 'r', encoding='utf-8').readlines()
    except FileNotFoundError:
        continue
    out = []
    in_target = False
    has_disabled = False
    changed = False
    for line in lines:
        m = re.match(r'^service\s+(\S+)\s+', line)
        if m:
            if in_target and not has_disabled:
                out.append('    disabled\n')
                changed = True
            svc = m.group(1)
            in_target = svc in targets
            has_disabled = False
            out.append(line)
            continue
        if in_target:
            if line.strip() == 'disabled':
                has_disabled = True
            elif line.strip() and not line.startswith((' ', '\t', '#')):
                if not has_disabled:
                    out.append('    disabled\n')
                    changed = True
                in_target = False
        # Also comment out explicit "start <target>" / "enable <target>" lines
        ms = re.match(r'^(\s+)(start|enable)\s+(\S+)\s*$', line)
        if ms and ms.group(3) in targets:
            out.append(f'{ms.group(1)}# disabled on 6.18: {ms.group(2)} {ms.group(3)}\n')
            changed = True
            continue
        out.append(line)
    if in_target and not has_disabled:
        out.append('    disabled\n')
        changed = True
    if changed:
        open(p, 'w', encoding='utf-8').writelines(out)
        print("Disabled crash-looping services in:", p)
PY

echo "=== 3. Packing EROFS image (lz4hc,9) ==="
rm -f "$OUT_IMG"
mkfs.erofs -zlz4hc,9 -T 1230768000 --quiet "$OUT_IMG" "$WORK"

SIZE=$(stat -c%s "$OUT_IMG")
echo "Output size: $SIZE bytes (max allowed: $MAX_BYTES bytes)"
if [ "$SIZE" -gt "$MAX_BYTES" ]; then
  echo "ERROR: vendor_a_618b.img exceeds partition size!"
  exit 1
fi

echo "=== 4. Verifying mounted EROFS xattrs & key edits ==="
mountpoint -q /mnt/verify_vendor && umount /mnt/verify_vendor || true
mount -o loop,ro -t erofs "$OUT_IMG" /mnt/verify_vendor
python3 - << 'PY'
import os
checks = [
    '/mnt/verify_vendor/bin/hw/vendor.qti.hardware.display.composer-service',
    '/mnt/verify_vendor/bin/hw/android.hardware.bluetooth-service.cape',
    '/mnt/verify_vendor/lib64/sensors.ssc.so',
    '/mnt/verify_vendor/build.prop',
    '/mnt/verify_vendor/etc/fstab.qcom',
    '/mnt/verify_vendor/etc/selinux/vendor_sepolicy.cil',
    '/mnt/verify_vendor/bin/init.cape_618_modem.sh',
    '/mnt/verify_vendor/etc/init/init.cape_618.rc',
    '/mnt/verify_vendor/etc/vintf/manifest/vendor.qti.hardware.display.composer-service.xml',
    '/mnt/verify_vendor/lib64/hw/camera.qcom.so',
]
for p in checks:
    st = os.stat(p)
    xa = os.getxattr(p, 'security.selinux')
    print(f"{p}: uid={st.st_uid} gid={st.st_gid} mode={oct(st.st_mode)} xattr={xa}")
assert not os.path.exists('/mnt/verify_vendor/lib64/hw/android.hardware.soundtrigger@2.3-impl.so')
assert os.path.exists('/mnt/verify_vendor/lib64/hwc3_drm/android.hardware.graphics.composer3-V5-ndk.so')
assert '<fqname>IBluetoothHci/default</fqname>' in open('/mnt/verify_vendor/etc/vintf/manifest_cape.xml').read()
print("BT AIDL manifest verified OK!")
PY
umount /mnt/verify_vendor
sha256sum "$OUT_IMG"
rm -rf "$WORK"
