CONFIG_SPECTRA_ISP := y
CONFIG_SPECTRA_ICP := y
CONFIG_SPECTRA_JPEG := y
CONFIG_SPECTRA_CUSTOM := y
CONFIG_SPECTRA_SENSOR := y

ccflags-y += -DCONFIG_SPECTRA_ISP=1
ccflags-y += -DCONFIG_SPECTRA_ICP=1
ccflags-y += -DCONFIG_SPECTRA_JPEG=1
ccflags-y += -DCONFIG_SPECTRA_CUSTOM=1
ccflags-y += -DCONFIG_SPECTRA_SENSOR=1
ccflags-y += -DOPLUS_FEATURE_CAMERA_COMMON=1
ccflags-y += -I/var/tmp/camera-kernel-6.18/compat/include
ccflags-y += -include /var/tmp/camera-kernel-6.18/compat/cam_618_compat.h
ccflags-y += -Wno-error=missing-prototypes -Wno-error=implicit-fallthrough -Wno-error=format -Wno-error=unused-variable -Wno-error=macro-redefined -Wno-error=array-bounds -Wno-error=strict-prototypes -Wno-error=attribute-warning

CONFIG_SPECTRA_OPLUS := y
CONFIG_LEDS_QTI_FLASH := y
ccflags-y += -DCONFIG_SPECTRA_OPLUS=1
ccflags-y += -Wno-error=frame-larger-than
