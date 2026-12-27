// SPDX-License-Identifier: GPL-2.0-only
/*
 * OnePlus Ace Pro (PLK110) - BOE RM692E5 1080x2412 DSC command-mode panel.
 *
 * The init/off sequences below are generated from the downstream vendor entry
 * dsi_panel_oplus_boe_rm692e5_1080_2412_dsc_cmd.dtsi (120 Hz variant),
 * preserving exact MIPI DSI packet types (0x05/0x15/0x39 DCS vs Generic).
 * Plumbing (regulators, GPIO_ACTIVE_LOW reset, LP-mode commands, DSC PPS,
 * backlight) follows upstream drivers/gpu/drm/panel/panel-raydium-rm692e5.c.
 */

#include <linux/backlight.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/kobject.h>
#include <linux/module.h>
#include <linux/msm_drm_notify.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>
#include <linux/sysfs.h>
#include <linux/workqueue.h>

#include <drm/display/drm_dsc.h>
#include <drm/display/drm_dsc_helper.h>
#include <drm/drm_mipi_dsi.h>
#include <drm/drm_modes.h>
#include <drm/drm_panel.h>
#include <drm/drm_connector.h>
#include <drm/drm_crtc.h>

struct oneplus_rm692e5 {
	struct drm_panel panel;
	struct mipi_dsi_device *dsi;
	struct drm_dsc_config dsc;
	struct regulator_bulk_data supplies[2];
	struct gpio_desc *reset_gpio;
	struct gpio_desc *vout_gpio;
	struct drm_connector *connector;
	bool boot_supplies_enabled;
	struct mutex bl_lock;
	bool hbm_on;
	bool panel_enabled;
	u16 last_dbv;
	struct delayed_work dimlayer_work;
};

static inline struct oneplus_rm692e5 *to_oneplus_rm692e5(struct drm_panel *panel)
{
	return container_of(panel, struct oneplus_rm692e5, panel);
}

static void oneplus_rm692e5_notify(unsigned long event, int blank)
{
	struct msm_drm_notifier notification = {
		.id = MSM_DRM_PRIMARY_DISPLAY,
		.data = &blank,
	};

	msm_drm_notifier_call_chain(event, &notification);
}

static int g_oplus_dimlayer_hbm;
static int g_oplus_fppress;
static u32 g_oplus_nit_brightness;
static int oneplus_rm692e5_write_dbv(struct mipi_dsi_device *dsi, u16 dbv);
static int oneplus_rm692e5_set_hbm(struct oneplus_rm692e5 *ctx, bool enable);

static void oneplus_rm692e5_dimlayer_work_fn(struct work_struct *work)
{
	struct oneplus_rm692e5 *ctx = container_of(to_delayed_work(work),
						   struct oneplus_rm692e5,
						   dimlayer_work);

	if (ctx->panel_enabled && (g_oplus_dimlayer_hbm > 0 || g_oplus_fppress > 0))
		oneplus_rm692e5_set_hbm(ctx, true);
}

static void oneplus_rm692e5_notify_fp(bool ui_ready)
{
	int data = ui_ready ? 1 : 0;
	struct msm_drm_notifier notification = {
		.id = MSM_DRM_PRIMARY_DISPLAY,
		.data = &data,
	};

	msm_drm_notifier_call_chain(MSM_DRM_ONSCREENFINGERPRINT_EVENT, &notification);
}

static void oneplus_rm692e5_reset(struct oneplus_rm692e5 *ctx)
{
	/*
	 * Downstream: qcom,mdss-dsi-reset-sequence = <1 10>, <0 5>, <1 32>;
	 * (physical voltage: HIGH 10 ms -> LOW 5 ms -> HIGH 32 ms).
	 * With GPIO_ACTIVE_LOW in DT, logical 0 = HIGH (deasserted) and
	 * logical 1 = LOW (reset asserted).
	 */
	gpiod_set_value_cansleep(ctx->reset_gpio, 0);
	usleep_range(10000, 11000);
	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	usleep_range(5000, 6000);
	gpiod_set_value_cansleep(ctx->reset_gpio, 0);
	usleep_range(32000, 33000);
}

