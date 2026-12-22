#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
OP_SRC=/home/qqqiuci/kernel_workspace
OUT_BASE=/home/qqqiuci/acepro-6.18/out_modules
WORK=/var/tmp/cape-peripherals-6.18

rm -rf "$WORK"
mkdir -p "$WORK/nfc" "$WORK/sensors" "$WORK/fp" \
         "$OUT_BASE/nfc" "$OUT_BASE/sensors" "$OUT_BASE/fingerprint"

echo "================================================================"
echo "=== [1] Building NFC module: oplus_nfc.ko (SN110T qcom,sn-nci) ==="
echo "================================================================"
cp /mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/modules_new/nfc-6.18/oplus_nfc_618.c "$WORK/nfc/"
cp /mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/modules_new/nfc-6.18/Kbuild "$WORK/nfc/"
sed -i 's/\r$//' "$WORK/nfc/oplus_nfc_618.c" "$WORK/nfc/Kbuild"

make -C "$KSRC" O="$KOUT" M="$WORK/nfc" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j12 modules
llvm-strip --strip-debug "$WORK/nfc/oplus_nfc.ko"
cp "$WORK/nfc/oplus_nfc.ko" "$OUT_BASE/nfc/"

echo "================================================================"
echo "=== [2] Porting & Building OPLUS QCOM Sensor modules ==="
echo "================================================================"
cp -a "$OP_SRC/vendor/oplus/sensor/kernel/qcom/sensor/." "$WORK/sensors/"
mkdir -p "$WORK/sensors/compat/soc/oplus/boot" "$WORK/sensors/compat/soc/oplus/system"

cat > "$WORK/sensors/compat/soc/oplus/boot/oplus_project.h" <<'EOF'
#ifndef _COMPAT_OPLUS_BOOT_PROJECT_H
#define _COMPAT_OPLUS_BOOT_PROJECT_H
#include <soc/oplus/system/oplus_project.h>
#endif
EOF

cat > "$WORK/sensors/compat/soc/oplus/system/kernel_fb.h" <<'EOF'
#ifndef _COMPAT_KERNEL_FB_H
#define _COMPAT_KERNEL_FB_H
#include <linux/types.h>
#define FB_SENSOR 0
static inline int oplus_kevent_fb(int fb_id, const char *event_id, unsigned char *payload) { return 0; }
#endif
EOF

python3 - "$WORK/sensors" <<'PY'
import sys, re
from pathlib import Path

root = Path(sys.argv[1])
for cfile in list(root.rglob('*.c')) + list(root.rglob('*.h')):
    s = cfile.read_text(errors='ignore')
    orig = s
    s = s.replace('strlcpy(', 'strscpy(')
    s = s.replace('PDE_DATA(', 'pde_data(')
    s = s.replace('class_create(THIS_MODULE,', 'class_create(')
    for m in re.finditer(r'\.remove\s*=\s*(\w+)\s*,', s):
        fn = m.group(1)
        pat = f'static int {fn}(struct platform_device'
        if pat in s:
            idx = s.index(pat)
            end = s.index('\n}\n', idx)
            body = s[idx:end+3].replace(f'static int {fn}(', f'static void {fn}(', 1)
            body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
            s = s[:idx] + body + s[end+3:]
    if s != orig:
        cfile.write_text(s)

# Fix get_serialID signature conflict in oplus_sensor_devinfo.c
p = root / 'oplus_sensor_devinfo.c'
s = p.read_text(errors='ignore')
s = s.replace('get_serialID(', 'oplus_sensor_get_serialID(')
p.write_text(s)

