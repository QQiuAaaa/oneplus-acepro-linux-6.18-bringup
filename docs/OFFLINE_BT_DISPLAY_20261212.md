# Cape 6.18 蓝牙与显示离线交付

## 本轮范围与状态

用户最后指令要求完全离线推进。此次工作在 Windows 和 WSL 的现有源码、镜像、日志上完成，设备操作次数为 0。

交付覆盖蓝牙扫描与连接调查、扫描修复候选，以及禁用 DRM 开机控制台和延迟显示接管候选。蓝牙完整功能与开机画面连续性需要实机验收。

本轮开始时已上机的 Wi-Fi、蓝牙、按键镜像用作文件系统基线。充电上报候选单独保存在此前输出中，本轮三镜像采用已上机基线。

## 交付位置

Windows 目录为 `C:\op618_work\offline_bt_display_20261212`。

WSL 完整目录为 `/var/tmp/cape-offline-bt-display-20261212`，Windows 可访问 `\\wsl.localhost\dev\var\tmp\cape-offline-bt-display-20261212`。

C 盘剩余空间约 0.5 GiB，因此 730 MB 的 vendor 镜像保存在 WSL。vendor_boot 和 vendor_dlkm 另有 Windows 交付副本。镜像文件、SHA256SUMS 与文件差异报告相互对应。

| 分区 | 文件 | 字节数 | SHA256 |
| --- | --- | --- | --- |
| vendor_a | vendor_a_6.18_bt_standard_inquiry_20261212.img | 730136576 | 8cb9df0dabfc353bd38f53c7610b71425b0d5c17821704207decc89c7cdebbe7 |
| vendor_boot_a | vendor_boot_6.18_fbprintk_android_handoff_20261212.img | 11476992 | 067da43a457d41cb95461289af06e4816d174b5b575b74999e42aa69dff62f17 |
| vendor_dlkm_a | vendor_dlkm_6.18_panel_android_handoff_20261212.img | 159444992 | 1fefc00f42e25ff379fae4ef89007bcc0838a6d41e228028a0060da018c04d49 |

`vendor_a` 位于 WSL 的 `images` 子目录，其余两份同时位于 Windows 交付目录。`sources` 保存本轮最终源码与构建脚本，`patches` 保存本轮差异，`verify` 保存镜像与模块校验结果。

## 蓝牙证据

本次分析使用此前本地采集的 `bt-final-android-pairing-20261212.log`、`bt-user-pair-failure-logcat-20261212.log`、原厂蓝牙文本日志，以及 `charging-bt-bugreport-20261212.zip`。原日志位于 `C:\op618_work\display_compat_rollback_20261212`。摘录保存在 WSL `evidence/bt-*-evidence.txt`，附原始行号。

### 扫描

1. 原厂函数 `0x7139f4` 读取 `persist.bluetooth.br.hs.inquiry`，默认 true，按轮次返回 3 或 8 个 Inquiry 单位，即 3.84 或 10.24 秒。false 路径固定返回 10，即 12.8 秒。反汇编见 `evidence/inquiry-switch-disassembly.txt`。
2. 20:45:46.212 与 20:45:52.387 收到 Extended Inquiry Result，随后 `deviceFoundCallback` 报告 iPhone。Classic 扫描有实际结果。此前 LE 也曾发现周边设备。
3. 20:47:05.470 设置页启动发现，20:47:06.950 同一包 `com.oplus.wirelesssettings` 调用 cancelDiscovery，该轮只有约 1.48 秒。其他轮次也存在约 1.5 至 4 秒的主动取消。
4. `Received inquiry complete when no inquiry was active` 多次紧随取消流程，现有文本不足以证明 HAL 重复收包。现存 CFA 文件只有 16 字节文件头，缺少完整 HCI 包。
5. 原厂 Classic Inquiry 在 `0x702f98` 直接通过 GD HCI 虚调用排队，绕过常见 shim 的命令打印。早先依据缺少 `Sending command INQUIRY` 推断未发命令的判断已纠正。

候选服务在 initialize 时设置 `persist.bluetooth.br.hs.inquiry=false`，用原厂栈现有分支延长扫描窗口。HAL 新增 Inquiry 参数、Inquiry Command Status、Inquiry Complete 结果计数、取消、LE scan enable 和断连原因日志。