static void oneplus_rm692e5_on(struct mipi_dsi_multi_context *dsi_ctx)
{
	dsi_ctx->dsi->mode_flags |= MIPI_DSI_MODE_LPM;

	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xf4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x00, 0xff);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x01, 0xb3);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x02, 0xcc);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x03, 0x29);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x04, 0x74);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x05, 0x72);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x06, 0xdd);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x07, 0x25);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x08, 0x18);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x09, 0x61);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0a, 0x35);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0b, 0x01);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0c, 0xf4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0d, 0x0c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xf4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1b, 0xf0);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1c, 0x7f);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1d, 0xde);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1e, 0x13);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1f, 0x13);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x20, 0x2a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x21, 0xd7);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x22, 0x5d);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x23, 0x82);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x24, 0x11);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x25, 0x56);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x26, 0x13);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x27, 0x40);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x28, 0xcf);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x29, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xf4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0d, 0xc0);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0e, 0xff);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x0f, 0xf9);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x10, 0x0b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x11, 0x5e);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x12, 0xb2);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x13, 0x5c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x14, 0x77);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x15, 0x09);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x16, 0x46);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x17, 0x58);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x18, 0x4d);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x19, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1a, 0x3d);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x1b, 0x03);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xd2);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x50, 0x12);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x51, 0xa0);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x52, 0x30);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x53, 0x09);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x54, 0x6c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x55, 0x04);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x56, 0x38);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x58, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x59, 0x0c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x5a, 0x02);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x5b, 0x1c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x5c, 0x01);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x5d, 0x9a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x5e, 0x19);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x5f, 0x01);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x60, 0x03);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x61, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x62, 0x0a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x63, 0x0c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x64, 0x08);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x65, 0xbb);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x66, 0x0a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x67, 0x5f);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x68, 0x16);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x69, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x6a, 0x10);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x6b, 0xec);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x6c, 0x07);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x6d, 0x10);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x6e, 0x20);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x6f, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x70, 0x06);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x71, 0x0f);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x72, 0x0f);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x73, 0x33);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x74, 0x0e);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x75, 0x1c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x76, 0x2a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x77, 0x38);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x78, 0x46);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x79, 0x54);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x7a, 0x62);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x7b, 0x69);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x7c, 0x70);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x7d, 0x77);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x7e, 0x79);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x7f, 0x7b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x80, 0x7d);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x81, 0x7e);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x82, 0x01);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x83, 0xc2);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x84, 0x22);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x85, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x86, 0x2a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x87, 0x40);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x88, 0x32);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x89, 0xbe);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x8a, 0x3a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x8b, 0xfc);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x8c, 0x3a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x8d, 0xfa);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x8e, 0x3a);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x8f, 0xf8);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x90, 0x3b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x91, 0x38);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x92, 0x3b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x93, 0x78);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x94, 0x3b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x95, 0x76);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x96, 0x4b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x97, 0xb6);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x98, 0x4b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x99, 0xb6);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x9a, 0x4b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x9b, 0xf4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x9c, 0x5b);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x9d, 0xf4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x9e, 0x7c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x9f, 0x34);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa2, 0x02);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa3, 0xa3);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa4, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa5, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa6, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa7, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa9, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xaa, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xa0, 0xa0);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xd4);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x40, 0x03);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xfd);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x80, 0x06);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x83, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xa0);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x06, 0x36);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xa1);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xb3, 0x7f);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x74, 0x70);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xa1);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xc3, 0xc3);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xc4, 0x9c);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xc5, 0x1e);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xc6, 0x23);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0x38);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x18, 0x13);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0x40);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xbd, 0x05);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xd0);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x86, 0x14);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xa1);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xca, 0x80);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0xa1);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xb3, 0x1f);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0x40);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x84, 0x22);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfa, 0x01);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xc2, 0x08);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x35, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x11);
	mipi_dsi_msleep(dsi_ctx, 100);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x29);
	mipi_dsi_msleep(dsi_ctx, 10);
}

static void oneplus_rm692e5_off(struct mipi_dsi_multi_context *dsi_ctx)
{
	dsi_ctx->dsi->mode_flags |= MIPI_DSI_MODE_LPM;

	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0xfe, 0x00);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x28);
	mipi_dsi_msleep(dsi_ctx, 10);
	mipi_dsi_dcs_write_seq_multi(dsi_ctx, 0x10);
	mipi_dsi_msleep(dsi_ctx, 100);
}

