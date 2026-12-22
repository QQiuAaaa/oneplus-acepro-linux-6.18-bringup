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
