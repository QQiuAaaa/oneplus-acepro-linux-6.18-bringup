#ifndef _COMPAT_QCOM_IOMMU_UTIL_H
#define _COMPAT_QCOM_IOMMU_UTIL_H
#include <linux/iommu.h>
struct qcom_iommu_fault_ids {
	u32 bid;
	u32 pid;
	u32 mid;
};
static inline int qcom_iommu_get_fault_ids(struct iommu_domain *domain,
					   struct qcom_iommu_fault_ids *fids)
{
	return -EOPNOTSUPP;
}
#endif
