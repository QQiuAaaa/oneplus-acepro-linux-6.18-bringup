#include <linux/module.h>
#include <linux/firmware.h>
#include <linux/string.h>
#include "touchpanel_common.h"

int preconfig_power_control(struct touchpanel_data *ts)
{
	return 0;
}
EXPORT_SYMBOL(preconfig_power_control);

int reconfig_power_control(struct touchpanel_data *ts)
{
	return 0;
}
EXPORT_SYMBOL(reconfig_power_control);

bool tp_judge_ic_match(char *tp_ic_name)
{
	pr_info("[TP] tp_judge_ic_match: %s -> true\n", tp_ic_name ? tp_ic_name : "null");
	return true;
}
EXPORT_SYMBOL(tp_judge_ic_match);

int tp_judge_ic_match_commandline(struct panel_info *panel_data)
{
	return 0;
}
EXPORT_SYMBOL(tp_judge_ic_match_commandline);

int tp_util_get_vendor(struct hw_resource *hw_res, struct panel_info *panel_data)
{
	panel_data->tp_type = TP_BOE;
	if (panel_data->fw_name)
		snprintf(panel_data->fw_name, MAX_FW_NAME_LENGTH, "tp/21841/FW_S3910_BOE.img");
	if (panel_data->test_limit_name)
		snprintf(panel_data->test_limit_name, 100, "tp/21841/LIMIT_S3910_BOE.img");
	if (panel_data->manufacture_info.manufacture)
		strscpy(panel_data->manufacture_info.manufacture, "BOE", 8);
	return 0;
}
EXPORT_SYMBOL(tp_util_get_vendor);

int request_firmware_select(const struct firmware **firmware_p, const char *name, struct device *device)
{
	return request_firmware(firmware_p, name, device);
}
EXPORT_SYMBOL(request_firmware_select);

void display_esd_check_enable_bytouchpanel(int enable)
{
}
EXPORT_SYMBOL(display_esd_check_enable_bytouchpanel);

int register_devinfo(char *name, struct manufacture_info *info)
{
	return 0;
}
EXPORT_SYMBOL(register_devinfo);

int register_device_proc(char *name, char *version, char *manufacture)
{
	return 0;
}
EXPORT_SYMBOL(register_device_proc);
