#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/errno.h>
#include <linux/scatterlist.h>
#include <linux/io-pgtable.h>
#include <linux/qcom-io-pgtable.h>
#include <linux/dma-buf.h>
#include <linux/clk.h>
#include <linux/remoteproc.h>
#include <linux/devfreq.h>


struct io_pgtable_ops *qcom_alloc_io_pgtable_ops(enum io_pgtable_fmt fmt,
						 struct qcom_io_pgtable_info *info,
						 void *cookie)
{
	return alloc_io_pgtable_ops(ARM_64_LPAE_S1, &info->cfg, cookie);
}

void qcom_free_io_pgtable_ops(struct io_pgtable_ops *ops)
{
	free_io_pgtable_ops(ops);
}

int qcom_arm_lpae_map_sg(struct io_pgtable_ops *ops, unsigned long iova,
			 struct scatterlist *sg, unsigned int nents,
			 int prot, gfp_t gfp, size_t *size)
{
	struct scatterlist *s;
	unsigned int i;
	size_t total = 0;

	if (!ops || !ops->map_pages)
		return -EINVAL;

	for_each_sg(sg, s, nents, i) {
		phys_addr_t paddr = sg_phys(s);
		size_t len = s->length;
		size_t pgsize = PAGE_SIZE;
		size_t pgcount = len / pgsize;
		size_t mapped;
		int ret;

		while (pgcount > 0) {
			mapped = 0;
			ret = ops->map_pages(ops, iova, paddr, pgsize, pgcount, prot, gfp, &mapped);
			if (ret) {
				if (size)
					*size = total;
				return ret;
			}
			iova += mapped;
			paddr += mapped;
			total += mapped;
			pgcount -= mapped / pgsize;
		}
	}
	if (size)
		*size = total;
	return 0;
}

size_t qcom_arm_lpae_unmap_pages(struct io_pgtable_ops *ops, unsigned long iova,
				 size_t pgsize, size_t pgcount,
				 struct iommu_iotlb_gather *gather)
{
	if (!ops || !ops->unmap_pages)
		return 0;
	return ops->unmap_pages(ops, iova, pgsize, pgcount, gather);
}

int msm_adreno_tz_set_dcvs_boost(struct devfreq *df, u32 boost) { return 0; }
int mem_buf_dma_buf_copy_vmperm(struct dma_buf *dmabuf, int **vmids, int **perms, int *nr_acl_entries) { return -EOPNOTSUPP; }
int mem_buf_dma_buf_exclusive_owner(struct dma_buf *dmabuf) { return 1; }
void qcom_clk_dump(struct clk *clk, void *regulator, bool calltrace) {}
int rproc_set_state(struct rproc *rproc, bool state) { return 0; }

uint32_t socinfo_get_feature_code(void) { return 0; }
uint32_t socinfo_get_pcode(void) { return 0; }
int socinfo_get_partinfo_chip_id(unsigned int part, unsigned int *chip_id) { return -EOPNOTSUPP; }
const char *socinfo_get_partinfo_part_name(unsigned int part) { return "SM8475"; }
int socinfo_get_partinfo_vulkan_id(unsigned int part, unsigned int *vulkan_id) { return -EOPNOTSUPP; }
