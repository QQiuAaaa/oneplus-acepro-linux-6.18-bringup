/* SPDX-License-Identifier: GPL-2.0-only */
/* 6.18 compatibility shims for the OPLUS charger port */
#ifndef __OPLUS_518_COMPAT_H
#define __OPLUS_518_COMPAT_H

#include <linux/version.h>
#include <linux/timer.h>
#include <linux/sched.h>
#include <linux/module.h>
#include <linux/device.h>

#ifndef CONFIG_QTI_PMIC_GLINK
#define CONFIG_QTI_PMIC_GLINK 1
#endif
#ifndef CONFIG_QTI_BATTERY_CHARGER
#define CONFIG_QTI_BATTERY_CHARGER 1
#endif

#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 16, 0)
#ifndef del_timer
#define del_timer(timer)		timer_delete(timer)
#endif
#ifndef del_timer_sync
#define del_timer_sync(timer)		timer_delete_sync(timer)
#endif
#endif

#endif /* __OPLUS_518_COMPAT_H */
