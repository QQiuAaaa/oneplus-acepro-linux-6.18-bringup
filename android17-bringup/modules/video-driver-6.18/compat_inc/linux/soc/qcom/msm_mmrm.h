#ifndef _COMPAT_MSM_MMRM_H
#define _COMPAT_MSM_MMRM_H
#include <linux/clk.h>
enum mmrm_client_type { MMRM_CLIENT_CLOCK = 0 };
enum mmrm_client_domain { MMRM_CLIENT_DOMAIN_VIDEO = 1 };
enum mmrm_client_priority { MMRM_CLIENT_PRIOR_HIGH = 0, MMRM_CLIENT_PRIOR_LOW = 1 };
enum mmrm_client_cb_type { MMRM_CLIENT_RESOURCE_VALUE_CHANGE = 1 };
struct mmrm_client { int dummy; };
struct mmrm_client_notifier_data {
	enum mmrm_client_cb_type cb_type;
	union { struct { unsigned long cur_val; unsigned long new_val; } val_chng; } cb_data;
	void *pvt_data;
};
struct mmrm_client_desc {
	enum mmrm_client_type client_type;
	struct {
		struct {
			struct clk *clk;
			const char *name;
			unsigned long num_hw_blocks;
			enum mmrm_client_domain client_domain;
			unsigned long client_id;
		} desc;
	} client_info;
	enum mmrm_client_priority priority;
	void *pvt_data;
	int (*notifier_callback_fn)(struct mmrm_client_notifier_data *notifier_data);
};
struct mmrm_client_data {
	unsigned long num_hw_blocks;
	unsigned long flags;
};
static inline bool mmrm_client_check_scaling_supported(enum mmrm_client_type t, u32 d) { return false; }
static inline struct mmrm_client *mmrm_client_register(struct mmrm_client_desc *d) { return NULL; }
static inline int mmrm_client_deregister(struct mmrm_client *c) { return 0; }
static inline int mmrm_client_set_value(struct mmrm_client *c, struct mmrm_client_data *d, unsigned long v) { return 0; }
#endif
