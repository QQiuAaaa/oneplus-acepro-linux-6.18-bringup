#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
OP_SRC=/home/qqqiuci/kernel_workspace
SRC510="$OP_SRC/vendor/qcom/opensource/audio-kernel"
OPLUS_AUD="$OP_SRC/vendor/oplus/kernel/audio"
OP_INC="$OP_SRC/kernel_platform/common/include"
BRINGUP=/home/qqqiuci/acepro-6.18/oneplus-acepro-linux-6.18-bringup/modules/audio-6.18
DST=/var/tmp/audio-kernel-6.18
OUT_KOS=/home/qqqiuci/acepro-6.18/out_modules/audio

echo "=== [1] Preparing clean /var/tmp/audio-kernel-6.18 ==="
rm -rf "$DST"
cp -a "$SRC510" "$DST"
rm -rf "$DST/oplus"
mkdir -p "$DST/compat618/inc/linux/soc/qcom" \
         "$DST/compat618/inc/soc/qcom" \
         "$DST/compat618/inc/linux/pinctrl" \
         "$DST/compat618/inc/sound" \
         "$DST/compat618/inc/dt-bindings/sound" \
         "$OUT_KOS"

echo "=== [2] Creating 6.18 compat headers ==="
cat > "$DST/compat618/audio_618_compat.h" <<'EOF'
#ifndef _AUDIO_618_COMPAT_H
#define _AUDIO_618_COMPAT_H
#include <linux/version.h>
#include <linux/string.h>
#ifndef strlcpy
#define strlcpy strscpy
#endif
struct soc_multi_mixer_control {
	int min, max, platform_max, count;
	unsigned int reg, rreg, shift, rshift, invert;
};
#endif
EOF

cat > "$DST/compat618/inc/linux/ipc_logging.h" <<'EOF'
#ifndef _COMPAT_IPC_LOGGING_H
#define _COMPAT_IPC_LOGGING_H
#include <linux/types.h>
static inline void *ipc_log_context_create(int max_num_pages, const char *modname, uint16_t user_version) { return NULL; }
static inline int ipc_log_context_destroy(void *ctxt) { return 0; }
#define ipc_log_string(ctxt, fmt, ...) do {} while (0)
#endif
EOF

cat > "$DST/compat618/inc/linux/soc/qcom/fsa4480-i2c.h" <<'EOF'
#ifndef _COMPAT_FSA4480_I2C_H
#define _COMPAT_FSA4480_I2C_H
#include <linux/notifier.h>
#include <linux/of.h>
enum fsa_function { FSA_MIC_GND_SWAP, FSA_USBC_ORIENTATION_CC1, FSA_USBC_ORIENTATION_CC2, FSA_USBC_DISPLAYPORT_DISCONNECTED, FSA_EVENT_MAX };
static inline int fsa4480_switch_event(struct device_node *node, enum fsa_function event) { return 0; }
static inline int fsa4480_reg_notifier(struct notifier_block *nb, struct device_node *node) { return 0; }
static inline int fsa4480_unreg_notifier(struct notifier_block *nb, struct device_node *node) { return 0; }
static inline int fsa4480_check_cross_conn(struct device_node *node) { return 0; }
#endif
EOF