# Compat for QCOM 5.10 panel_event_notifier in oplus_ssc_interact
p_ssc = root / 'oplus_ssc_interact/oplus_ssc_interact.c'
s_ssc = p_ssc.read_text(errors='ignore')
s_ssc = re.sub(r'#include\s*<linux/soc/qcom/panel_event_notifier\.h>', '', s_ssc)
s_ssc = re.sub(r'#include\s*<soc/qcom/panel_event_notifier\.h>', '', s_ssc)
panel_stub = """
#ifndef _COMPAT_PANEL_EVENT_NOTIFIER_H
#define _COMPAT_PANEL_EVENT_NOTIFIER_H
#include <linux/types.h>
struct drm_panel;
enum panel_event_notifier_tag {
	PANEL_EVENT_NOTIFICATION_NONE = 0,
	PANEL_EVENT_NOTIFICATION_PRIMARY,
	PANEL_EVENT_NOTIFICATION_SECONDARY,
	PANEL_EVENT_NOTIFICATION_MAX,
};
enum panel_event_notifier_client {
	PANEL_EVENT_NOTIFIER_CLIENT_PRIMARY_TOUCH = 0,
	PANEL_EVENT_NOTIFIER_CLIENT_SECONDARY_TOUCH,
	PANEL_EVENT_NOTIFIER_CLIENT_ECM,
	PANEL_EVENT_NOTIFIER_CLIENT_BATTERY_CHARGER,
	PANEL_EVENT_NOTIFIER_CLIENT_TRI_STATE_KEY,
	PANEL_EVENT_NOTIFIER_CLIENT_PRIMARY_ONSCREENFINGERPRINT,
	PANEL_EVENT_NOTIFIER_CLIENT_SECONDARY_ONSCREENFINGERPRINT,
	PANEL_EVENT_NOTIFIER_CLIENT_PRIMARY_BACKLIGHT,
	PANEL_EVENT_NOTIFIER_CLIENT_SECONDARY_BACKLIGHT,
	PANEL_EVENT_NOTIFIER_CLIENT_MM,
	PANEL_EVENT_NOTIFIER_CLIENT_MAX,
};
enum panel_event_notification_type {
	DRM_PANEL_EVENT_NONE = 0,
	DRM_PANEL_EVENT_BLANK,
	DRM_PANEL_EVENT_UNBLANK,
	DRM_PANEL_EVENT_BLANK_LP,
	DRM_PANEL_EVENT_FPS_CHANGE,
	DRM_PANEL_EVENT_FOR_TOUCH,
	DRM_PANEL_EVENT_ONSCREENFINGERPRINT_UI_READY,
	DRM_PANEL_EVENT_ONSCREENFINGERPRINT_UI_DISAPPEAR,
	DRM_PANEL_EVENT_BACKLIGHT,
	DRM_PANEL_EVENT_DC_MODE,
	DRM_PANEL_EVENT_HBM_STATE,
	DRM_PANEL_EVENT_PWM_TURBO,
	DRM_PANEL_EVENT_ADFR_MIN_FPS,
};
struct panel_event_notification_data {
	u32 old_fps;
	u32 new_fps;
	bool early_trigger;
	u32 data;
};
struct panel_event_notification {
	enum panel_event_notification_type notif_type;
	struct panel_event_notification_data notif_data;
	struct drm_panel *panel;
};
typedef void (*panel_event_notifier_handler)(enum panel_event_notifier_tag tag,
		struct panel_event_notification *notification, void *pvt_data);
struct panel_event_notifier_trigger {
	enum panel_event_notifier_tag tag;
	enum panel_event_notifier_client client_handle;
	panel_event_notifier_handler cb;
	void *pvt_data;
};
static inline void *panel_event_notifier_register(enum panel_event_notifier_tag tag,
		enum panel_event_notifier_client client_handle, struct drm_panel *panel,
		panel_event_notifier_handler cb, void *pvt_data) { return NULL; }
static inline void panel_event_notifier_unregister(void *cookie) {}
#endif
"""
s_ssc = panel_stub + s_ssc
p_ssc.write_text(s_ssc)
PY

cat > "$WORK/sensors/Kbuild" <<EOF
ccflags-y += -I$WORK/sensors/compat -I$WORK/sensors -Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -Wno-implicit-fallthrough -DCONFIG_OPLUS_FEATURE_SENSOR_CFG=1 -DCONFIG_SSC_INTERACTIVE=1 -DCONFIG_OPLUS_SENSOR_FB_QC=1
obj-m += oplus_sensor.o
oplus_sensor-y := oplus_sensor_devinfo.o oplus_press_cali_info.o oplus_pad_als_info.o
obj-m += oplus_ssc_interact/
obj-m += oplus_sensor_feedback/
EOF

cat > "$WORK/sensors/oplus_ssc_interact/Kbuild" <<EOF
ccflags-y += -I$WORK/sensors/compat -I$WORK/sensors -DCONFIG_OPLUS_SENSOR_DRM_PANEL_NOTIFY=1 -DCONFIG_OPLUS_SENSOR_FB_QC=1 -Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable
obj-m += ssc_interact.o
ssc_interact-y := oplus_ssc_interact.o
EOF

cat > "$WORK/sensors/oplus_sensor_feedback/Kbuild" <<EOF
ccflags-y += -I$WORK/sensors/compat -I$WORK/sensors -Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable
obj-m += oplus_bsp_sensor_feedback.o
oplus_bsp_sensor_feedback-y := sensor_feedback.o
EOF

make -C "$KSRC" O="$KOUT" M="$WORK/sensors" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j12 modules
for ko in $(find "$WORK/sensors" -name '*.ko' | sort); do
    llvm-strip --strip-debug "$ko"
    cp "$ko" "$OUT_BASE/sensors/"
