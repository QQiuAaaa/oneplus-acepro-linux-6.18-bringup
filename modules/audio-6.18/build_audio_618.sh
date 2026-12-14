#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DST=/var/tmp/audio-kernel-6.18
OP510=/opt/op_src/kernel/include
LOG=/dev/shm/audio_build_err2.log

mkdir -p "$DST/compat618/inc/linux/soc/qcom" "$DST/compat618/inc/sound"

# 1. ipc_logging.h stub (no-op in 6.18)
cat > "$DST/compat618/inc/linux/ipc_logging.h" <<'EOF'
#ifndef _COMPAT_IPC_LOGGING_H
#define _COMPAT_IPC_LOGGING_H
#include <linux/types.h>
static inline void *ipc_log_context_create(int max_num_pages, const char *modname, uint16_t user_version) { return NULL; }
static inline int ipc_log_context_destroy(void *ctxt) { return 0; }
#define ipc_log_string(ctxt, fmt, ...) do {} while (0)
#endif
EOF

# 2. fsa4480-i2c.h stub (Type-C analog audio switch optional)
cat > "$DST/compat618/inc/linux/soc/qcom/fsa4480-i2c.h" <<'EOF'
#ifndef _COMPAT_FSA4480_I2C_H
#define _COMPAT_FSA4480_I2C_H
#include <linux/notifier.h>
#include <linux/of.h>
enum fsa_function { FSA_MIC_GND_SWAP, FSA_USBC_ORIENTATION_CC1, FSA_USBC_ORIENTATION_CC2, FSA_USBC_DISPLAYPORT_DISCONNECTED, FSA_EVENT_MAX };
static inline int fsa4480_switch_event(struct device_node *node, enum fsa_function event) { return 0; }
static inline int fsa4480_reg_notifier(struct notifier_block *nb, struct device_node *node) { return 0; }
static inline int fsa4480_unreg_notifier(struct notifier_block *nb, struct device_node *node) { return 0; }
#endif
EOF

# 3. msm_ext_display.h stub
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

# 4. Copy wcd-dsp-mgr.h & msmcal-hwdep.h if present in 5.10 kernel include
cp "$OP510/sound/wcd-dsp-mgr.h" "$DST/compat618/inc/sound/" 2>/dev/null || true
cp "$OP510/uapi/sound/msmcal-hwdep.h" "$DST/compat618/inc/sound/" 2>/dev/null || true
cp "$OP510/sound/msmcal-hwdep.h" "$DST/compat618/inc/sound/" 2>/dev/null || true
# 5. ion.h minimal stub (6.18 uses dma_buf/dma_heap)
cat > "$DST/compat618/inc/linux/ion.h" <<'EOF'
#ifndef _COMPAT_ION_H
#define _COMPAT_ION_H
#include <linux/dma-buf.h>
#endif
EOF

make -k -C "$KSRC" O="$KOUT" M="$DST" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 \
    MODNAME=qti_audio AUDIO_ROOT="$DST" CONFIG_ARCH_WAIPIO=y \
    EXTRA_CFLAGS="-Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -I$DST/include -I$DST/include/uapi -I$DST/include/uapi/audio -I$DST/compat618/inc -include $DST/compat618/audio_618_compat.h" \
    modules > "$LOG" 2>&1 || true

echo "=== Total error lines ==="
grep -c ' error: ' "$LOG" || true
echo "=== Top 35 unique error patterns ==="
grep ' error: ' "$LOG" | sed -E 's/^[^:]+:[0-9]+:[0-9]+: error: //' | sort | uniq -c | sort -nr | head -n 35
echo "=== Built .ko so far ==="
find "$DST" -name '*.ko' | sort
