#ifndef _COMPAT_QCOM_SECURE_BUFFER_H
#define _COMPAT_QCOM_SECURE_BUFFER_H
#include <linux/scatterlist.h>
#include <linux/firmware/qcom/qcom_scm.h>
#define VMID_HLOS QCOM_SCM_VMID_HLOS
#define VMID_SSC_Q6 0x5
#define VMID_ADSP_Q6 0x6
#define VMID_CP_TOUCH 0x8
#define VMID_CP_BITSTREAM 0x9
#define VMID_CP_PIXEL 0xA
#define VMID_CP_NON_PIXEL 0xB
#define VMID_CP_CAMERA 0xD
#define VMID_HLOS_FREE 0xE
#define VMID_MSS_MSA 0xF
#define VMID_MSS_NONMSA 0x10
#define VMID_CP_SEC_DISPLAY 0x11
#define VMID_CP_APP 0x12
#define VMID_LPASS 0x16
#define VMID_WLAN 0x18
#define VMID_WLAN_CE 0x19
#define VMID_CP_SPSS_SP 0x1A
#define VMID_CP_CAMERA_PREVIEW 0x1D
#define VMID_CDSP 0x1E
#define VMID_CP_SPSS_SP_SHARED 0x22
#define VMID_CP_SPSS_HLOS_SHARED 0x24
#define VMID_ADSP_HEAP 0x25
#define VMID_CP_CDSP 0x2A
#define VMID_NAV 0x2B
#define VMID_INVAL -1
#define PERM_READ QCOM_SCM_PERM_READ
#define PERM_WRITE QCOM_SCM_PERM_WRITE
#define PERM_EXEC QCOM_SCM_PERM_EXEC
static inline int hyp_assign_phys(phys_addr_t addr, u64 size, u32 *src_vm_list, int src_nelems,
				  int *dest_vm_list, int *dest_perm_list, int dest_nelems)
{
	u64 src_perms = 0;
	struct qcom_scm_vmperm dst[4];
	int i;
	if (dest_nelems > 4)
		return -EINVAL;
	for (i = 0; i < src_nelems; i++)
		src_perms |= BIT_ULL(src_vm_list[i]);
	for (i = 0; i < dest_nelems; i++) {
		dst[i].vmid = dest_vm_list[i];
		dst[i].perm = dest_perm_list[i];
	}
	return qcom_scm_assign_mem(addr, size, &src_perms, dst, dest_nelems);
}
static inline int hyp_assign_table(struct sg_table *table, u32 *src_vm_list, int src_nelems,
				   int *dest_vm_list, int *dest_perm_list, int dest_nelems)
{
	struct scatterlist *sg;
	int i, ret = 0;
	for_each_sgtable_sg(table, sg, i) {
		ret = hyp_assign_phys(sg_phys(sg), sg->length, src_vm_list, src_nelems,
				      dest_vm_list, dest_perm_list, dest_nelems);
		if (ret)
			return ret;
	}
	return 0;
}
#endif
