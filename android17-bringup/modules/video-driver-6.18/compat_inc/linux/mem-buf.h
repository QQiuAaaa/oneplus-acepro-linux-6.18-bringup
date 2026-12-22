#ifndef _COMPAT_MEM_BUF_H
#define _COMPAT_MEM_BUF_H
#include <linux/dma-buf.h>
struct mem_buf_lend_kernel_arg {
	unsigned int nr_acl_entries;
	int *vmids;
	int *perms;
	unsigned int flags;
	u64 memparcel_hdl;
};
static inline int mem_buf_dma_buf_get_vmperm(struct dma_buf *dmabuf, int **vmids, int **perms, int *nr_acl_entries)
{
	return -EOPNOTSUPP;
}
static inline int mem_buf_lend(struct dma_buf *dmabuf, struct mem_buf_lend_kernel_arg *arg)
{
	return -EOPNOTSUPP;
}
static inline int mem_buf_dma_buf_exclusive_owner(struct dma_buf *dmabuf) { return 1; }
#endif
