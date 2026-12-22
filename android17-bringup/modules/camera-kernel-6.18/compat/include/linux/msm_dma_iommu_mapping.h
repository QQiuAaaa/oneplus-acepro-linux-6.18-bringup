#ifndef _COMPAT_MSM_DMA_IOMMU_MAPPING_H
#define _COMPAT_MSM_DMA_IOMMU_MAPPING_H
#include <linux/dma-buf.h>
#include <linux/dma-mapping.h>
#ifndef DMA_ATTR_DELAYED_UNMAP
#define DMA_ATTR_DELAYED_UNMAP 0
#endif
#ifndef DMA_ATTR_IOMMU_USE_UPSTREAM_HINT
#define DMA_ATTR_IOMMU_USE_UPSTREAM_HINT 0
#endif
static inline int msm_dma_unmap_all_for_dev(struct device *dev) { return 0; }
static inline int msm_dma_map_sg_lazy(struct device *dev, struct scatterlist *sg, int nents,
				      enum dma_data_direction dir, struct dma_buf *dmabuf, unsigned long attrs)
{
	return dma_map_sg_attrs(dev, sg, nents, dir, attrs);
}
static inline void msm_dma_unmap_sg(struct device *dev, struct scatterlist *sgl, int nents,
				    enum dma_data_direction dir, struct dma_buf *dmabuf)
{
	dma_unmap_sg(dev, sgl, nents, dir);
}
#endif