static int oneplus_rm692e5_prepare(struct drm_panel *panel)
{
	struct oneplus_rm692e5 *ctx = to_oneplus_rm692e5(panel);
	struct drm_dsc_picture_parameter_set pps;
	struct mipi_dsi_multi_context dsi_ctx = { .dsi = ctx->dsi };

	/* Transfer the probe-time power vote to the normal panel lifecycle (6.6 cont_splash). */
	if (ctx->boot_supplies_enabled)
		ctx->boot_supplies_enabled = false;
	else
		dsi_ctx.accum_err = regulator_bulk_enable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (dsi_ctx.accum_err)
		return dsi_ctx.accum_err;
	oneplus_rm692e5_notify(MSM_DRM_EARLY_EVENT_BLANK, MSM_DRM_BLANK_UNBLANK);

	/* Leave bootloader GPIO levels untouched until Android first modeset. */
	if (ctx->vout_gpio) {
		dsi_ctx.accum_err = gpiod_direction_output(ctx->vout_gpio, 1);
		if (dsi_ctx.accum_err)
			goto disable_regulators;
	}
	dsi_ctx.accum_err = gpiod_direction_output(ctx->reset_gpio, 0);
	if (dsi_ctx.accum_err)
		goto power_off_vout;

	oneplus_rm692e5_reset(ctx);
	oneplus_rm692e5_on(&dsi_ctx);
	if (ctx->connector && ctx->connector->state &&
	    ctx->connector->state->crtc) {
		const struct drm_display_mode *mode =
			&ctx->connector->state->crtc->state->adjusted_mode;
		unsigned int refresh = drm_mode_vrefresh(mode);

		mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xfe, 0x40);
		if (refresh == 60)
			mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbd, 0x00);
		else if (refresh == 90)
			mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbd, 0x06);
		else
			mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbd, 0x05);
		mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xfe, 0x00);
	}

	drm_dsc_pps_payload_pack(&pps, &ctx->dsc);
	mipi_dsi_picture_parameter_set_multi(&dsi_ctx, &pps);
	mipi_dsi_compression_mode_ext_multi(&dsi_ctx, true, MIPI_DSI_COMPRESSION_DSC, 0);
	mipi_dsi_msleep(&dsi_ctx, 28);

	if (dsi_ctx.accum_err)
		goto power_off;

	mutex_lock(&ctx->bl_lock);
	ctx->panel_enabled = true;
	if (g_oplus_dimlayer_hbm > 0 || g_oplus_fppress > 0) {
		ctx->hbm_on = true;
		oneplus_rm692e5_write_dbv(ctx->dsi, 0x0fff);
	} else if (ctx->last_dbv > 0) {
		ctx->hbm_on = false;
		oneplus_rm692e5_write_dbv(ctx->dsi, ctx->last_dbv);
	}
	mutex_unlock(&ctx->bl_lock);

	oneplus_rm692e5_notify(MSM_DRM_EVENT_BLANK, MSM_DRM_BLANK_UNBLANK);
	return 0;

power_off:
	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
power_off_vout:
	if (ctx->vout_gpio)
		gpiod_set_value_cansleep(ctx->vout_gpio, 0);
disable_regulators:
	regulator_bulk_disable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	return dsi_ctx.accum_err;
}

static int oneplus_rm692e5_disable(struct drm_panel *panel)
{
	struct oneplus_rm692e5 *ctx = to_oneplus_rm692e5(panel);
	struct mipi_dsi_multi_context dsi_ctx = { .dsi = ctx->dsi };
	bool was_hbm;

	cancel_delayed_work_sync(&ctx->dimlayer_work);
	mutex_lock(&ctx->bl_lock);
	ctx->panel_enabled = false;
	was_hbm = ctx->hbm_on;
	ctx->hbm_on = false;
	g_oplus_fppress = 0;
	mutex_unlock(&ctx->bl_lock);
	if (was_hbm)
		oneplus_rm692e5_notify_fp(false);

	oneplus_rm692e5_notify(MSM_DRM_EARLY_EVENT_BLANK, MSM_DRM_BLANK_POWERDOWN);
	oneplus_rm692e5_off(&dsi_ctx);
	oneplus_rm692e5_notify(MSM_DRM_EVENT_BLANK, MSM_DRM_BLANK_POWERDOWN);

	return dsi_ctx.accum_err;
}

