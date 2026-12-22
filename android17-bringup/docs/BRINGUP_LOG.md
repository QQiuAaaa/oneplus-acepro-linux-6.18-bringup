# OnePlus Ace Pro (PGP110 / SM8475) Linux 6.18 Bringup 调试与修复记录

本文档记录基于 Linux 6.18.39 + ColorOS 17 (Android 17) 适配过程中各关键硬件模块的根因定位与最终修复方案。

---

## 1. 扬声器外放 (AudioReach + 双 TFA9874)

定位并修复了 5 个叠加问题后，扬声器外放及冷启动自动加载完全恢复正常：

1. **`card_state` 权限不足** (`patches/audio/msm_common.c`)
   - `libagm.so` 以 `O_RDWR` 打开 `/proc/asound/card0/state`（`card_state`），默认只读权限导致 AGM 认为声卡未就绪。
   - 修复：将 `card_state` 节点权限调整为 `0666`。

2. **主线 `arm-smmu` 忽略 `qcom,iommu-dma-addr-pool`** (`patches/audio/msm_audio_ion.c`)
   - 音频 DMA 缓冲区被分配到超过 ADSP 可寻址范围的高地址，导致共享内存映射失败。
   - 修复：在 `msm_audio_ion.c` 中显式设置 `dma_set_mask_and_coherent(dev, 0x1fffffffULL)`。

3. **`frpc-adsprpc.ko` 缺少 `gcinfo[0].rhvm` 配置导致 XPU 复位** (`patches/fastrpc/adsprpc.c`)
   - 在主线 `qcom,fastrpc` DTB 下，`frpc-adsprpc.ko` 跳过了 `gcinfo[0].rhvm` (`{22, 37}`) 初始化，ADSP 加载 `libtfadsp_rx.so` / `libtfadsp_tx.so` 时触发 XPU Reset。
   - 修复：补齐 `gcinfo[0].rhvm = {22, 37}`，同步关闭 `UBSAN_SANITIZE`，修复 unlocked dmabuf 与 CPU cache sync。

4. **Linux 6.18 `sound/soc/soc-utils.c` `dummy_dma_open()` 缺陷** (`patches/audio/msm_common.c`)
   - 上游 6.18 的 `dummy_dma_open()` 存在 `if (component->driver == &dummy_platform) return 0;`，跳过了 `snd_soc_set_runtime_hwparams()`，导致 PCM `hw_params` 失败。
   - 修复：在 `msm_common_snd_startup()` 中通过 `msm_common_dummy_hw` 补全 runtime hwparams。

5. **主线 `pinctrl-sm8450.c` 与下游 `pinctrl-cape.c` 引脚功能名互换** (`patches/dtb/cape_618_dtb_notes.dts`)
   - 主线 `pinctrl-sm8450.c` 中 `gpio122` 对应 `mi2s2_data0`、`gpio123` 对应 `mi2s2_ws`，与下游 DTB 相反，导致 `tert_mi2s_pinctrl` 无法切换到 `aud_active`。
   - 修复：在 `vendor_boot_a` DTB 中修正 `tert_mi2s_ws_active` (`gpio122 -> mi2s2_data0`) 与 `tert_mi2s_sd0_active` (`gpio123 -> mi2s2_ws`)。

---

## 2. 蓝牙耳机音频 (SW A2DP)

- **根因**：ColorOS 17 优先读取 `/my_product/etc/audio_policy_configuration.xml`，其中将 `BT A2DP Out / Headphones / Speaker` 绑定在了 QTI `primary` 模块（PAL A2DP offload），导致蓝牙音频走硬件卸载通道无声。
- **修复**：
  - 使用 `scripts/gen_swa2dp_audio_policy.py` 将上述 A2DP 设备迁移至 `<module name="bluetooth" halVersion="2.0">`（`audio.bluetooth.default.so`），通过 `ksu-hooks/98-bt-swa2dp.sh` 开机 bind-mount。
  - 设置持久化属性 `persist.bluetooth.a2dp_offload.disabled=true`、`persist.bluetooth.leaudio_offload.disabled=true`，使 AudioFlinger 启用 SW A2DP (`IOProfile name: a2dp output`)。

---

## 3. 闪光灯与手电筒 (PM8350C)

- **根因**：
  1. Ace Pro 后置闪光灯需要 PM8350C 全部 4 路电流通道，DTB 缺少 `led-sources = <1 2 3 4>`。
  2. ColorOS 快捷开关手电筒发送 `CAMERA_SENSOR_FLASH_CMD_TYPE_WIDGET` 4 档控制命令（40/60/80/110 mA），同时需要 `CAM_FLUSH_REQ` 正常返回。
- **修复**：
  - DTB (`vendor_boot_a`)：`led-controller@ee00/led-0` 设置 `led-sources = <0x01 0x02 0x03 0x04>`。
  - `patches/camera/cam_flash_core.c`：`QUERYCURR` 返回 `1500mA`，在 `cam_flash_low()` 中实现 4 档电流缩放。
  - `patches/camera/cam_flash_dev.c`：补齐 `CAM_FLUSH_REQ` 处理逻辑。
  - 使用干净的主线 `leds-qcom-flash.ko`。

---

## 4. 屏幕亮度调节与曲线线性化 (RM692E5)

- **根因**：
  1. 原作者 HWC 与 `vendor_sepolicy.cil` 硬编码了 `/sys/class/backlight/ae94000.dsi.0`，而 ColorOS `DisplayPanelInterface_Ext` 与 `sensors-hal` 读取 `/sys/class/backlight/panel0-backlight`。
  2. ColorOS 框架下发的 13-bit 亮度值 (`0..8191`) 经过了非均匀分段映射（`0..2048 -> 0..3515`，`2048..8191 -> 3515..4045`），直接写入 12-bit DBV 导致亮度滑条拉动不到五分之一就飙到最高亮。
- **修复**：
  - `patches/kernel/panel-oneplus-rm692e5.c`：同时注册 `ae94000.dsi.0` 与镜像节点 `panel0-backlight`，并在 `oneplus_rm692e5_bl_update_status()` 中对 13-bit → 12-bit 拐点做分段线性化逆映射，输出平滑的 `1..4095` RM692E5 DBV 曲线。
  - `ksu-hooks/98-panel-backlight.sh`：开机修正 `panel0-backlight` 节点权限与 SELinux 上下文。

---

## 5. 第三方相机与工程相机兼容 (全局 SWFD)

- **根因**：在 6.18 主线内核环境下不存在 `/dev/synx_device`，非白名单应用调用相机时会进入硬件人脸检测节点 `FDHwNode::PostPipelineCreate()` 并触发 `SIGABRT`。
- **修复**：
  - `scripts/patch_camx_global_swfd.py` 对原厂 `/vendor/lib64/hw/camera.qcom.so` 偏移 `0x14cead8` 做单指令 ARM64 修补（`0xb9411388` → `0x1400000b` 即 `b 0x14ceb04`），对所有应用无条件置位 `m_bNeedSWFD = 1`，绕过 `/dev/synx_device`。
  - 通过 `ksu-hooks/98-camera-swfd.sh` 开机自动 bind-mount，无需修改 `/vendor` 分区。

---

## 6. 已知遗留问题

- **人脸解锁录入无响应**：`vendor.oplus.hardware.biometrics.face@1.0-service` 在系统启动阶段卡死在 `BiometricScheduler` 的 `FaceInternalCleanupClient(userId=999)`，尚未进入相机打开阶段，属于生物识别服务侧独立问题。
