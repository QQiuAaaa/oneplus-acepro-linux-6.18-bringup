# OnePlus Ace Pro (PGP110 / SM8475) Linux 6.18 + ColorOS 17 全模块 Bringup 记录

本文档汇总基于 Linux 6.18.39 + ColorOS 17 (`PYB110_17.0.2.301`) 全套硬件模块的根因定位与最终修复方案。

---

## 1. Wi-Fi (WCN6855 / `ath11k`)

- **方案**：
  - 编译并加载 `modules/wifi-ctrl-6.18/` (`cape_wifi_ctrl.ko`) 负责 WCN6855 电源与控制时序，配合 `qrtr-mhi.ko` 与主线 `ath11k_pci.ko`。
  - 在 `vendor_dlkm` 的 `/lib/firmware/ath11k/WCN6855/hw2.1/` 打包完整固件，并通过 `debugfs` 为 `/lib/firmware/**` 打上 `u:object_r:vendor_firmware_file:s0` SELinux 标签，解决冷启动固件加载失败问题。

---

## 2. 蓝牙控制面与蓝牙耳机音频 (QCA HPNV21 + SW A2DP)

- **控制面**：
  - 使用 `hci_uart.ko` + `btqca.ko`，将 `hpbtfw21.tlv`、`hpnv21.bin` 打包进 `vendor_dlkm` `/lib/firmware/qca/` 并赋予 `vendor_firmware_file` SELinux 标签。
- **蓝牙耳机音频 (SW A2DP)**：
  - **根因**：ColorOS 17 优先读取 `/my_product/etc/audio_policy_configuration.xml`，其中将 `BT A2DP Out / Headphones / Speaker` 绑定在了 QTI `primary` 模块（PAL A2DP offload），导致蓝牙耳机连接后无声。
  - **修复**：使用 `scripts/gen_swa2dp_audio_policy.py` 将上述 A2DP 输出设备迁移至 `<module name="bluetooth" halVersion="2.0">`（`audio.bluetooth.default.so`），通过 `ksu-hooks/98-bt-swa2dp.sh` 开机 bind-mount，并设置 `persist.bluetooth.a2dp_offload.disabled=true`、`persist.bluetooth.leaudio_offload.disabled=true`。

---

## 3. NFC (`oplus_nfc.ko`)

- **方案**：
  - 将原厂 NFC 驱动适配到 Linux 6.18 内核接口（`modules/nfc-6.18/oplus_nfc_618.c`），在 `vendor_boot_a` DTB 中补齐 NFC 节点与引脚配置（见 `kernel-patches/cape_final_live.dts`），并在 `modules.load` 中早期加载。

---

## 4. 屏下指纹 (录入 & 解锁)

- **方案**：
  - 移植 `modules/fingerprint-6.18/` (`oplus_fp_common.ko`、`uff_fp_driver.ko`)，补齐 6.18 兼容头文件（`compat/fp_618_compat.h`、`compat/touchpanel_event_notify.h`）。
  - 在显示面板驱动 `panel-oneplus-rm692e5.c` 中打通指纹高亮 (HBM) 与 `uiready` 通知链路，配合 `modules/devinfo-lcd-6.18/` (`/proc/devinfo/lcd`) 与 S3910 触摸屏事件通知，指纹录入与锁屏解锁均正常工作。

---

## 5. 传感器 (33 个传感器在线 / SLPI)

- **方案**：
  - 移植 `modules/sensors-6.18/` (`oplus_bsp_sensor_feedback.ko`、`oplus_sensor.ko`、`ssc_interact.ko`)。
  - 使用高通外置 `modules/fastrpc-6.18/` (`frpc-adsprpc.ko`) 替代主线 `fastrpc.ko`，为 ADSP / SLPI / CDSP 提供完整 `/dev/adsprpc-smd` 通道，33 个传感器全部正常上线。

---

## 6. 视频硬解 / 硬编与相机录像 (`msm_video.ko`，13 个 Codec)

- **方案**：
  - 移植高通外置视频驱动 `modules/video-driver-6.18/` (`msm_video.ko`)，编译时务必传入 `CONFIG_ARCH_WAIPIO=y`（启用 `msm_vidc_waipio` 与 `iris2`），并在 `vendor_dlkm` 的 `modules.load` 中移除主线 `venus-core.ko` / `venus-dec.ko` / `venus-enc.ko` 避免冲突。
  - **录像重启根因与修复**：
    - 在关闭 `panic_on_oops` 下捕获到 `dma_heap_buffer_alloc+0x48` 空指针解引用：`msm_vidc_get_buffer_region()` 即使在非安全编码会话中也将 `MSM_VIDC_BUF_ARP` 路由到了 `MSM_VIDC_SECURE_NONPIXEL`（查找不存在的 `qcom,secure-non-pixel` 堆），且 `msm_vidc_memory_alloc()` 未对 `dma_heap_find()` 返回值判空。
    - 修复：`msm_vidc_driver.c` 将非安全会话的 `MSM_VIDC_BUF_ARP` 改为 `MSM_VIDC_NON_SECURE`；`msm_vidc_memory.c` 增加 `IS_ERR_OR_NULL(heap)` 防护；`msm_vidc_dt.c` 对上下文 bank 设置 `dma_set_mask_and_coherent(dev, DMA_BIT_MASK(31))`。相机录像与系统录屏实机均已正常。

