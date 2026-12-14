// SPDX-License-Identifier: GPL-2.0-only
#include <linux/bootconfig.h>
#include <linux/init.h>
#include <linux/iommu.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/msm_drm_notify.h>
#include <linux/notifier.h>
#include <linux/of.h>
#include <linux/string.h>
#include <soc/oplus/system/boot_mode.h>
#include <soc/oplus/system/oplus_project.h>

static BLOCKING_NOTIFIER_HEAD(cape_display_chain);
static int cape_boot_mode;
char verified_bootstate[16];
EXPORT_SYMBOL(verified_bootstate);

int qcom_iommu_get_mappings_configuration(struct iommu_domain *domain);

static bool cape_is_oneplus_cape(void)
{
	return of_machine_is_compatible("oneplus,cape") ||
	       of_machine_is_compatible("qcom,cape-mtp") ||
	       of_machine_is_compatible("qcom,cape");
}

static void cape_commandline_value(const char *key, char *dst, size_t size)
{
	char pattern[80];
	const char *value;
	size_t len;

	snprintf(pattern, sizeof(pattern), "%s=", key);
	value = strstr(saved_command_line, pattern);
	if (!value)
		return;

	value += strlen(pattern);
	len = min(strcspn(value, " \n"), size - 1);
	memcpy(dst, value, len);
	dst[len] = '\0';
}

unsigned int get_project(void)
{
	char value[16] = {};
	unsigned int project;

	cape_commandline_value("oplusboot.prjname", value, sizeof(value));
	if (!kstrtouint(value, 10, &project) && project)
		return project;

	return cape_is_oneplus_cape() ? 21841 : 0;
}
EXPORT_SYMBOL(get_project);

unsigned int get_prj(void)
{
	return get_project();
}
EXPORT_SYMBOL(get_prj);

int get_boot_mode(void)
{
	return cape_boot_mode;
}
EXPORT_SYMBOL(get_boot_mode);

int msm_drm_register_client(struct notifier_block *nb)
{
	return blocking_notifier_chain_register(&cape_display_chain, nb);
}
EXPORT_SYMBOL(msm_drm_register_client);

int msm_drm_unregister_client(struct notifier_block *nb)
{
	return blocking_notifier_chain_unregister(&cape_display_chain, nb);
}
EXPORT_SYMBOL(msm_drm_unregister_client);

int msm_drm_notifier_call_chain(unsigned long event, void *data)
{
	return blocking_notifier_call_chain(&cape_display_chain, event, data);
}
EXPORT_SYMBOL(msm_drm_notifier_call_chain);

int qcom_iommu_get_mappings_configuration(struct iommu_domain *domain)
{
	/* Upstream SMMU uses the standard non-fast stage-1 mapping path. */
	return domain ? 0 : -EINVAL;
}
EXPORT_SYMBOL(qcom_iommu_get_mappings_configuration);

static void __init cape_boot_value(const char *key, char *dst, size_t size)
{
	const char *value = NULL;
	char pattern[80];

#ifdef CONFIG_BOOT_CONFIG
	value = xbc_find_value(key, NULL);
#endif
	if (!value) {
		snprintf(pattern, sizeof(pattern), "%s=", key);
		value = strstr(saved_command_line, pattern);
		if (value)
			value += strlen(pattern);
	}
	if (value) {
		size_t len = min(strcspn(value, " \n"), size - 1);

		memcpy(dst, value, len);
		dst[len] = '\0';
	}
}

static int __init cape_board_init(void)
{
	char mode[32] = {};

	if (!cape_is_oneplus_cape())
		return 0;
	cape_boot_value("androidboot.verifiedbootstate", verified_bootstate,
			sizeof(verified_bootstate));
	cape_boot_value("androidboot.mode", mode, sizeof(mode));
	if (!strcmp(mode, "charger"))
		cape_boot_mode = MSM_BOOT_MODE__CHARGE;
	else if (!strcmp(mode, "recovery"))
		cape_boot_mode = MSM_BOOT_MODE__RECOVERY;
	return 0;
}
subsys_initcall(cape_board_init);
