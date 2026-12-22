#ifndef _COMPAT_DMA_IOMMU_H
#define _COMPAT_DMA_IOMMU_H
#include <linux/iommu.h>
#include <linux/dma-mapping.h>
static inline int iommu_dma_enable_best_fit_algo(struct device *dev) { return 0; }
#endif
