// SPDX-License-Identifier: GPL-2.0-only
/*
 * 6.18 port shims for symbols normally provided by OPLUS vendor modules
 * (oplus_project, oplus_boot_mode, test-kit, panel event notifier, dwc3-msm...)
 * that are not part of this bring-up tree yet.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/notifier.h>
#include <linux/of.h>
#include <soc/oplus/system/oplus_project.h>
#include <soc/oplus/system/boot_mode.h>

unsigned int get_eng_version(void)
{
	return 0;
}

bool qpnp_is_power_off_charging(void)
{
	return get_boot_mode() == MSM_BOOT_MODE__CHARGE;
}

int oplus_mtk_gauge_init(void)
{
	return 0;
}

void oplus_dwc3_config_usbphy_pfunc(bool (*pfunc)(void))
{
}