static int oneplus_rm692e5_unprepare(struct drm_panel *panel)
{
	struct oneplus_rm692e5 *ctx = to_oneplus_rm692e5(panel);

	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	if (ctx->vout_gpio)
		gpiod_set_value_cansleep(ctx->vout_gpio, 0);
	regulator_bulk_disable(ARRAY_SIZE(ctx->supplies), ctx->supplies);

	return 0;
}

static const struct drm_display_mode oneplus_rm692e5_mode = {
	.clock = (1080 + 9 + 2 + 21) * (2412 + 52 + 14 + 22) * 120 / 1000,
	.hdisplay = 1080,
	.hsync_start = 1080 + 9,
	.hsync_end = 1080 + 9 + 2,
	.htotal = 1080 + 9 + 2 + 21,
	.vdisplay = 2412,
	.vsync_start = 2412 + 52,
	.vsync_end = 2412 + 52 + 14,
	.vtotal = 2412 + 52 + 14 + 22,
	.width_mm = 70,
	.height_mm = 155,
};

static int oneplus_rm692e5_get_modes(struct drm_panel *panel,
				     struct drm_connector *connector)
{
	struct drm_display_mode *mode;
	struct oneplus_rm692e5 *ctx = to_oneplus_rm692e5(panel);
	static const unsigned int refresh_rates[] = { 120, 90, 60 };
	unsigned int i;

	ctx->connector = connector;
	for (i = 0; i < ARRAY_SIZE(refresh_rates); i++) {
		mode = drm_mode_duplicate(connector->dev, &oneplus_rm692e5_mode);
		if (!mode)
			return -ENOMEM;
		mode->hsync_start = 1080 + (refresh_rates[i] == 90 ? 10 :
					 refresh_rates[i] == 60 ? 8 : 9);
		mode->hsync_end = mode->hsync_start + 2;
		mode->htotal = mode->hsync_end + 21;
		mode->clock = mode->htotal * mode->vtotal * refresh_rates[i] / 1000;
		drm_mode_set_name(mode);
		mode->type = DRM_MODE_TYPE_DRIVER;
		if (!i)
			mode->type |= DRM_MODE_TYPE_PREFERRED;
		connector->display_info.width_mm = mode->width_mm;
		connector->display_info.height_mm = mode->height_mm;
		drm_mode_probed_add(connector, mode);
	}
	return ARRAY_SIZE(refresh_rates);
}

static const struct drm_panel_funcs oneplus_rm692e5_panel_funcs = {
	.prepare = oneplus_rm692e5_prepare,
	.disable = oneplus_rm692e5_disable,
	.unprepare = oneplus_rm692e5_unprepare,
	.get_modes = oneplus_rm692e5_get_modes,
};

static struct backlight_device *g_primary_bl;
static struct backlight_device *g_mirror_bl;
static struct kobject *oplus_display_kobj;
extern void msm_drm_register_seamless_rr_cb(int (*cb)(unsigned int refresh));

static struct oneplus_rm692e5 *g_panel_ctx;

static int oneplus_rm692e5_set_refresh_rate(unsigned int refresh)
{
	struct oneplus_rm692e5 *ctx = g_panel_ctx;
	struct mipi_dsi_multi_context dsi_ctx;
	unsigned long mode_flags;

	if (!ctx || !ctx->dsi)
		return -ENODEV;

	mutex_lock(&ctx->bl_lock);
	if (!ctx->panel_enabled) {
		mutex_unlock(&ctx->bl_lock);
		return 0;
	}

	dsi_ctx.dsi = ctx->dsi;
	dsi_ctx.accum_err = 0;
	mode_flags = ctx->dsi->mode_flags;
	ctx->dsi->mode_flags |= MIPI_DSI_MODE_LPM;
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xfe, 0x40);
	if (refresh == 60)
		mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbd, 0x00);
	else if (refresh == 90)
		mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbd, 0x06);
	else
		mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbd, 0x05);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xfe, 0x00);
	ctx->dsi->mode_flags = mode_flags;
	mutex_unlock(&ctx->bl_lock);

	return dsi_ctx.accum_err;
}