这项改动针对短扫描窗口。设置页仍可主动取消扫描，其调用原因与 UI 过滤行为需要下一次现场对照。扫描稳定性与特定外设发现率尚未验收。

平台 property_contexts 将 `persist.bluetooth.` 映射为 `bluetooth_prop`，平台策略允许 hal_bluetooth 设置此属性。设置失败会写入服务日志并继续原有初始化。

### 配对后连接

针对日志中 iPhone SE gen2 的完整时序如下。

| 时间 | 事件 |
| --- | --- |
| 20:45:33.150 | 远端发起 BR/EDR ACL 连接成功 |
| 20:45:38.717 | 本机确认配对码 |
| 20:45:40.481 | BR/EDR BONDED，status success |
| 20:45:40.662 | Encryption success，key_size 16 |
| 20:45:40.735 | PAN 已打开，本地 NAP、远端 PANU |
| 20:45:40.746 | PanService 主动 disconnectPanNative |
| 20:45:40.878 | HFP client 记录 Incoming AG rejected，connectionPolicy -1、bondState 12 |
| 20:45:41.169 | SDP_SUCCESS，获得 11 个服务 UUID |
| 20:45:41.179 | SMP CTKD 成功，LE BONDED |
| 20:45:41.630 | L2CAP 无动态 channel，idle timer 请求断 ACL |
| 20:45:41.754 | 最终原因 CONNECTION_TERMINATED_BY_LOCAL_HOST，0x16 |

同一 bugreport 中 PanService 的 `mTetherOn` 为 false。PAN 建链后进入共享关闭分支，被 Android 本地服务关闭。HFP client 的 `connectionPolicy=-1` 表示 UNKNOWN，针对该入站连接走拒绝路径。两个业务通道关闭，SDP 结束，L2CAP 空闲定时器断开 ACL，持久绑定记录仍为 BONDED。

因此这组现场已经完成 SSP、加密、SDP 和 CTKD。用户看到的连接失败在本地 profile 策略处可以定位。该结论适用于这次 iPhone 样本。耳机、音箱、键盘等外设的业务连接仍需对应日志和验收。

本轮按现有证据选择了延长扫描窗口和补齐 HAL 日志。完整的扫描、配对后业务连接修复仍未验收。

### 蓝牙产物

服务 SHA256 为 `8b5bfa2320cb53f3b971d7bd522d4e64d2ae0e88480c39753b09ee611cb4703d`。

vendor 相对基线的文件差异仅为 `bin/hw/android.hardware.bluetooth-service.cape`，属主、权限和 SELinux xattr 校验通过。报告见 `verify/vendor-image-diff.json`。

## 显示接管修复

### 因果链

当前内核启用 DRM log client，msm 已有 `op66_early_drm_client` 参数。上机基线在 vendor_boot cmdline 和 DLKM modules.options 中均指定为 1，KMS post-init 因此建立内核 DRM client 并提前 modeset。

与此同时，MDSS probe 执行 DT 指定的块复位，面板 probe 使用 GPIOD_OUT_HIGH 改变 RESET/VOUT，DPU hw_init 新建并绑定显示 SMMU 页表，初始化结束释放 runtime PM。每一处都可能在 Android 首帧前影响 ABL 画面。关闭早期 DRM client 后，面板供电还需要在等待首帧期间保留消费者引用。

### 本轮改动

1. vendor_boot header 与 `/chosen/bootargs` 统一保留 `console=op66fb op66_fbprintk.enabled=1`，指定 `msm.op66_early_drm_client=0`。DLKM `modules.options` 同步为 0。
2. 当前 DTB 删除 `/soc/display-subsystem@ae00000` 的 `resets`，让 MDSS probe 跳过可选块复位。
3. 面板 RESET/VOUT 使用 GPIOD_ASIS 请求，保留 ABL 电平。首次 prepare 才配置 GPIO 方向并执行既有复位和 DCS 初始化。
4. 面板 probe 持有 VDDIO/VCI 电源引用，首次 prepare 将引用移交正常面板生命周期。首次 prepare 前卸载或 probe 失败，由 devm action 释放引用。
5. 仅对 `oneplus,cape`，显示 SMMU domain 的 attach 推迟到 framebuffer_prepare，即 Android 开始准备首个扫描缓冲区。初始化阶段保留域对象和 GPUVM 分配器，attach 失败返回错误，后续 prepare 可重试。
6. 仅对 `oneplus,cape`，DPU 保留初始化 runtime PM 引用。首次 active CRTC 提交完成时通过 xchg 一次性释放，销毁时也有收尾路径。

