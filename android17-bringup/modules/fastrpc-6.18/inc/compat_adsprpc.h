#ifndef _COMPAT_ADSPRPC_H
#define _COMPAT_ADSPRPC_H
#include <linux/cpu.h>
#include <linux/platform_device.h>
#include <linux/firmware/qcom/qcom_scm.h>
#include <linux/dma-mapping.h>
#include <linux/device.h>
#ifndef DMA_ATTR_SYS_CACHE_ONLY
#define DMA_ATTR_SYS_CACHE_ONLY 0
#endif
static inline int iommu_dma_enable_best_fit_algo(struct device *dev) { return 0; }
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
#endif
