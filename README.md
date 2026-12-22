# OnePlus Ace Pro (`PLK110` / `cape` / `ovaltine_21841`) — Linux 6.18.39 ACK + Android 17 Bring-Up & Kernel Modules

> **配套标准 ACK 6.18 内核主仓库**：[`ColorArchive/android_kernel_common_6.18_cape`](https://github.com/ColorArchive/android_kernel_common_6.18_cape)（分支 `main`，已同步至最新 commit `2cacdafc53bc`）
>
> 本仓库是配套上述标准 ACK 6.18 内核树的**外置内核模块、设备树增量补丁、DLKM 打包与 Recovery 热插拔调试工具仓**，归档了一加 Ace Pro（骁龙 8+ Gen 1 / SM8475 / `cape` / PCB `ovaltine_21841`）从 **Linux 5.10 原厂内核跨代升级至 Linux 6.18.39 ACK + Android 17** 的全部外置模块移植（KGSL 硬件调频、Haptics 线性马达、AudioReach + TFA9874 音频栈）、增量补丁与验证脚本。
>
> **状态说明**：因机主已更换 iPhone 15 Pro Max，本项目正式封存归档，供后续 SM8475 / SM8450 主线化及高版本 ACK 移植开发者参考复用。

## 与 ACK 6.18 内核仓的配合方式

```bash
# 1. 拉取配套的标准 ACK 6.18 for cape 内核主仓库
git clone -b main https://github.com/ColorArchive/android_kernel_common_6.18_cape.git /var/tmp/android17-6.18

# 2. 拉取本外置模块与工具仓库
git clone https://github.com/Shuaige77791/oneplus-acepro-linux-6.18-bringup.git
```

- `modules/kgsl-6.18/`、`modules/haptics-6.18/`、`modules/audio-6.18/` 中的构建脚本默认指向 `/var/tmp/android17-6.18`（`O=out-gki`），即 [`ColorArchive/android_kernel_common_6.18_cape`](https://github.com/ColorArchive/android_kernel_common_6.18_cape)。
- `kernel-patches/` 保存了相对 ACK 6.18 基线 `04b584496c29` 的完整 `git diff`、DTS 与配置片段备份，便于对照审计或独立打补丁。

---

## 硬件适配状态总览（Hardware Bring-Up Matrix）

| 子系统 | 状态 | 核心方案与关键发现 |
| :--- | :---: | :--- |
| **启动与内核基线** | ✅ 已实测通过 | Linux **6.18.39 ACK** (`android17-6.18`) + Android 17 桌面启动，Slot A 独立刷写 |
| **显示与无缝衔接** | ✅ 已实测通过 | `panel-oneplus-rm692e5.c` + `msm.ko` + `op66_fbprintk.c`；对齐 6.6 无缝接管（`op66fb` 保持至 Android 首帧提交）、DSI 1100 Mbps 零花屏闪线 |
| **GPU & 硬件 DCVS 调频** | ✅ 已实测通过 | `msm_kgsl.ko`（`kgsl-6.18`）；移除屏蔽真实 `vmlinux` 符号的 8 个 `qcom_scm_dcvs_*` stub，打通 TrustZone 硬件 DCVS（`tz_init ret=0 core=1 ca=1`，**220–900 MHz** 13 档动态调频）+ 保留 `GEN7_CP_AHB_CNTL = 0x1` 零花屏修复 |
| **USB ADB & 热插拔** | ✅ 已实测通过 | `g_serial.enable=0` + 编译注入 `ucsi_glink.ko`（解决 `dr_mode="otg"` + `usb-role-switch` 缺少 UCSI PMIC GLINK 导致的设备描述符请求失败） |
| **电量与快充 (`oplus_chg`)** | ✅ 已实测通过 | 修复开机电量跳变 bug（直出真实电量与电压）；SuperVOOC 握手正常（实测在 100% 电量下受原厂 `VOOC_HIGH_SOC = 90` 保护逻辑限制，低于 90% 触发） |
| **蓝牙（BR/EDR + BLE）** | ✅ 已实测通过 | `hci_qca.c` + `android.hardware.bluetooth-service.cape` AIDL v1；实测与 iPhone SE gen2 配对成功并持久化（`BOND_TYPE_PERSISTENT`、`[ DUAL ]`） |
| **X 轴线性马达（Haptics）** | ✅ 已实测通过 | 移植 `qpnp-pbs.ko` + `qcom-hv-haptics.ko`（PM8350B `qcom,hv-haptics@f000` + `cl_brake@7c`）；Recovery `FF_CONSTANT` 实测及 Android 震动均通过 |
| **重启模式 (`reboot-mode`)** | ✅ 已刷入加载 | `nvmem_qcom-spmi-sdam.ko` + `nvmem-reboot-mode.ko` + 完整 DTB `mode-*` 映射表 |
| **Wi-Fi (`ath11k`)** | ✅ 已适配 | `drivers/net/wireless/ath/ath11k/wmi.{c,h}` 适配及模块构建脚本 |
| **音频栈（AudioReach + 双 TFA9874）** | 🚧 **99% 就绪** | 从 5.10 原厂源码移植全部 **29 个模块**（29/29 CRC PASS）并在 Android 下全部加载；`gpr`、`/dev/aud_pasthru_adsp`、`lpass-cdc`、`rx/tx/va-macro`、`swr1/swr2`、`wcd938x-slave`（RX+TX）、双 `tfa98xx`（`2-0034`/`2-0035`, `TFA9874`）均已绑定；仅剩最后两步：`wcd938x_codec` 探测排查 + 接入 `audio_extend_drv.c`（`CONFIG_AUDIO_EXTEND_DRV`）把 `TERT_MI2S` 绑定到双 TFA9874 |
| **NFC / 传感器（SLPI）/ 指纹** | ⏳ 未开始 | 留待后续开发者沿用本仓库的 5.10 移植 + Recovery 热插拔流程继续推进 |

---

## 目录结构

```text
.
├── README.md                              # 项目总览与适配矩阵
├── kernel-patches/
│   ├── BASE_COMMIT.txt                    # android17-6.18 基线 commit 信息
│   ├── 0001-android17-6.18-cape-core.patch # 内核主线树全部修改的统一 git diff
│   ├── dts/                               # sm8450-cape*.dts / dtsi
│   ├── configs/                           # cape*.fragment 内核配置片段
│   └── added-drivers/                     # 新增树内驱动与头文件（RM692E5 面板、op66_fbprintk、oplus_chg、qseecom/smcinvoke、tmecom 等）
├── modules/
│   ├── kgsl-6.18/                         # Adreno Gen7 KGSL 6.18 移植源码 + 硬件 DCVS 构建/测试脚本
│   ├── haptics-6.18/                      # PM8350B 线性马达移植、DTB 补丁与 Recovery FF 测试脚本
│   ├── audio-6.18/                        # 5.10 AudioReach (28 模块) + OPLUS TFA9874 6.18 移植脚本与 DTB overlay 构建脚本
└── scripts/                               # DLKM 注入、Slot A 安全刷写、重启模式审计与各子系统构建脚本
└── docs/
    ├── HARDWARE_STATUS_AND_NOTES.md       # 各子系统避坑记录、vendor_a 最小 20 文件修改清单、音频最后 1% 续接指南
    ├── RECOVERY_MODULE_BRINGUP_6.18.md    # 核心方法论：在 Recovery 中直接 insmod 热测 6.18 驱动
    ├── OFFLINE_BT_DISPLAY_20261212.md     # 蓝牙与显示离线适配记录
    └── DLKM_DELIVERY_20261213.md          # DLKM 打包与交付基线说明
```

---

## 核心调试方法论：Recovery `insmod` 热测工作流

传统内核移植每改一行驱动就要重新打包 `vendor_dlkm` → 刷写 → 重启进 Android，耗时且易翻车。本项目采用由机主提出的 **Recovery 热插拔验证流**（详见 [docs/RECOVERY_MODULE_BRINGUP_6.18.md](docs/RECOVERY_MODULE_BRINGUP_6.18.md)）：

1. 在 WSL 编译出目标 `.ko` 并校验 **modversions CRC 100% PASS**；
2. 手机保持在 Recovery（拥有 root shell 与完整 `dmesg`），直接 `adb push` 到 `/tmp/` 并按依赖顺序 `insmod`；
3. 实时观察 `dmesg`、sysfs 绑定状态与硬件功能（如 GPU 频率档位切换、马达 `FF_CONSTANT` 震动、SoundWire/I2C 枚举）；
4. 确认完全通过后，再一次性注入 `vendor_dlkm_a`（`e2fsck -fn` + SELinux xattr 校验），以 `blockdev --setrw` + `dd` + **全量 SHA256 回读校验** + 清零 `misc` 的方式安全刷入 **Slot A**（全程不使用 `fastbootd`，不触碰 Slot B / ABL / `vbmeta` / `/data`）。

---

## 给后续接手者的「音频最后 1%」提示

若你有 SM8475 / Ace Pro 真机希望直接点亮音频，只需完成以下两步（详细见 [docs/HARDWARE_STATUS_AND_NOTES.md](docs/HARDWARE_STATUS_AND_NOTES.md)）：
1. 在 Recovery 下 `insmod` 全套 29 个音频模块，读取 `dmesg` 中 `wcd938x_probe()` / `wcd938x_bind()` 的报错行并修复；
2. 从 5.10 原厂 `vendor/oplus/kernel/audio/asoc/audio_extend_drv.c` 启用 `CONFIG_AUDIO_EXTEND_DRV`，并在 `build_vboot_audio.sh` 中补入 `oplus,audio-drv` DT 节点（注意 6.18 下两颗 TFA9874 位于 I2C 总线 **2**：`tfa98xx.2-0034` / `tfa98xx.2-0035`，DAI 名 `tfa98xx-aif-2-34` / `tfa98xx-aif-2-35`），即可将 `TERT_MI2S` 正确路由至双扬声器。

---

*Archived on 2026-12-14. Good luck & have fun hacking!*


---

## 后续推进：ColorOS 17 全硬件补全（[`android17-bringup/`](android17-bringup/)）

在原作者封存的基础上，基于 ColorOS 17 (`PYB110_17.0.2.301`) 继续推进并实机验证，**所有 12 套外置内核模块源码、内核 tree diff、实机完整 DTB、构建脚本与 KernelSU 持久化脚本均已归档至 [`android17-bringup/`](android17-bringup/)**：

| 模块 | 状态 | 对应源码 / 关键修复 |
| --- | --- | --- |
| Wi-Fi (`ath11k` / WCN6855) | ✅ 正常 | `modules/wifi-ctrl-6.18/` (`cape_wifi_ctrl.ko`) + `qrtr-mhi.ko` + 固件 SELinux 标签 |
| 蓝牙控制面 + 蓝牙耳机音频 | ✅ 正常 | `hci_uart` + `qca` 固件；SW A2DP (`audio.bluetooth.default.so`) + 关闭 offload |
| NFC | ✅ 正常 | `modules/nfc-6.18/` (`oplus_nfc.ko`) + DTB 节点 |
| 屏下指纹（录入 & 解锁） | ✅ 正常 | `modules/fingerprint-6.18/` (`oplus_fp_common.ko`, `uff_fp_driver.ko`) + 面板 HBM / `uiready` |
| 传感器（33 个在线 / SLPI） | ✅ 正常 | `modules/sensors-6.18/` + `modules/fastrpc-6.18/` (`frpc-adsprpc.ko`) |
| 视频硬解 / 硬编（13 个 Codec） | ✅ 正常 | `modules/video-driver-6.18/` (`msm_video.ko`，替代主线 `venus-*`) |
| 扬声器外放（AudioReach + 双 TFA9874） | ✅ 正常 | `modules/audio-kernel-6.18/` + `card_state` 0666、ION 32-bit DMA 掩码、FastRPC `rhvm={22,37}`、6.18 `dummy_dma_open` 修复、`gpio122/123` MI2S 修正 |
| 原生 / 第三方 / 工程相机 | ✅ 正常 | `modules/camera-kernel-6.18/` + `camcc-sm8450.c` 修复 + `camera.qcom.so` 单指令全局 SWFD 补丁 |
| 闪光灯 / 手电筒 | ✅ 正常 | `modules/leds-flash-6.18/` + DTB 4 通道 `led-sources` + 手电 4 档电流缩放 + `CAM_FLUSH_REQ` |
| 触摸屏 / 屏幕亮度调节 | ✅ 正常 | `modules/touchpanel-6.18/` (S3910) + 双背光节点 + RM692E5 13-bit→12-bit 亮度曲线线性化 |
| 线性马达 / `/proc/devinfo/lcd` | ✅ 正常 | `modules/haptics-6.18/` + `modules/devinfo-lcd-6.18/` |
| 人脸录入 | ⚠️ 已知问题 | 人脸服务开机卡在 `FaceInternalCleanupClient(userId=999)` |

详见 [`android17-bringup/README.md`](android17-bringup/README.md) 与 [`android17-bringup/docs/BRINGUP_LOG.md`](android17-bringup/docs/BRINGUP_LOG.md)。
