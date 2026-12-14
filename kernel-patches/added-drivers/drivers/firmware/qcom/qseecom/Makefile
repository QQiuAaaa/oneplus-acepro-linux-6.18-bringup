ccflags-y += -I$(src) -Wno-unused-function -Wno-unused-variable -Wno-missing-prototypes -Wno-unused-but-set-variable
obj-$(CONFIG_QSEECOM_COMPAT) += qseecom_dlkm.o
qseecom_dlkm-objs := qseecom.o
qseecom_dlkm-$(CONFIG_COMPAT) += qseecom_32bit_impl.o