现有亮度、60/90/120 Hz 模式、DSC PPS 与正常 prepare/unprepare 继续参与首次 modeset。`fbprintk` 仍通过旧 ABL framebuffer 输出。

显示 SMMU 的变化发生在 `msm_iommu_disp_new` 和 framebuffer_prepare。历史 GPU 页表问题中提到的 `arm_smmu_device_reset()` 需要按其硬件域及调用时机单独分析。本轮显示修复依据是 MDSS 的复位、GPIO、电源和显示域 attach 路径。

### 离线验证

- 面板模块与 msm 模块编译成功，最终构建日志通过。
- 面板与 msm 的所有导入符号 CRC、vermagic 对照通过。msm 旧导入全部保留相同 CRC，依赖模块列表一致。
- `qcom_ubwc_config_get_data` 提供者取现有构建的 ubwc_config 模块，其 CRC 为 0x4ead842c，与基线 msm 的导入一致。其余模块提供者从基线 DLKM 读取。
- msm 中已禁用 adreno_register，候选无 qcom,kgsl-3d0 绑定条目。重编前的现有源码与已上机 msm 在三个未注册的 a6xx_gmu 函数上存在既有大小差异，已记录在 `verify/msm-function-sizes.json`。本轮继续基于现有源码构建。
- DLKM 文件差异限定为 msm.ko、panel-oneplus-rm692e5.ko 与 modules.options，元数据及 SELinux xattr 对照通过。
- vendor_boot 的 ramdisk、ramdisk table、bootconfig 逐字节对照通过。DTB 属性差异仅 `/chosen/bootargs` 与 MDSS `resets`。
- DTB 保留 `__symbols__`，两个当前 6.18 DTBO 条目分别合并通过。此次对现有 DTB 使用 fdtput 修改。后续从 DTS 重建仍须 `DTC_FLAGS=-@`。
- fsck.erofs、e2fsck -fn 均通过，镜像大小在现有分区容量内。

### 待实机确认

这份候选以首次 framebuffer_prepare 和首次 active 提交作为接管边界。正常面板 prepare 仍执行复位和初始化，首帧接管瞬间可能有短暂黑屏。DPU/MDSS 的初始化保留 UBWC、VBIF 和 IRQ 初始化，等待首帧阶段的实际画面连续性需要实机确认。

下一次验收应核对 DRM log 消失、fbprintk 可见、模块加载后旧画面保留，直到 Android 首次提交。内核增加 `display IOMMU attached for first scanout buffer` 与 `bootloader display handoff completed` 两条时点日志。随后验证亮度、60/90/120 Hz 切换、息屏唤醒与长时间运行。

## 基线与复现

| 基线 | SHA256 |
| --- | --- |
| /var/tmp/cape-bt-keys-20261212/vendor-v3.img | e5ace71cc65c2e2d0e1aa5ac8e6a6bf2296a8bbd7d92608e96f8002240dc1ce3 |
| /var/tmp/cape-bt-keys-20261212/vendor_dlkm.img | bbcd0c48d4ae9f086806981df2c565cee6026c2f2d6e4a5da6558735584357c1 |
| vendor_boot_6.18_gpu_freq_floor_adb_20261212.img | 09ad61e9a91e1f408f98e7d0cc32b167e28bdce0a2c0252e01013c84a889f0dd |

在 WSL 中按顺序执行以下离线脚本。

```sh
bash /mnt/c/op618_work/build_cape_bluetooth_20261212.sh
bash /mnt/c/op618_work/build_cape_offline_panel_20261212.sh
bash /mnt/c/op618_work/build_cape_offline_msm_20261212.sh
python3 /mnt/c/op618_work/pack_cape_offline_bt_display_20261212.py
python3 /mnt/c/op618_work/inspect_cape_msm_scope_20261212.py
python3 /mnt/c/op618_work/archive_cape_offline_bt_display_20261212.py
```

