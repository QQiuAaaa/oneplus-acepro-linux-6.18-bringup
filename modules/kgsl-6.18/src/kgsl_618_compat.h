#ifndef _KGSL_618_COMPAT_H
#define _KGSL_618_COMPAT_H

#include <linux/vmalloc.h>
#include <linux/timer.h>
#include <linux/version.h>
#include <linux/mm.h>
#include <linux/iommu.h>
#include <linux/remoteproc.h>
#include <linux/dma-fence.h>

#ifndef del_timer
#define del_timer(t) timer_delete(t)
#endif
#ifndef del_timer_sync
#define del_timer_sync(t) timer_delete_sync(t)
#endif
#ifndef from_timer
#define from_timer(var, callback_timer, timer_fieldname) \
    timer_container_of(var, callback_timer, timer_fieldname)
#endif
#ifndef nth_page
#define nth_page(page, n) ((page) + (n))
#endif

int qcom_scm_kgsl_set_smmu_aperture(unsigned int num_context_bank);
int qcom_scm_kgsl_set_smmu_lpac_aperture(unsigned int num_context_bank);
int qcom_scm_kgsl_init_regs(u32 gpu_req);
int qcom_scm_kgsl_dcvs_tuning(u32 mingap, u32 penalty, u32 numbusy);
int qcom_scm_io_reset(void);
int qcom_scm_pas_shutdown_retry(u32 peripheral);
int rproc_set_state(struct rproc *rproc, bool state);

bool qcom_scm_dcvs_core_available(void);
bool qcom_scm_dcvs_ca_available(void);
int qcom_scm_dcvs_reset(void);
int qcom_scm_dcvs_init_v2(phys_addr_t addr, size_t size, int *version);
int qcom_scm_dcvs_init_ca_v2(phys_addr_t addr, size_t size);
int qcom_scm_dcvs_update(int level, s64 total_time, s64 busy_time);
int qcom_scm_dcvs_update_v2(int level, s64 total_time, s64 busy_time);
int qcom_scm_dcvs_update_ca_v2(int level, s64 total_time, s64 busy_time, int context_count);
struct devfreq; int msm_adreno_tz_set_dcvs_boost(struct devfreq *df, u32 boost);

#endif