static u16 oneplus_rm692e5_brightness_to_dbv(u16 brightness)
{
	return min_t(u16, brightness, 4095);
}

static int oneplus_rm692e5_write_dbv(struct mipi_dsi_device *dsi, u16 dbv)
{
	unsigned long mode_flags = dsi->mode_flags;
	const u8 page[] = { 0xfe, 0x00 };
	int ret;

	dsi->mode_flags |= MIPI_DSI_MODE_LPM;
	ret = mipi_dsi_dcs_write_buffer(dsi, page, sizeof(page));
	if (ret >= 0)
		ret = mipi_dsi_dcs_set_display_brightness_large(dsi, dbv);
	dsi->mode_flags = mode_flags;
	if (ret < 0)
		return ret;
	return 0;
}

static int oneplus_rm692e5_set_hbm(struct oneplus_rm692e5 *ctx, bool enable)
{
	struct mipi_dsi_device *dsi;
	unsigned long mode_flags;
	const u8 page[] = { 0xfe, 0x00 };
	u16 dbv;
	int ret = 0;

	if (!ctx || !ctx->dsi)
		return -ENODEV;
	dsi = ctx->dsi;

	mutex_lock(&ctx->bl_lock);
	mode_flags = dsi->mode_flags;
	dsi->mode_flags |= MIPI_DSI_MODE_LPM;
	if (enable) {
		/* RM692E5 stock HBM ON: FE 00, wait 9ms, 51 0F FF */
		ret = mipi_dsi_dcs_write_buffer(dsi, page, sizeof(page));
		if (ret >= 0) {
			msleep(9);
			ret = mipi_dsi_dcs_set_display_brightness_large(dsi, 0x0fff);
		}
	} else {
		dbv = ctx->last_dbv;
		if (!dbv && ctx->panel.backlight)
			dbv = oneplus_rm692e5_brightness_to_dbv(
				backlight_get_brightness(ctx->panel.backlight));
		/* Restore normal backlight page first. */
		ret = mipi_dsi_dcs_write_buffer(dsi, page, sizeof(page));
		if (ret >= 0)
			ret = mipi_dsi_dcs_set_display_brightness_large(dsi, dbv);
	}
	dsi->mode_flags = mode_flags;
	if (ret >= 0)
		ctx->hbm_on = enable;
	mutex_unlock(&ctx->bl_lock);

	if (ret >= 0) {
		if (enable) {
			/* Allow HBM to latch before telling userspace UI is ready. */
			msleep(20);
			oneplus_rm692e5_notify_fp(true);
		} else {
			oneplus_rm692e5_notify_fp(false);
		}
	}
	return ret < 0 ? ret : 0;
}

static int oneplus_rm692e5_bl_update_status(struct backlight_device *bl)
{
	struct mipi_dsi_device *dsi = bl_get_data(bl);
	struct oneplus_rm692e5 *ctx = mipi_dsi_get_drvdata(dsi);
	u16 brightness = backlight_get_brightness(bl);
	u16 dbv;
	int ret = 0;

	if (bl == g_primary_bl && g_mirror_bl)
		g_mirror_bl->props.brightness = brightness;
	else if (bl == g_mirror_bl && g_primary_bl)
		g_primary_bl->props.brightness = brightness;

	dbv = oneplus_rm692e5_brightness_to_dbv(brightness);

	if (ctx) {
		mutex_lock(&ctx->bl_lock);
		ctx->last_dbv = dbv;
		/* Stock filters backlight writes while HBM is active. */
		if (!ctx->hbm_on)
			ret = oneplus_rm692e5_write_dbv(dsi, dbv);
		mutex_unlock(&ctx->bl_lock);
	} else {
		ret = oneplus_rm692e5_write_dbv(dsi, dbv);
	}

	return ret;
}

