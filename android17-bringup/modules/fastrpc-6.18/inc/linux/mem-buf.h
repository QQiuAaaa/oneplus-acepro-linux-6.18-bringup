#ifndef _COMPAT_MEM_BUF_H
#define _COMPAT_MEM_BUF_H
#include <linux/types.h>
#include <linux/dma-buf.h>
struct mem_buf_lend_kernel_arg { int *vmids; int *perms; size_t nr_acl_entries; u32 flags; u32 memparcel_hdl; };
static inline bool mem_buf_dma_buf_exclusive_owner(struct dma_buf *dmabuf) { return true; }
static inline int mem_buf_dma_buf_copy_vmperm(struct dma_buf *dmabuf, int **vmids, int **perms, int *nr_acl_entries) { return -EOPNOTSUPP; }
static inline int mem_buf_dma_buf_get_memparcel_hdl(struct dma_buf *dmabuf, u32 *memparcel_hdl) { return -EOPNOTSUPP; }
#endif
