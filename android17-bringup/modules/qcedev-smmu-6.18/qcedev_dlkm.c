// SPDX-License-Identifier: GPL-2.0-only
/*
 * Minimal /dev/qce SMMU DMA-BUF mapper for Qualcomm Widevine OEMCrypto L1.
 * Binds to 1dfa000.crypto (qcom,sm8450-qce) and services QCEDEV_IOCTL_MAP_BUF_REQ
 * and QCEDEV_IOCTL_UNMAP_BUF_REQ using standard Linux DMA-BUF + IOMMU APIs.
 */

#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/of.h>
#include <linux/miscdevice.h>
#include <linux/fs.h>
#include <linux/uaccess.h>
#include <linux/slab.h>
#include <linux/mutex.h>
#include <linux/list.h>
#include <linux/dma-buf.h>
#include <linux/dma-mapping.h>
#include <linux/scatterlist.h>

#define QCEDEV_MAX_BUFFERS 16

struct qcedev_map_buf_req {
	int32_t  fd[QCEDEV_MAX_BUFFERS];
	uint32_t num_fds;
	uint32_t fd_size[QCEDEV_MAX_BUFFERS];
	uint32_t fd_offset[QCEDEV_MAX_BUFFERS];
	uint64_t buf_vaddr[QCEDEV_MAX_BUFFERS];
};

struct qcedev_unmap_buf_req {
	int32_t  fd[QCEDEV_MAX_BUFFERS];
	uint32_t num_fds;
};

#define QCEDEV_IOC_MAGIC 0x87
#define QCEDEV_IOCTL_MAP_BUF_REQ \
	_IOWR(QCEDEV_IOC_MAGIC, 10, struct qcedev_map_buf_req)
#define QCEDEV_IOCTL_UNMAP_BUF_REQ \
	_IOWR(QCEDEV_IOC_MAGIC, 11, struct qcedev_unmap_buf_req)

struct qce_buf_entry {
	struct list_head list;
	int32_t fd;
	struct dma_buf *dmabuf;
	struct dma_buf_attachment *attach;
	struct sg_table *sgt;
	dma_addr_t dma_addr;
	unsigned int refcnt;
};

struct qce_fh {
	struct mutex lock;
	struct list_head bufs;
};

static struct device *g_qce_dev;

static void qce_free_entry(struct qce_buf_entry *e)
{
	if (e->sgt)
		dma_buf_unmap_attachment_unlocked(e->attach, e->sgt, DMA_BIDIRECTIONAL);
	if (e->attach)
		dma_buf_detach(e->dmabuf, e->attach);
	if (e->dmabuf)
		dma_buf_put(e->dmabuf);
	kfree(e);
}

static int qce_open(struct inode *inode, struct file *filp)
{
	struct qce_fh *fh = kzalloc(sizeof(*fh), GFP_KERNEL);
	if (!fh)
		return -ENOMEM;
	mutex_init(&fh->lock);
	INIT_LIST_HEAD(&fh->bufs);
	filp->private_data = fh;
	return 0;
}

static int qce_release(struct inode *inode, struct file *filp)
{
	struct qce_fh *fh = filp->private_data;
	struct qce_buf_entry *e, *tmp;

	if (!fh)
		return 0;
	mutex_lock(&fh->lock);
	list_for_each_entry_safe(e, tmp, &fh->bufs, list) {
		list_del(&e->list);
		qce_free_entry(e);
	}
	mutex_unlock(&fh->lock);
	kfree(fh);
	return 0;
}

static int qce_map_one(struct qce_fh *fh, int32_t fd, uint32_t offset, uint64_t *vaddr_out)
{
	struct qce_buf_entry *e;
	struct dma_buf *dmabuf;
	struct dma_buf_attachment *attach;
	struct sg_table *sgt;
	int ret;

	if (!g_qce_dev)
		return -ENODEV;

	dmabuf = dma_buf_get(fd);
	if (IS_ERR(dmabuf))
		return PTR_ERR(dmabuf);

	/* Check if already mapped for this file handle (same dma_buf object) */
	list_for_each_entry(e, &fh->bufs, list) {
		if (e->dmabuf == dmabuf && e->fd == fd) {
			e->refcnt++;
			*vaddr_out = (uint64_t)e->dma_addr + offset;
			dma_buf_put(dmabuf);
			return 0;
		}
	}

	attach = dma_buf_attach(dmabuf, g_qce_dev);
	if (IS_ERR(attach)) {
		ret = PTR_ERR(attach);
		dma_buf_put(dmabuf);
		return ret;
	}

	sgt = dma_buf_map_attachment_unlocked(attach, DMA_BIDIRECTIONAL);
	if (IS_ERR(sgt)) {
		ret = PTR_ERR(sgt);
		dma_buf_detach(dmabuf, attach);
		dma_buf_put(dmabuf);
		return ret;
	}

	e = kzalloc(sizeof(*e), GFP_KERNEL);
	if (!e) {
		dma_buf_unmap_attachment_unlocked(attach, sgt, DMA_BIDIRECTIONAL);
		dma_buf_detach(dmabuf, attach);
		dma_buf_put(dmabuf);
		return -ENOMEM;
	}

	e->fd = fd;
	e->dmabuf = dmabuf;
	e->attach = attach;
	e->sgt = sgt;
	e->dma_addr = sg_dma_address(sgt->sgl);
	e->refcnt = 1;
	list_add_tail(&e->list, &fh->bufs);

	*vaddr_out = (uint64_t)e->dma_addr + offset;
	return 0;
}