cat > "$DST/compat618/inc/linux/soc/qcom/msm_ext_display.h" <<'EOF'
#ifndef _COMPAT_MSM_EXT_DISPLAY_H
#define _COMPAT_MSM_EXT_DISPLAY_H
#include <linux/platform_device.h>
enum msm_ext_disp_type { EXT_DISPLAY_TYPE_HDMI, EXT_DISPLAY_TYPE_DP, EXT_DISPLAY_TYPE_MAX };
enum msm_ext_disp_cable_state { EXT_DISPLAY_CABLE_DISCONNECT, EXT_DISPLAY_CABLE_CONNECT, EXT_DISPLAY_CABLE_STATE_MAX };
struct msm_ext_disp_audio_setup_params { u32 sample_rate_hz; u32 num_of_channels; u32 channel_allocation; u32 level_shift; bool down_mix; bool sample_present; };
struct msm_ext_disp_audio_edid_blk { u8 *audio_data_blk; unsigned int audio_data_blk_size; u8 *spk_alloc_data_blk; unsigned int spk_alloc_data_blk_size; };
struct msm_ext_disp_audio_codec_ops {
    int (*audio_info_setup)(struct platform_device *pdev, struct msm_ext_disp_audio_setup_params *params);
    int (*get_audio_edid_blk)(struct platform_device *pdev, struct msm_ext_disp_audio_edid_blk *blk);
    int (*cable_status)(struct platform_device *pdev, u32 vote);
    int (*get_intf_id)(struct platform_device *pdev);
    int (*teardown_done)(struct platform_device *pdev);
    int (*acknowledge)(struct platform_device *pdev, u32 ack);
    int (*ready)(struct platform_device *pdev);
};
struct msm_ext_disp_init_data { enum msm_ext_disp_type type; struct platform_device *pdev; void *intf_data; struct msm_ext_disp_audio_codec_ops codec_ops; };
static inline int msm_hdmi_register_audio_codec(struct platform_device *pdev, struct msm_ext_disp_audio_codec_ops *ops) { return -ENODEV; }
#endif
EOF

cat > "$DST/compat618/inc/linux/qti-regmap-debugfs.h" <<'EOF'
#ifndef _COMPAT_QTI_REGMAP_DEBUGFS_H
#define _COMPAT_QTI_REGMAP_DEBUGFS_H
#include <linux/regmap.h>
static inline int devm_regmap_qti_debugfs_register(struct device *dev, struct regmap *map) { return 0; }
static inline void devm_regmap_qti_debugfs_unregister(struct device *dev, struct regmap *map) {}
#endif
EOF

cat > "$DST/compat618/inc/linux/pinctrl/qcom-pinctrl.h" <<'EOF'
#ifndef _COMPAT_QCOM_PINCTRL_H
#define _COMPAT_QCOM_PINCTRL_H
#include <linux/types.h>
static inline int msm_gpio_mpm_wake_set(unsigned int gpio, bool on) { return 0; }
#endif
EOF

cat > "$DST/compat618/inc/linux/ion.h" <<'EOF'
#ifndef _COMPAT_ION_H
#define _COMPAT_ION_H
#include <linux/dma-buf.h>
#endif
EOF

cat > "$DST/compat618/inc/linux/msm_ion.h" <<'EOF'
#ifndef _COMPAT_MSM_ION_H
#define _COMPAT_MSM_ION_H
#include <linux/dma-buf.h>
#endif
EOF

cp "$OP_INC/sound/wcd-dsp-mgr.h" "$DST/compat618/inc/sound/" 2>/dev/null || cat > "$DST/compat618/inc/sound/wcd-dsp-mgr.h" <<'EOF'
#ifndef _COMPAT_WCD_DSP_MGR_H
#define _COMPAT_WCD_DSP_MGR_H
static inline int wcd_dsp_mgr_init(void) { return 0; }
static inline void wcd_dsp_mgr_exit(void) {}
#endif
EOF
cp "$OP_INC/soc/qcom/subsystem_notif.h" "$DST/compat618/inc/soc/qcom/" 2>/dev/null || cat > "$DST/compat618/inc/soc/qcom/subsystem_notif.h" <<'EOF'
#ifndef _COMPAT_SUBSYSTEM_NOTIF_H
#define _COMPAT_SUBSYSTEM_NOTIF_H
enum subsys_notif_type { SUBSYS_BEFORE_SHUTDOWN, SUBSYS_AFTER_SHUTDOWN, SUBSYS_BEFORE_POWERUP, SUBSYS_AFTER_POWERUP, SUBSYS_RAMDUMP_NOTIFICATION, SUBSYS_POWERUP_FAILURE, SUBSYS_PROXY_VOTE, SUBSYS_PROXY_UNVOTE, SUBSYS_SOC_RESET };
#endif
EOF
cp "$OP_INC/uapi/sound/msmcal-hwdep.h" "$DST/compat618/inc/sound/" 2>/dev/null || true
cp "$OP_INC/sound/msmcal-hwdep.h" "$DST/compat618/inc/sound/" 2>/dev/null || true

