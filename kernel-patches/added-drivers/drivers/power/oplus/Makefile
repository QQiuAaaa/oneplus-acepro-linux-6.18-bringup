
# --- 6.18 port integration ---
subdir-ccflags-y += -DOPLUS_CHG_KO_BUILD -DOPLUS_FEATURE_CHG_BASIC
subdir-ccflags-y += -Wno-missing-prototypes -Wno-error
subdir-ccflags-y += -include $(srctree)/drivers/power/oplus/oplus_618_compat.h
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/adapter_ic
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/wireless_ic
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/chargepump_ic
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/op_wlchg_v2
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/ufcs
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/ufcs/ufcs_ic
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/voocphy
subdir-ccflags-y += -I$(srctree)/drivers/power/oplus/v1/gauge_ic
ifeq ($(CONFIG_OPLUS_CHG),n)

ifeq ($(CONFIG_OPLUS_CHG_V2),n)
obj-y				+= v1/
else ifeq ($(CONFIG_OPLUS_CHG_V2),)
obj-y				+= v1/
else
obj-$(CONFIG_OPLUS_CHG_V2)	+= v2/
endif

else ifeq ($(CONFIG_OPLUS_CHG),)

ifeq ($(CONFIG_OPLUS_CHG_V2),n)
obj-y				+= v1/
else ifeq ($(CONFIG_OPLUS_CHG_V2),)
obj-y				+= v1/
else
obj-$(CONFIG_OPLUS_CHG_V2)	+= v2/
endif

else

obj-$(CONFIG_OPLUS_CHG)		+= v1/
obj-$(CONFIG_OPLUS_CHG_V2)	+= v2/
ifeq ($(CONFIG_OPLUS_CHG),m)
ifeq ($(CONFIG_OPLUS_CHG_V2),m)
obj-m	+= oplus_chg_symbol.o
endif
endif

endif

obj-$(CONFIG_OPLUS_CHG_TEST_KIT) += test-kit/
obj-$(CONFIG_OPLUS_FEATURE_CHG_DEBUG_KIT) += debug-kit/
obj-$(CONFIG_OPLUS_DYNAMIC_CONFIG) += config/
obj-$(CONFIG_OPLUS_WIRELESS_PEN) += wireless_pen/
obj-$(CONFIG_OPLUS_I2C_RST_NOTIFY) += gauge_i2c_rst/

ifdef CONFIG_OPLUS_PD_EXT_SUPPORT
obj-$(CONFIG_TCPC_CLASS) += pd_ext/
endif