打包脚本复用既有 vendor 候选时会重新挂载比较全部文件内容与元数据。若重新编译的蓝牙服务发生变化，删除该工作目录中旧的 vendor 候选后重打即可，错误校验会阻止旧镜像通过。

## USB 日志归档

完整副本位于 WSL `usb-archive`，含 6 个既有文件、manifest.json 和 SHA256SUMS。Windows 交付目录提供 USB_LOG_MANIFEST.json 与 USB_LOG_SHA256SUMS。

现有采集记载 20:49:48.016 USB_STATE=DISCONNECTED，后续 Android 仍在运行。用户报告 Windows 出现设备描述符请求失败，既有聊天记录曾观察 VID_0000/PID_0002。此次归档采集窗口缺少一次受控物理重插以及对应 EP0/PHY/DWC3 全链日志，USB 重连根因仍待后续定位。

## 验收条件

蓝牙需核对实际 Inquiry duration_units=10，完整扫描期间回报，并将设置页主动取消时间与 HAL 日志对齐。配对需按 BONDED、加密、SDP、目标 profile 的实际数据或音频逐级验收。手机 PAN 测试应明确本地共享设置及双方角色，耳机需单独测试 A2DP/HFP。

本轮镜像等待用户后续安排实机验证。届时沿用已建立的 Recovery 刷写方式，写入与回读哈希核对，每次重启前清 misc 并校验。

## 2026-12-13 DLKM 状态补记

后续显示回退刷写所用的当前 DLKM 是 `C:\op618_work\display_compat_rollback_20261212\vendor_dlkm_6.18_charging_report_20261212.img`，大小 159444992 字节，SHA256 `823a7780f3723f0ffac69f49875d0a38b932842b8a4d59142d6424d991c10249`。Recovery 写入 `vendor_dlkm_a` 后整分区回读哈希匹配，重启前 misc 前 65536 字节已清零校验。Android 已启动，但用户报告屏幕仍黑，不能把显示恢复记为验收通过。

该 DLKM 以 `bbcd0c48d4ae9f086806981df2c565cee6026c2f2d6e4a5da6558735584357c1` Wi-Fi、蓝牙、按键镜像为基线，只替换 `lib/modules/oplus_chg.ko`。改动把 PMIC 固件 ABI 充电类型 9 转为当前内核 USB DCP 类型，将 HVDCP 变体映射到 DCP、PD_SDP 映射到 SDP，并在插拔、APSD 完成和 GLINK 恢复后刷新类型，在变化时通知 power_supply。目标是让 Android healthd 和电池状态界面识别已连接的充电器。SuperVOOC 协议握手驱动本身未修改。

显示相关文件已恢复为 Wi-Fi/蓝牙/按键基线中的 `msm.ko` 与 `panel-oneplus-rm692e5.ko`。`modules.options` 文件内容为 `options msm op66_early_drm_client=1`。这个参数可能被 vendor_boot 命令行覆盖，因此只凭 DLKM 文件不能确定本次启动的实际参数。显示延迟接管候选 `1fefc00f42e25ff379fae4ef89007bcc0838a6d41e228028a0060da018c04d49` 是此前离线产物，未合并为当前这份已回读的 DLKM。

与最终包中哈希为 `217d96d901d10212439132f864833fa3c69464da16b5596a3cb272f34b0072e8` 的显示候选相比，当前 DLKM 的 `msm.ko` 回到 `494696b26f28120c220457e00c35707ca17f8261f75c7b8dd4706024791c7121`，面板模块回到 `7e62c4c0d85b1002d19201d42dc4b8c9e82e37dc1f8d39ef39a6d33be3eb4d98`，充电模块保持 `0ba5528c768c390695b2cc337f9bfef607ec920a07acc189cc52363c94264bbb`。`217d…` 只作为失败显示候选留档，不作为当前刷入版本。`arm_smmu_device_reset()` 与这次 DLKM 内容差异没有直接关联证据，不能从这次面板黑屏推断为其根因。

本次更新了 `C:\op618_work\final_recovery_bundle_20261213\manifest.json` 与 `SHA256SUMS`，主 `vendor_dlkm_a.img` 对齐到回读验证的 `823a…`，失败候选单独留档。最终交付包的四个主分区镜像哈希应以 manifest 为准，DLKM 的实机重启后显示表现仍待进一步诊断。