if [ -f "$DST/include/dt-bindings/sound/audio-codec-port-types.h" ]; then
    cp "$DST/include/dt-bindings/sound/audio-codec-port-types.h" "$DST/compat618/inc/dt-bindings/sound/"
else
    cat > "$DST/compat618/inc/dt-bindings/sound/audio-codec-port-types.h" <<'EOF'
#ifndef _AUDIO_CODEC_PORT_TYPES_H
#define _AUDIO_CODEC_PORT_TYPES_H
#define HPH_L 1
#define HPH_R 2
#define CLSH 3
#define COMP_L 4
#define COMP_R 5
#define LO 6
#define DSD_L 7
#define DSD_R 8
#define MBHC 9
#define ADC1 10
#define ADC2 11
#define ADC3 12
#define ADC4 13
#define DMIC0 14
#define DMIC1 15
#define DMIC2 16
#define DMIC3 17
#define DMIC4 18
#define DMIC5 19
#define DMIC6 20
#define DMIC7 21
#define SPKR_L 22
#define SPKR_L_COMP 23
#define SPKR_L_BOOST 24
#define SPKR_L_VI 25
#define SPKR_R 26
#define SPKR_R_COMP 27
#define SPKR_R_BOOST 28
#define SPKR_R_VI 29
#define HAPTICS 30
#endif
EOF
fi

echo "=== [3] Integrating OPLUS audio_extend_drv.c (CONFIG_AUDIO_EXTEND_DRV) ==="
cp "$OPLUS_AUD/asoc/audio_extend_drv.c" "$DST/asoc/audio_extend_drv.c"

# Enable CONFIG_AUDIO_EXTEND_DRV in waipioauto.conf and waipioautoconf.h
echo 'export CONFIG_AUDIO_EXTEND_DRV=m' >> "$DST/config/waipioauto.conf"
echo '#define CONFIG_AUDIO_EXTEND_DRV 1' >> "$DST/config/waipioautoconf.h"

# Add audio_extend_dlkm to asoc/Kbuild
cat >> "$DST/asoc/Kbuild" <<'EOF'

# OPLUS Audio Extend Driver (routes TERT_MI2S -> dual TFA9874)
AUDIO_EXTEND_OBJS += audio_extend_drv.o
obj-$(CONFIG_AUDIO_EXTEND_DRV) += audio_extend_dlkm.o
audio_extend_dlkm-y := $(AUDIO_EXTEND_OBJS)
EOF

echo "=== [4] Applying Layer 1-5 + final4 + audio_extend 6.18 patches ==="
python3 "$BRINGUP/patch_audio_layer1.py"
python3 "$BRINGUP/fix_audio_layer1_b.py"
python3 "$BRINGUP/fix_audio_layer1_c.py"
python3 "$BRINGUP/patch_audio_layer2.py"
python3 "$BRINGUP/fix_audio_layer2_b.py"
python3 "$BRINGUP/patch_audio_layer345.py"
python3 "$BRINGUP/fix_audio_final4.py"

# Restore soc_multi_mixer_control in audio_618_compat.h (fix_audio_layer1_b overwrote it)
cat > "$DST/compat618/audio_618_compat.h" <<'EOF'
#ifndef _AUDIO_618_COMPAT_H
#define _AUDIO_618_COMPAT_H
#include <linux/version.h>
#include <linux/string.h>
#ifndef strlcpy
#define strlcpy strscpy
#endif
struct soc_multi_mixer_control {
	int min, max, platform_max, count;
	unsigned int reg, rreg, shift, rshift, invert;
};
#endif
EOF

# Restore qcom-pinctrl.h stub AFTER patch_audio_layer345.py
cat > "$DST/compat618/inc/linux/pinctrl/qcom-pinctrl.h" <<'EOF'
#ifndef _COMPAT_QCOM_PINCTRL_H
#define _COMPAT_QCOM_PINCTRL_H
#include <linux/types.h>
static inline int msm_gpio_mpm_wake_set(unsigned int gpio, bool on) { return 0; }
#endif
EOF