static int oneplus_rm692e5_bl_get_brightness(struct backlight_device *bl)
{
	struct mipi_dsi_device *dsi = bl_get_data(bl);
	u16 brightness;
	unsigned long mode_flags = dsi->mode_flags;
	int ret;

	dsi->mode_flags &= ~MIPI_DSI_MODE_LPM;
	ret = mipi_dsi_dcs_get_display_brightness_large(dsi, &brightness);
	dsi->mode_flags = mode_flags;
	if (ret < 0)
		return ret;

	return brightness;
}

static const struct backlight_ops oneplus_rm692e5_bl_ops = {
	.update_status = oneplus_rm692e5_bl_update_status,
	.get_brightness = oneplus_rm692e5_bl_get_brightness,
};

static struct backlight_device *
oneplus_rm692e5_create_backlight(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	const struct backlight_properties props = {
		.type = BACKLIGHT_RAW,
		.scale = BACKLIGHT_SCALE_LINEAR,
		.brightness = 1638,
		.max_brightness = 4095,
	};

	g_primary_bl = devm_backlight_device_register(dev, dev_name(dev), dev, dsi,
						      &oneplus_rm692e5_bl_ops, &props);
	if (!IS_ERR(g_primary_bl))
		g_mirror_bl = devm_backlight_device_register(dev, "panel0-backlight", dev, dsi,
							     &oneplus_rm692e5_bl_ops, &props);
	return g_primary_bl;
}

/* OPLUS display sysfs compatibility consumed by ColorOS fingerprint HAL. */
static ssize_t oplus_display_hbm_show(struct kobject *kobj,
				      struct kobj_attribute *attr, char *buf)
{
	if (!g_panel_ctx)
		return -ENODEV;
	return sysfs_emit(buf, "%d\n", g_panel_ctx->hbm_on ? 1 : 0);
}

static ssize_t oplus_display_hbm_store(struct kobject *kobj,
				       struct kobj_attribute *attr,
				       const char *buf, size_t count)
{
	unsigned int val;
	int ret;

	if (!g_panel_ctx)
		return -ENODEV;
	if (kstrtouint(buf, 0, &val))
		return -EINVAL;
	ret = oneplus_rm692e5_set_hbm(g_panel_ctx, val != 0);
	return ret < 0 ? ret : count;
}

static ssize_t oplus_display_panel_serial_number_show(struct kobject *kobj,
						       struct kobj_attribute *attr,
						       char *buf)
{
	return sysfs_emit(buf, "BOE1024\n");
}

static ssize_t oplus_display_dimlayer_hbm_show(struct kobject *kobj,
					       struct kobj_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%d\n", g_oplus_dimlayer_hbm);
}

static ssize_t oplus_display_dimlayer_hbm_store(struct kobject *kobj,
						struct kobj_attribute *attr,
						const char *buf, size_t count)
{
	int val = 0;

	if (!g_panel_ctx)
		return -ENODEV;
	if (kstrtoint(buf, 0, &val) == 0) {
		g_oplus_dimlayer_hbm = val;
		if (val > 0) {
			if (g_panel_ctx->panel_enabled)
				mod_delayed_work(system_wq, &g_panel_ctx->dimlayer_work,
						 msecs_to_jiffies(45));
		} else {
			cancel_delayed_work_sync(&g_panel_ctx->dimlayer_work);
			if (g_oplus_fppress <= 0)
				oneplus_rm692e5_set_hbm(g_panel_ctx, false);
		}
	}
	return count;
}

static ssize_t oplus_display_fppress_show(struct kobject *kobj,
					  struct kobj_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%d\n", g_oplus_fppress);
}

static ssize_t oplus_display_fppress_store(struct kobject *kobj,
					   struct kobj_attribute *attr,
					   const char *buf, size_t count)
{
	int val = 0;

	if (!g_panel_ctx)
		return -ENODEV;
	if (kstrtoint(buf, 0, &val) == 0) {
		g_oplus_fppress = val;
		if (val > 0) {
			cancel_delayed_work_sync(&g_panel_ctx->dimlayer_work);
			oneplus_rm692e5_set_hbm(g_panel_ctx, true);
			msleep(20);
			oneplus_rm692e5_notify_fp(true);
		} else {
			oneplus_rm692e5_notify_fp(false);
			if (g_oplus_dimlayer_hbm <= 0)
				oneplus_rm692e5_set_hbm(g_panel_ctx, false);
		}
	}
	return count;
}