done

echo "================================================================"
echo "=== [3] Porting & Building OPLUS UFF Fingerprint modules ==="
echo "================================================================"
cp -a "$OP_SRC/vendor/oplus/secure/biometrics/fingerprints/bsp/uff/driver/." "$WORK/fp/"
mkdir -p "$WORK/fp/compat/soc/qcom" "$WORK/fp/compat/linux/soc/qcom"

cat > "$WORK/fp/compat/soc/qcom/smem.h" <<'EOF'
#ifndef _COMPAT_SOC_QCOM_SMEM_H
#define _COMPAT_SOC_QCOM_SMEM_H
#include <linux/soc/qcom/smem.h>
#endif
EOF

cat > "$WORK/fp/compat/fp_618_compat.h" <<'EOF'
#ifndef _FP_618_COMPAT_H
#define _FP_618_COMPAT_H
#include <linux/pinctrl/consumer.h>
#include <linux/gpio.h>
#include <linux/notifier.h>
#include <linux/time.h>

#ifndef EVENT_ACTION_FOR_FINGPRINT
#define EVENT_ACTION_FOR_FINGPRINT 0x01
#endif

struct touchpanel_event {
    int touchpanel_id;
    struct __kernel_old_timeval time;
    int fid;
    int x;
    int y;
    int touch_state;
    int area_rate;
};

static inline int touchpanel_event_register_notifier(struct notifier_block *nb) { return 0; }
static inline int touchpanel_event_unregister_notifier(struct notifier_block *nb) { return 0; }
static inline int touchpanel_event_call_notifier(unsigned long action, void *data) { return 0; }

static inline int devm_gpio_request(struct device *dev, unsigned int gpio, const char *label)
{
    return gpio_request(gpio, label);
}
#endif
EOF

cp "$WORK/fp/compat/fp_618_compat.h" "$WORK/fp/compat/touchpanel_event_notify.h"

# Replace 5.10 wakelock.h wrapper with clean 6.18 wakeup_source wrapper
cat > "$WORK/fp/include/wakelock.h" <<'EOF'
#ifndef _LINUX_WAKELOCK_H
#define _LINUX_WAKELOCK_H
#include <linux/pm_wakeup.h>
#include <linux/device.h>
#include <linux/jiffies.h>

enum { WAKE_LOCK_SUSPEND, WAKE_LOCK_TYPE_COUNT };

struct wake_lock {
    struct wakeup_source *ws;
};

static inline void wake_lock_init(struct wake_lock *lock, int type, const char *name)
{
    lock->ws = wakeup_source_register(NULL, name ? name : "fp_wakelock");
}

static inline void wake_lock_destroy(struct wake_lock *lock)
{
    if (lock->ws) {
        wakeup_source_unregister(lock->ws);
        lock->ws = NULL;
    }
}

static inline void wake_lock(struct wake_lock *lock)
{
    if (lock->ws)
        __pm_stay_awake(lock->ws);
}

static inline void wake_lock_timeout(struct wake_lock *lock, long timeout)
{
    if (lock->ws)
        __pm_wakeup_event(lock->ws, jiffies_to_msecs(timeout));
}

static inline void wake_unlock(struct wake_lock *lock)
{
    if (lock->ws)
        __pm_relax(lock->ws);
}
#endif
EOF

python3 - "$WORK/fp" <<'PY'
import sys, re
from pathlib import Path

root = Path(sys.argv[1])
for cfile in list(root.glob('*.c')) + list(root.glob('*.h')) + list((root / 'include').glob('*.h')):
    if cfile.name == 'wakelock.h':
        continue
    s = cfile.read_text(errors='ignore')
    orig = s
    s = s.replace('strlcpy(', 'strscpy(')
    s = s.replace('PDE_DATA(', 'pde_data(')
    s = s.replace('class_create(THIS_MODULE,', 'class_create(')
    s = s.replace('struct timeval ', 'struct __kernel_old_timeval ')
    s = s.replace('netlink_cfg.cb_mutex = NULL;', '/* 6.18: cb_mutex removed */')
    # Fix platform_driver remove (both struct platform_device and oplus_fp_device)
    for m in re.finditer(r'\.remove\s*=\s*(\w+)\s*,', s):
        fn = m.group(1)
        m2 = re.search(rf'static int {fn}\((struct platform_device|oplus_fp_device)\s*\*', s)
        if m2:
            idx = m2.start()
            end = s.index('\n}\n', idx)
            body = s[idx:end+3].replace(f'static int {fn}(', f'static void {fn}(', 1)
            body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
            s = s[:idx] + body + s[end+3:]
    if s != orig:
        cfile.write_text(s)