# Fix swr_device_match const device_driver* in soc/soundwire.c
sed -i -E 's/static int swr_device_match\(struct device \*([^,]+),\s*struct device_driver \*([^)]+)\)/static int swr_device_match(struct device *\1, const struct device_driver *\2)/g' "$DST/soc/soundwire.c"

# 6.18: audpkt_ion_dlkm uses DMA_BUF namespace symbols
echo 'MODULE_IMPORT_NS("DMA_BUF");' >> "$DST/dsp/msm_audio_ion.c"

# Sync waipioautoconf.h disabled codecs
sed -i -E 's|^#define CONFIG_SND_SOC_WCD937X.*|/* disabled */|g; s|^#define CONFIG_SND_SOC_MSM_HDMI_CODEC_RX.*|/* disabled */|g; s|^#define CONFIG_SND_SWR_HAPTICS.*|/* disabled */|g' "$DST/config/waipioautoconf.h"

cat > "$DST/Kbuild" <<'EOF'
obj-y := ipc/ dsp/ soc/ asoc/ asoc/codecs/ asoc/codecs/lpass-cdc/ asoc/codecs/wsa883x/ asoc/codecs/wcd938x/
EOF


# Runtime-verified 6.18 waipio.c fixes (optional ext-disp/btfmslim links, dangling HAP_IN route, non-fatal MBHC without fsa4480)
python3 - "$DST/asoc/waipio.c" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()

# (a) Filter dangling HAP_IN route that causes -ENODEV in 6.18 ASoC
old_hap = '\tret = snd_soc_of_parse_audio_routing(card, "qcom,audio-routing");\n\tif (ret) {\n\t\tdev_err(&pdev->dev, "%s: parse audio routing failed, err:%d\\n",\n\t\t\t__func__, ret);\n\t\tgoto err;\n\t}'
new_hap = old_hap + '''
\tif (card->of_dapm_routes && card->num_of_dapm_routes > 0) {
\t\tstruct snd_soc_dapm_route *__r = (struct snd_soc_dapm_route *)card->of_dapm_routes;
\t\tint __i, __out = 0;
\t\tfor (__i = 0; __i < card->num_of_dapm_routes; __i++) {
\t\t\tif (__r[__i].sink && !strcmp(__r[__i].sink, "HAP_IN"))
\t\t\t\tcontinue;
\t\t\tif (__out != __i)
\t\t\t\t__r[__out] = __r[__i];
\t\t\t__out++;
\t\t}
\t\tcard->num_of_dapm_routes = __out;
\t}'''
if 'strcmp(__r[__i].sink, "HAP_IN")' not in s and old_hap in s:
    s = s.replace(old_hap, new_hap, 1)

# (b) Drop optional 5.10-only msm-ext-disp & btfmslim DAI links when absent
old_reg = '\tret = devm_snd_soc_register_card(&pdev->dev, card);'
new_reg = '''\t{
\t\tint __i, __j, __out = 0;
\t\tfor (__i = 0; __i < card->num_links; __i++) {
\t\t\tstruct snd_soc_dai_link *__l = &card->dai_link[__i];
\t\t\tbool __drop = false;
\t\t\tfor (__j = 0; __j < __l->num_codecs; __j++) {
\t\t\t\tstruct snd_soc_dai_link_component *__c = &__l->codecs[__j];
\t\t\t\tif (__c->name &&
\t\t\t\t    (strstr(__c->name, "msm-ext-disp") || strstr(__c->name, "btfmslim")) &&
\t\t\t\t    !snd_soc_find_dai(__c)) {
\t\t\t\t\t__drop = true;
\t\t\t\t\tbreak;
\t\t\t\t}
\t\t\t}
\t\t\tif (!__drop) {
\t\t\t\tif (__out != __i)
\t\t\t\t\tcard->dai_link[__out] = card->dai_link[__i];
\t\t\t\t__out++;
\t\t\t}
\t\t}
\t\tcard->num_links = __out;
\t}
''' + old_reg
if 'strstr(__c->name, "msm-ext-disp")' not in s and old_reg in s:
    s = s.replace(old_reg, new_reg, 1)