static int qce_unmap_one(struct qce_fh *fh, int32_t fd)
{
	struct qce_buf_entry *e, *tmp;

	list_for_each_entry_safe(e, tmp, &fh->bufs, list) {
		if (e->fd == fd) {
			if (--e->refcnt == 0) {
				list_del(&e->list);
				qce_free_entry(e);
			}
			return 0;
		}
	}
	return -ENOENT;
}

static long qce_ioctl(struct file *filp, unsigned int cmd, unsigned long arg)
{
	struct qce_fh *fh = filp->private_data;
	int ret = 0;
	uint32_t i;

	switch (cmd) {
	case QCEDEV_IOCTL_MAP_BUF_REQ: {
		struct qcedev_map_buf_req req;
		if (copy_from_user(&req, (void __user *)arg, sizeof(req)))
			return -EFAULT;
		if (req.num_fds == 0 || req.num_fds > QCEDEV_MAX_BUFFERS)
			return -EINVAL;
		mutex_lock(&fh->lock);
		for (i = 0; i < req.num_fds; i++) {
			ret = qce_map_one(fh, req.fd[i], req.fd_offset[i], &req.buf_vaddr[i]);
			if (ret) {
				while (i > 0)
					qce_unmap_one(fh, req.fd[--i]);
				mutex_unlock(&fh->lock);
				return ret;
			}
		}
		mutex_unlock(&fh->lock);
		if (copy_to_user((void __user *)arg, &req, sizeof(req)))
			return -EFAULT;
		return 0;
	}
	case QCEDEV_IOCTL_UNMAP_BUF_REQ: {
		struct qcedev_unmap_buf_req req;
		if (copy_from_user(&req, (void __user *)arg, sizeof(req)))
			return -EFAULT;
		if (req.num_fds == 0 || req.num_fds > QCEDEV_MAX_BUFFERS)
			return -EINVAL;
		mutex_lock(&fh->lock);
		for (i = 0; i < req.num_fds; i++)
			qce_unmap_one(fh, req.fd[i]);
		mutex_unlock(&fh->lock);
		return 0;
	}
	default:
		pr_warn_ratelimited("qcedev: unsupported ioctl 0x%x\n", cmd);
		return -ENOTTY;
	}
}

static const struct file_operations qce_fops = {
	.owner          = THIS_MODULE,
	.open           = qce_open,
	.release        = qce_release,
	.unlocked_ioctl = qce_ioctl,
	.compat_ioctl   = qce_ioctl,
};

static struct miscdevice qce_miscdev = {
	.minor = MISC_DYNAMIC_MINOR,
	.name  = "qce",
	.fops  = &qce_fops,
};

static int qcedev_probe(struct platform_device *pdev)
{
	int ret;

	ret = dma_set_mask_and_coherent(&pdev->dev, DMA_BIT_MASK(64));
	if (ret)
		dev_warn(&pdev->dev, "dma_set_mask_and_coherent(64) failed: %d\n", ret);

	g_qce_dev = &pdev->dev;
	ret = misc_register(&qce_miscdev);
	if (ret) {
		dev_err(&pdev->dev, "misc_register(/dev/qce) failed: %d\n", ret);
		g_qce_dev = NULL;
		return ret;
	}
	dev_info(&pdev->dev, "qcedev /dev/qce registered (MAP=0x%lx UNMAP=0x%lx)\n",
		 (unsigned long)QCEDEV_IOCTL_MAP_BUF_REQ,
		 (unsigned long)QCEDEV_IOCTL_UNMAP_BUF_REQ);
	return 0;
}

static void qcedev_remove(struct platform_device *pdev)
{
	misc_deregister(&qce_miscdev);
	g_qce_dev = NULL;
}

static const struct of_device_id qcedev_of_match[] = {
	{ .compatible = "qcom,sm8450-qce" },
	{ .compatible = "qcom,qcedev" },
	{ }
};
MODULE_DEVICE_TABLE(of, qcedev_of_match);

static struct platform_driver qcedev_driver = {
	.probe  = qcedev_probe,
	.remove = qcedev_remove,
	.driver = {
		.name           = "qcedev",
		.of_match_table = qcedev_of_match,
	},
};

module_platform_driver(qcedev_driver);
MODULE_IMPORT_NS("DMA_BUF");
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Qualcomm /dev/qce SMMU DMA-BUF mapper for OEMCrypto L1");