static ssize_t oplus_display_nit_show(struct kobject *kobj,
				      struct kobj_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%u\n", g_oplus_nit_brightness);
}

static ssize_t oplus_display_nit_store(struct kobject *kobj,
				       struct kobj_attribute *attr,
				       const char *buf, size_t count)
{
	u32 val = 0;

	if (kstrtou32(buf, 0, &val) == 0)
		g_oplus_nit_brightness = val;
	return count;
}

static ssize_t oplus_display_max_bl_show(struct kobject *kobj,
					 struct kobj_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "4095\n");
}

static struct kobj_attribute oplus_display_hbm_attr =
	__ATTR(hbm, 0664, oplus_display_hbm_show, oplus_display_hbm_store);
static struct kobj_attribute oplus_display_dimlayer_hbm_attr =
	__ATTR(dimlayer_hbm, 0664, oplus_display_dimlayer_hbm_show, oplus_display_dimlayer_hbm_store);
static struct kobj_attribute oplus_display_fppress_attr =
	__ATTR(notify_fppress, 0664, oplus_display_fppress_show, oplus_display_fppress_store);
static struct kobj_attribute oplus_display_nit_attr =
	__ATTR(nit_brightness, 0664, oplus_display_nit_show, oplus_display_nit_store);
static struct kobj_attribute oplus_display_max_bl_attr =
	__ATTR(max_brightness, 0444, oplus_display_max_bl_show, NULL);
static struct kobj_attribute oplus_display_panel_serial_number_attr =
	__ATTR(panel_serial_number, 0444,
	       oplus_display_panel_serial_number_show, NULL);

static struct attribute *oplus_display_attrs[] = {
	&oplus_display_hbm_attr.attr,
	&oplus_display_dimlayer_hbm_attr.attr,
	&oplus_display_fppress_attr.attr,
	&oplus_display_nit_attr.attr,
	&oplus_display_max_bl_attr.attr,
	&oplus_display_panel_serial_number_attr.attr,
	NULL,
};

static const struct attribute_group oplus_display_attr_group = {
	.attrs = oplus_display_attrs,
};

static void oneplus_rm692e5_create_oplus_sysfs(struct oneplus_rm692e5 *ctx)
{
	int ret;

	oplus_display_kobj = kobject_create_and_add("oplus_display", kernel_kobj);
	if (!oplus_display_kobj) {
		pr_warn("panel-oneplus-rm692e5: failed to create oplus_display kobject\n");
		return;
	}
	ret = sysfs_create_group(oplus_display_kobj, &oplus_display_attr_group);
	if (ret) {
		pr_warn("panel-oneplus-rm692e5: failed to create oplus_display attrs: %d\n", ret);
		kobject_put(oplus_display_kobj);
		oplus_display_kobj = NULL;
		return;
	}
	g_panel_ctx = ctx;
}

static void oneplus_rm692e5_remove_oplus_sysfs(void)
{
	g_panel_ctx = NULL;
	if (oplus_display_kobj) {
		sysfs_remove_group(oplus_display_kobj, &oplus_display_attr_group);
		kobject_put(oplus_display_kobj);
		oplus_display_kobj = NULL;
	}
}

static void oneplus_rm692e5_release_boot_supplies(void *data)
{
	struct oneplus_rm692e5 *ctx = data;

	if (ctx->boot_supplies_enabled)
		regulator_bulk_disable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
}

