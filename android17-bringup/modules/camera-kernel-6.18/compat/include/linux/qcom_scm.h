#ifndef _COMPAT_QCOM_SCM_H
#define _COMPAT_QCOM_SCM_H
#include <linux/firmware/qcom/qcom_scm.h>
static inline int qcom_scm_smmu_notify_secure_lut(u64 dev_id, bool secure) { return 0; }
static inline int qcom_scm_camera_protect_phy_lanes(bool protect, u64 regmask) { return 0; }
#endif