# Fix proc_create file_operations -> proc_ops in oplus_fp_common.c
p = root / 'oplus_fp_common.c'
s = p.read_text(errors='ignore')
s = re.sub(r'static\s+(const\s+)?struct\s+file_operations\s+(fp_id_node_ctrl_fops|fp_id_node_read_fops|fp_id_fops|oplus_fp_id_fops|\w*proc\w*fops|\w*node\w*fops)\s*=\s*\{([^}]*)\};',
           lambda m: 'static const struct proc_ops ' + m.group(2) + ' = {' +
                     re.sub(r'\.owner\s*=\s*THIS_MODULE\s*,', '', m.group(3))
                     .replace('.read', '.proc_read')
                     .replace('.write', '.proc_write')
                     .replace('.open', '.proc_open')
                     .replace('.llseek', '.proc_lseek')
                     .replace('.release', '.proc_release') + '};',
           s, flags=re.S)
# Fallback: convert any remaining struct file_operations passed to proc_create
for m in re.finditer(r'proc_create\([^,]+,[^,]+,[^,]+,\s*&(\w+)\)', s):
    fops = m.group(1)
    pat = rf'static\s+(?:const\s+)?struct\s+file_operations\s+{fops}\s*=\s*\{{([^}}]*)\}};'
    m2 = re.search(pat, s, flags=re.S)
    if m2:
        body = re.sub(r'\.owner\s*=\s*THIS_MODULE\s*,', '', m2.group(1))
        body = body.replace('.read', '.proc_read').replace('.write', '.proc_write') \
                   .replace('.open', '.proc_open').replace('.llseek', '.proc_lseek') \
                   .replace('.release', '.proc_release')
        s = s[:m2.start()] + f'static const struct proc_ops {fops} = {{{body}}};' + s[m2.end():]
# 6.18 GKI: saved_command_line is not exported to modules
s = s.replace('extern char *saved_command_line;', 'static const char *fp_saved_cmdline = "";')
s = s.replace('saved_command_line', 'fp_saved_cmdline')
if 'MODULE_LICENSE(' not in s:
    s += '\nMODULE_DESCRIPTION("OPLUS Fingerprint Common Driver");\nMODULE_LICENSE("GPL v2");\n'
p.write_text(s)
PY

cat > "$WORK/fp/Kbuild" <<EOF
ccflags-y += -DQCOM_PLATFORM -DCONFIG_OPLUS_FINGERPRINT_GKI_ENABLE=1 -I$WORK/fp/compat -I$WORK/fp -I$WORK/fp/include -include $WORK/fp/compat/fp_618_compat.h -Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -Wno-implicit-fallthrough
obj-m += oplus_fp_common.o
obj-m += uff_fp_driver.o
uff_fp_driver-y := fp_driver.o fp_platform.o fingerprint_event.o fp_health.o fp_netlink.o
EOF

make -C "$KSRC" O="$KOUT" M="$WORK/fp" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j12 modules
for ko in $(find "$WORK/fp" -maxdepth 1 -name '*.ko' | sort); do
    llvm-strip --strip-debug "$ko"
    cp "$ko" "$OUT_BASE/fingerprint/"
done

echo "================================================================"
echo "=== [4] 100% Modversions CRC Verification for ALL new modules ==="
echo "================================================================"
python3 - "$KOUT/Module.symvers" "$WORK/sensors/Module.symvers" "$WORK/fp/Module.symvers" "$OUT_BASE"/nfc/*.ko "$OUT_BASE"/sensors/*.ko "$OUT_BASE"/fingerprint/*.ko <<'PY'
import sys, subprocess
msv, ssv, fpsv, *kos = sys.argv[1:]
syms = {}
for sv in (msv, ssv, fpsv):
    with open(sv) as f:
        for line in f:
            p = line.strip().split('\t')
            if len(p) >= 2:
                syms[p[1]] = int(p[0], 16)
ok = True
for ko in sorted(kos):
    out = subprocess.check_output(['modprobe', '--show-modversions', ko], text=True)
    lines = [l.strip().split() for l in out.splitlines() if l.strip()]
    bad = [(p[1], p[0], hex(syms.get(p[1], -1))) for p in lines if p[1] not in syms or syms[p[1]] != int(p[0], 16)]
    if bad:
        print(f"CRC FAIL: {ko.split('/')[-1]}: {bad[:5]}")
        ok = False
    else:
        print(f"CRC PASS: {ko.split('/')[-1]} ({len(lines)} imports)")
print(f"TOTAL PERIPHERAL MODULES: {len(kos)}, ALL_PASS={ok}")
sys.exit(0 if ok else 1)
PY