---

## 7. FastRPC (`frpc-adsprpc.ko`)

- **关键修复**：
  - 针对主线 `qcom,fastrpc` DTB 补齐 `gcinfo[0].rhvm = {22, 37}`，解决 ADSP 加载 TFA9874 算法库 (`libtfadsp_rx.so` / `libtfadsp_tx.so`) 时触发 XPU Reset 的问题。
  - 关闭 `UBSAN_SANITIZE`，修复 unlocked dmabuf 与完整 CPU cache sync。

---

## 8. 扬声器外放 (AudioReach + 双 TFA9874)

定位并修复了 5 个叠加问题后，扬声器外放及冷启动自动加载完全恢复正常（完整源码见 `modules/audio-kernel-6.18/`）：

1. **`card_state` 权限不足** (`msm_common.c`)：`libagm.so` 以 `O_RDWR` 打开 `card_state`，将权限调整为 `0666`。
2. **主线 `arm-smmu` 忽略 `qcom,iommu-dma-addr-pool`** (`msm_audio_ion.c`)：显式设置 `dma_set_mask_and_coherent(dev, 0x1fffffffULL)`。
3. **`frpc-adsprpc.ko` 缺少 `gcinfo[0].rhvm`** (`adsprpc.c`)：补齐 `{22, 37}` 防止 XPU 复位。
4. **Linux 6.18 `sound/soc/soc-utils.c` `dummy_dma_open()` 缺陷** (`msm_common.c`)：在 `msm_common_snd_startup()` 中通过 `msm_common_dummy_hw` 补全 runtime hwparams。
5. **主线 `pinctrl-sm8450.c` 与下游 `pinctrl-cape.c` 引脚功能名互换** (`cape_final_live.dts`)：修正 `tert_mi2s_ws_active` (`gpio122 -> mi2s2_data0`) 与 `tert_mi2s_sd0_active` (`gpio123 -> mi2s2_ws`)，使 `tert_mi2s_pinctrl` 正常切换至 `aud_active`。

---

## 9. 相机 (原生相机 + 第三方/工程相机)

- **内核时钟修复** (`kernel-patches/0001-android17-6.18-cape-bringup.patch`)：在 `drivers/clk/qcom/camcc-sm8450.c` 中为 `bps_gdsc`、`ipe_0_gdsc`、`sbi_gdsc` 指定 `.parent = &titan_top_gdsc.pd` 并移除 `HW_CTRL`。
- **相机驱动** (`modules/camera-kernel-6.18/`)：移植 `camera.ko`，移除主线 `qcom-camss.ko`，实现原生相机 0.6x / 1x / 前置 / 微距预览拍照全正常。
- **第三方 / 工程相机全局 SWFD**：
  - 根因：6.18 下不存在 `/dev/synx_device`，非白名单应用会进入 `FDHwNode::PostPipelineCreate()` 触发 `SIGABRT`。
  - 修复：`scripts/patch_camx_global_swfd.py` 对 `/vendor/lib64/hw/camera.qcom.so` 偏移 `0x14cead8` 做单指令 ARM64 修补（`0xb9411388` → `0x1400000b` 即 `b 0x14ceb04`），无条件置位 `m_bNeedSWFD = 1`，由 `ksu-hooks/98-camera-swfd.sh` 开机自动挂载。

---

## 10. 闪光灯与手电筒 (PM8350C)

- **DTB** (`cape_final_live.dts`)：`led-controller@ee00/led-0` 启用 4 路电流通道 `led-sources = <0x01 0x02 0x03 0x04>`。
- **驱动** (`modules/leds-flash-6.18/` + `modules/camera-kernel-6.18/`)：使用干净的主线 `leds-qcom-flash.ko`；`cam_flash_core.c` 中 `QUERYCURR` 返回 `1500mA` 并在 `cam_flash_low()` 实现快捷开关 4 档电流缩放（40/60/80/110 mA）；`cam_flash_dev.c` 补齐 `CAM_FLUSH_REQ` 处理。

---

## 11. 屏幕亮度调节与触摸屏 (RM692E5 + S3910)

- **屏幕亮度** (`panel-oneplus-rm692e5.c`)：
  - 同时注册 `ae94000.dsi.0`（供 HWC / SELinux `genfscon`）与镜像节点 `panel0-backlight`（供 ColorOS `DisplayPanelInterface_Ext` / `sensors-hal`），并由 `ksu-hooks/98-panel-backlight.sh` 设置权限与标签。
  - 针对 ColorOS 下发的 13-bit 亮度值分段拐点（`0..2048 -> 0..3515`，`2048..8191 -> 3515..4045`）做逆映射线性化，输出平滑的 `1..4095` 12-bit DBV 曲线。
