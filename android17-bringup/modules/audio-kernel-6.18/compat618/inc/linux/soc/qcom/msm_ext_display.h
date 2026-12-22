#ifndef _COMPAT_MSM_EXT_DISPLAY_H
#define _COMPAT_MSM_EXT_DISPLAY_H
#include <linux/platform_device.h>
enum msm_ext_disp_type { EXT_DISPLAY_TYPE_HDMI, EXT_DISPLAY_TYPE_DP, EXT_DISPLAY_TYPE_MAX };
enum msm_ext_disp_cable_state { EXT_DISPLAY_CABLE_DISCONNECT, EXT_DISPLAY_CABLE_CONNECT, EXT_DISPLAY_CABLE_STATE_MAX };
struct msm_ext_disp_audio_setup_params { u32 sample_rate_hz; u32 num_of_channels; u32 channel_allocation; u32 level_shift; bool down_mix; bool sample_present; };
struct msm_ext_disp_audio_edid_blk { u8 *audio_data_blk; unsigned int audio_data_blk_size; u8 *spk_alloc_data_blk; unsigned int spk_alloc_data_blk_size; };
struct msm_ext_disp_audio_codec_ops {
    int (*audio_info_setup)(struct platform_device *pdev, struct msm_ext_disp_audio_setup_params *params);
    int (*get_audio_edid_blk)(struct platform_device *pdev, struct msm_ext_disp_audio_edid_blk *blk);
    int (*cable_status)(struct platform_device *pdev, u32 vote);
    int (*get_intf_id)(struct platform_device *pdev);
    int (*teardown_done)(struct platform_device *pdev);
    int (*acknowledge)(struct platform_device *pdev, u32 ack);
    int (*ready)(struct platform_device *pdev);
};
struct msm_ext_disp_init_data { enum msm_ext_disp_type type; struct platform_device *pdev; void *intf_data; struct msm_ext_disp_audio_codec_ops codec_ops; };
static inline int msm_hdmi_register_audio_codec(struct platform_device *pdev, struct msm_ext_disp_audio_codec_ops *ops) { return -ENODEV; }
#endif
