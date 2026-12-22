#ifndef _COMPAT_MSM_MMRM_H
#define _COMPAT_MSM_MMRM_H
#include <linux/types.h>
#include <linux/err.h>
struct mmrm_client;
struct mmrm_client_data { u32 num_hw_blocks; u32 flags; };
struct mmrm_client_desc { u32 client_type; u32 client_info; u32 priority; void *pvt_data; void *notifier_callback_fn; };
static inline bool mmrm_client_check_scaling_supported(u32 t, u32 d) { return false; }
static inline struct mmrm_client *mmrm_client_register(struct mmrm_client_desc *d) { return NULL; }
static inline int mmrm_client_deregister(struct mmrm_client *c) { return 0; }
static inline int mmrm_client_set_value(struct mmrm_client *c, struct mmrm_client_data *d, unsigned long v) { return 0; }
static inline int mmrm_client_set_value_in_range(struct mmrm_client *c, struct mmrm_client_data *d, void *r) { return 0; }
#endif