- **触摸屏** (`modules/touchpanel-6.18/`)：移植 Synaptics S3910 触摸驱动（4 个 `oplus_bsp_tp_*` 模块）。

---

## 12. 线性马达 (`modules/haptics-6.18/`)

- 移植 `qpnp-pbs.ko` + `qcom-hv-haptics.ko`，配合 DTB 中 `qcom,hv-haptics@f000` 与 `cl_brake@7c` 节点实现正常振感。

---

## 13. 基带未知修复与 5G NR_SA / VoLTE / VoNR 通话与数据

- **基带未知 (`qcom_rmtfs_uio.ko` + `remoteproc3`)**：
  - **根因**：主线 `qcom_q6v5_pas` 将 `sm8450_mpss_resource.auto_boot` 设为 `false`，且原厂 `/vendor/bin/rmt_storage` 硬编码查找 `name="rmtfs"`、`version="1.0"` 且支持 `writecombine` `mmap` 的 `/dev/uio0`。
  - **修复**：编写外置模块 `modules/rmtfs-uio-6.18/qcom_rmtfs_uio.c`（绑定 `qcom,rmtfs-mem`，调用 `qcom_scm_assign_mem(HLOS + MSS_MSA)`，注册 `/dev/uio0` `version="1.0"` 及 `pgprot_writecombine` `.mmap`），并通过 `ksu-hooks/99-modem-boot.sh` 在 `/vendor/firmware_mnt/image/modem.mdt` 与 `rmt_storage` 就绪后启动 `remoteproc3`（`modem.mdt`）。冷启动基带恢复为 `Q_V1_P14,Q_V1_P14`。
- **5G NR_SA 数据 & 中国电信 VoLTE/VoNR 通话 (`dataipa-6.18` + `datarmnet-6.18`)**：
  - 移植高通 IPA/GSI/RMNET 6 个内核模块（`ipa_fmwk.ko`、`gsim.ko`、`ipam.ko`、`ipanetm.ko`、`rmnet_ctl.ko`、`rmnet_core.ko`），完整源码位于 `modules/dataipa-6.18/` 与 `modules/datarmnet-6.18/`。
  - **关键修复**：
    1. `cape_final_live.dts`：`qcom,ipa@3e00000` 补齐 64-bit `reg` 与 2-cell `interconnects`，解除 `waiting_for_supplier=1`。
    2. `ipam.ko`：`gsi-irq`/`ipa-irq` 改用 `platform_get_irq_byname()`；`generic_ndev` 改用 `alloc_netdev_dummy(0)`；无条件注册 `ipa3_register_to_fmwk()`；IPA SMMU CB 设置 `DMA_BIT_MASK(30)`（消除 `SID=0x5c0` SMMU 故障）；`rmnet_ipa.c` 增加 `.ndo_siocdevprivate` 兼容 Linux 6.18 的 `0x89fd` ioctl。
    3. `datarmnet-6.18`：以 `-DCONFIG_IPA3=1` 编译，解决 `rmnet_ctl_init: -1`。
    4. **Linux 6.18 SELinux `netlink_route_socket nlmsg` xperm**：原厂 vendor sepolicy 缺少 6.18 新增的 `nlmsg` 扩展权限，导致 `vendor_netmgrd` 与 `ipacm` (`hal_tetheroffload_default`) 创建 `rmnet_data*` 时被拦截；在 `ksu-hooks/99-modem-boot.sh` 中加载 6 个模块后通过 `ksud sepolicy patch` 放行并重启 `vendor.ipacm` / `vendor.netmgrd` / `vendor.imsdaemon`。
  - 实机冷启动自动拉起 `rmnet_data0~7`、`r_rmnet_data0~3`，5G NR_SA IPv4/IPv6 数据及中国电信 VoNR/VoLTE 拨打与接听均正常。

---

## 14. 合并上游 `fix/fingerprint-20261223` (`4c5808075`) 与指纹回归修复

- 在合并上游 `fix/fingerprint-20261223` 后，`panel-oneplus-rm692e5.c` 移除了部分 ColorOS 17 指纹所需节点并将事件载荷从 `int` 改为 `bool`。
- 通过 `kernel-patches/0002-panel-rm692e5-fp-fix-on-4c5808075.patch` 恢复 `dimlayer_hbm`、`notify_fppress`（含 `msleep(20)`）、`nit_brightness`、`max_brightness` 与 4 字节 `int` 事件载荷，同时保留上游的 `panel_serial_number`、`bl_lock` 与 13-bit→12-bit 平滑背光曲线。

---

## 15. 已知遗留问题

- **人脸解锁录入无响应**：`vendor.oplus.hardware.biometrics.face@1.0-service` 在系统启动阶段卡死在 `BiometricScheduler` 的 `FaceInternalCleanupClient(userId=999)`，尚未进入相机打开阶段，属于生物识别服务侧独立问题。
