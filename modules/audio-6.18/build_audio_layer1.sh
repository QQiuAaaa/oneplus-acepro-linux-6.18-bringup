#!/usr/bin/env bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
DST=/var/tmp/audio-kernel-6.18
OP510=/opt/op_src/kernel/include
LOG=/dev/shm/audio_layer1.log

mkdir -p "$DST/compat618/inc/soc/qcom" "$DST/compat618/inc/linux"

# Copy subsystem_notif.h & msm_ion.h from 5.10 or create clean 6.18 compat shims
cat > "$DST/compat618/inc/soc/qcom/subsystem_notif.h" <<'EOF'
#ifndef _COMPAT_SUBSYSTEM_NOTIF_H
#define _COMPAT_SUBSYSTEM_NOTIF_H
#include <linux/notifier.h>
enum subsys_notif_type {
    SUBSYS_BEFORE_SHUTDOWN, SUBSYS_AFTER_SHUTDOWN,
    SUBSYS_BEFORE_POWERUP, SUBSYS_AFTER_POWERUP,
    SUBSYS_RAMDUMP_NOTIFICATION, SUBSYS_POWERUP_FAILURE,
    SUBSYS_PROXY_VOTE, SUBSYS_PROXY_UNVOTE,
    SUBSYS_SOC_RESET, SUBSYS_NOTIF_TYPE_COUNT
};
struct notif_data { bool crashed; bool enable_ramdump; bool enable_mini_ramdumps; bool no_auth; struct platform_device *pdev; };
static inline void *subsys_notif_register_notifier(const char *subsys_name, struct notifier_block *nb) { return NULL; }
static inline int subsys_notif_unregister_notifier(void *subsys_handle, struct notifier_block *nb) { return 0; }
#endif
EOF

cat > "$DST/compat618/inc/linux/msm_ion.h" <<'EOF'
#ifndef _COMPAT_MSM_ION_H
#define _COMPAT_MSM_ION_H
#include <linux/dma-buf.h>
#endif
EOF

# Build ONLY ipc/ and dsp/ first (Layer 1)
cat > "$DST/Kbuild" <<'EOF'
obj-y := ipc/ dsp/
EOF

make -k -C "$KSRC" O="$KOUT" M="$DST" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 \
    MODNAME=qti_audio AUDIO_ROOT="$DST" CONFIG_ARCH_WAIPIO=y \
    EXTRA_CFLAGS="-Wno-error -Wno-missing-prototypes -Wno-unused-function -Wno-unused-variable -I$DST/include -I$DST/include/uapi -I$DST/include/uapi/audio -I$DST/compat618/inc -include $DST/config/waipioautoconf.h -include $DST/compat618/audio_618_compat.h" \
    modules > "$LOG" 2>&1 || true

echo "=== Layer 1 (ipc + dsp) errors ==="
grep -E ' error: |fatal error:' "$LOG" | head -n 60 || true
echo "=== Built .ko in ipc/ and dsp/ ==="
find "$DST/ipc" "$DST/dsp" -name '*.ko' 2>/dev/null | sort