static int oneplus_rm692e5_probe(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	struct oneplus_rm692e5 *ctx;
	int ret;

	ctx = devm_drm_panel_alloc(dev, struct oneplus_rm692e5, panel,
				   &oneplus_rm692e5_panel_funcs,
				   DRM_MODE_CONNECTOR_DSI);
	if (IS_ERR(ctx))
		return PTR_ERR(ctx);

	ctx->supplies[0].supply = "vddio";
	ctx->supplies[1].supply = "vci";
	ret = devm_regulator_bulk_get(dev, ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret < 0)
		return dev_err_probe(dev, ret, "Failed to get regulators\n");

	/* Keep ABL's panel powered while Android has no scanout buffer yet. */
	ret = regulator_bulk_enable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret < 0)
		return dev_err_probe(dev, ret, "Failed to retain panel power\n");
	ctx->boot_supplies_enabled = true;
	ret = devm_add_action_or_reset(dev, oneplus_rm692e5_release_boot_supplies, ctx);
	if (ret < 0)
		return ret;

	ctx->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_ASIS);
	if (IS_ERR(ctx->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->reset_gpio),
				     "Failed to get reset-gpios\n");

	ctx->vout_gpio = devm_gpiod_get_optional(dev, "vout", GPIOD_ASIS);
	if (IS_ERR(ctx->vout_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->vout_gpio),
				     "Failed to get vout-gpios\n");

	ctx->dsi = dsi;
	mutex_init(&ctx->bl_lock);
	INIT_DELAYED_WORK(&ctx->dimlayer_work, oneplus_rm692e5_dimlayer_work_fn);
	ctx->panel_enabled = true;
	mipi_dsi_set_drvdata(dsi, ctx);

	dsi->lanes = 4;
	dsi->format = MIPI_DSI_FMT_RGB888;
	dsi->mode_flags = MIPI_DSI_MODE_NO_EOT_PACKET |
			  MIPI_DSI_CLOCK_NON_CONTINUOUS;

	ctx->panel.prepare_prev_first = true;

	ctx->panel.backlight = oneplus_rm692e5_create_backlight(dsi);
	if (IS_ERR(ctx->panel.backlight))
		return dev_err_probe(dev, PTR_ERR(ctx->panel.backlight),
				     "Failed to create backlight\n");

	/* DSC: qcom,mdss-dsc-version = 0x12, 2 encoders, slice 540x12, 10bpc/10bpp */
	ctx->dsc.dsc_version_major = 1;
	ctx->dsc.dsc_version_minor = 2;
	ctx->dsc.slice_height = 12;
	ctx->dsc.slice_width = 540;
	ctx->dsc.slice_count = 1080 / ctx->dsc.slice_width;
	ctx->dsc.bits_per_component = 10;
	ctx->dsc.bits_per_pixel = 10 << 4;
	ctx->dsc.block_pred_enable = true;
	dsi->dsc = &ctx->dsc;

	drm_panel_add(&ctx->panel);

	ret = mipi_dsi_attach(dsi);
	if (ret < 0) {
		dev_err(dev, "Failed to attach to DSI host: %d\n", ret);
		drm_panel_remove(&ctx->panel);
		return ret;
	}

	oneplus_rm692e5_create_oplus_sysfs(ctx);
	msm_drm_register_seamless_rr_cb(oneplus_rm692e5_set_refresh_rate);
	return 0;
}

static void oneplus_rm692e5_remove(struct mipi_dsi_device *dsi)
{
	struct oneplus_rm692e5 *ctx = mipi_dsi_get_drvdata(dsi);

	msm_drm_register_seamless_rr_cb(NULL);
	int ret;

	ret = mipi_dsi_detach(dsi);
	if (ret < 0)
		dev_err(&dsi->dev, "Failed to detach from DSI host: %d\n", ret);

	cancel_delayed_work_sync(&ctx->dimlayer_work);
	drm_panel_remove(&ctx->panel);
	oneplus_rm692e5_remove_oplus_sysfs();
}

static const struct of_device_id oneplus_rm692e5_of_match[] = {
	{ .compatible = "oneplus,rm692e5-boe-1080x2412" },
	{ }
};
MODULE_DEVICE_TABLE(of, oneplus_rm692e5_of_match);

static struct mipi_dsi_driver oneplus_rm692e5_driver = {
	.probe = oneplus_rm692e5_probe,
	.remove = oneplus_rm692e5_remove,
	.driver = {
		.name = "panel-oneplus-rm692e5",
		.of_match_table = oneplus_rm692e5_of_match,
	},
};
module_mipi_dsi_driver(oneplus_rm692e5_driver);

MODULE_DESCRIPTION("DRM driver for the OnePlus PLK110 BOE RM692E5 panel");
MODULE_LICENSE("GPL");