# (c) Non-fatal MBHC start when fsa4480-i2c-handle is absent
old_mbhc = '\tif (ret) {\n\t\tdev_err(component->dev, "%s: mbhc hs detect failed, err:%d\\n",\n\t\t\t__func__, ret);\n\t\tgoto err_hs_detect;\n\t}'
new_mbhc = '\tif (ret) {\n\t\tdev_warn(component->dev, "%s: mbhc hs detect failed (err:%d, fsa4480 absent?), continuing card registration\\n",\n\t\t\t__func__, ret);\n\t\tkfree(mbhc_calibration);\n\t\treturn 0;\n\t}'
if 'continuing card registration' not in s and old_mbhc in s:
    s = s.replace(old_mbhc, new_mbhc, 1)

p.write_text(s)
PY

echo "=== [5] Building ALL AudioReach + audio_extend_dlkm modules ==="
make -C "$KSRC" O="$KOUT" M="$DST" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j12 \
    MODNAME=qti_audio AUDIO_ROOT="$DST" CONFIG_ARCH_WAIPIO=y \
    EXTRA_CFLAGS="-Wno-error -Wno-incompatible-pointer-types-discards-qualifiers -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -I$DST/include -I$DST/include/uapi -I$DST/include/uapi/audio -I$DST/compat618/inc -include $DST/config/waipioautoconf.h -include $DST/compat618/audio_618_compat.h" \
    modules

echo "=== [6] Building tfa98xx-v6_dlkm.ko ==="
TFA_WORK=/dev/shm/tfa_build_618
rm -rf "$TFA_WORK"
mkdir -p "$TFA_WORK/tfa"
cp -a "$OPLUS_AUD/asoc/codecs/tfa98xx-v6/." "$TFA_WORK/tfa/"

python3 - "$TFA_WORK/tfa/tfa98xx_v6.c" "$TFA_WORK/tfa/tfa_container_v6.c" "$TFA_WORK/tfa/tfa_dsp_v6.c" <<'PY'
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
    m = re.search(r'static int tfa98xx_i2c_remove\(struct i2c_client \*(\w+)\)', s)
    if m:
        idx = m.start()
        end = s.index('\n}\n', idx)
        body = s[idx:end+3].replace('static int tfa98xx_i2c_remove(', 'static void tfa98xx_i2c_remove(', 1)
        body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
        s = s[:idx] + body + s[end+3:]
    s = re.sub(r'static int tfa98xx_i2c_probe\(struct i2c_client \*(\w+),\s*const struct i2c_device_id \*(\w+)\)',
               r'static int tfa98xx_i2c_probe(struct i2c_client *\1)', s)
    p.write_text(s)
PY

cat > "$TFA_WORK/tfa/Kbuild" <<EOF
obj-m := tfa98xx-v6_dlkm.o
tfa98xx-v6_dlkm-y := tfa98xx_v6.o tfa_container_v6.o tfa_dsp_v6.o tfa_init_v6.o
ccflags-y += -I$TFA_WORK/tfa -I$DST/include -I$DST/include/uapi -I$DST/compat618/inc -DCONFIG_SND_SOC_TFA98XX=1 -DOPLUS_ARCH_EXTENDS=1 -DOPLUS_FEATURE_SPEAKER_MUTE=1 -Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -Wno-implicit-fallthrough
EOF

make -C "$KSRC" O="$KOUT" M="$TFA_WORK/tfa" KBUILD_EXTRA_SYMBOLS="$DST/Module.symvers" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j12 modules

echo "=== [7] Stripping & CRC-verifying ALL audio .ko modules ==="
rm -f "$OUT_KOS"/*.ko
KOS=$(find "$DST" -name '*.ko' | sort)
for ko in $KOS "$TFA_WORK/tfa/tfa98xx-v6_dlkm.ko"; do
    llvm-strip --strip-debug "$ko"
    cp "$ko" "$OUT_KOS/"
done

python3 - "$KOUT/Module.symvers" "$DST/Module.symvers" "$OUT_KOS"/*.ko <<'PY'
import sys, subprocess
msv, lsv, *kos = sys.argv[1:]
syms = {}
for sv in (msv, lsv):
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
print(f"TOTAL AUDIO MODULES: {len(kos)}, ALL_PASS={ok}")
sys.exit(0 if ok else 1)
PY
