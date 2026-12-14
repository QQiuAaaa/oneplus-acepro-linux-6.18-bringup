# Slot A DLKM Delivery

## Image

The delivered `vendor_dlkm_a.img` is the charging-report build for Linux 6.18.

| Field | Value |
| --- | --- |
| Size | 159444992 bytes |
| SHA-256 | `823a7780f3723f0ffac69f49875d0a38b932842b8a4d59142d6424d991c10249` |
| Base image | Wi-Fi, Bluetooth, and key DLKM `bbcd0c48d4ae9f086806981df2c565cee6026c2f2d6e4a5da6558735584357c1` |
| Files changed from base | `lib/modules/oplus_chg.ko` only |
| Changed module SHA-256 | `0ba5528c768c390695b2cc337f9bfef607ec920a07acc189cc52363c94264bbb` |

## Repair Included

The PMIC firmware reports charger type using a fixed ABI value. The previous code compared that value with a Linux USB-type enum whose numeric values changed in 6.18. Firmware value 9 therefore fell through to `Unknown`, and Android healthd treated an attached charger as offline.

The updated `oplus_chg.ko` maps firmware value 9 to USB DCP, maps HVDCP variants to DCP, and maps PD_SDP to SDP. It refreshes the reported type after insertion, APSD completion, and GLINK recovery, then calls `power_supply_changed()` when the type changes. The USB supply is discoverable while offline, and its `online` state continues to reflect physical connection state.

The SuperVOOC protocol and handshake implementation was not changed. This patch repairs charger type and power-supply status reporting consumed by Android. Voltage propagation into Android's system-wide battery reporting remains unverified.

## Inherited Modules

The image retains the base DLKM's Wi-Fi, Bluetooth kernel-module, and key-driver support. The Wi-Fi firmware and Android Bluetooth HAL/service changes are delivered in vendor files, outside this DLKM image. The PON key support modules are retained.

The `msm.ko` and `panel-oneplus-rm692e5.ko` files match the base image. No GPU frequency implementation or first-frame display handoff change was added in this build. The image's `modules.options` contains `options msm op66_early_drm_client=1`. The captured boot command line contains `msm.op66_early_drm_client=0`, so the effective runtime value needs to be verified from the running module state.

`arm_smmu_device_reset()` is not changed by this DLKM delta. Available evidence does not connect it to the charger report patch or establish it as the cause of the black panel.

## Verification And Device State

The candidate passed `e2fsck -fn`. Its module imports and CRCs were checked against the base image during the build. The Recovery flash script verified the image and transfer hashes, wrote Slot A, read the full partition back, and verified the same SHA-256. The `misc` region was cleared and verified before Android reboot.

Android booted after the write. The panel was still reported black, so display recovery is not accepted. The charger UI fix still needs Android testing with ordinary charging and SuperVOOC, including unplug and reconnect behavior.

The separate `vendor_dlkm_a_failed_display_candidate_217d96d9.img` is excluded from the delivered image. It was present during a reported black-screen and reboot-loop test, but the available test did not isolate whether that image caused those symptoms.
