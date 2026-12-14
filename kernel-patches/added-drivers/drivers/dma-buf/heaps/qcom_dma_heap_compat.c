// SPDX-License-Identifier: GPL-2.0-only
/*
 * Qualcomm vendor DMA-BUF heap compatibility layer for upstream 6.18 ACK.
 *
 * Android Qualcomm HALs (Gralloc, SurfaceFlinger, Codec2, Camera, Audio,
 * QSEECOM) open vendor-named nodes under /dev/dma_heap/qcom,* that do not
 * exist in upstream ACK.  This module registers those non-secure heap names
 * and delegates allocations cleanly to upstream 6.18's built-in "system",
 * "system-uncached", and "default_cma_region" heaps (with automatic fallback
 * if a CMA pool is absent or exhausted).
 */

#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <linux/err.h>
#include <linux/init.h>
#include <linux/module.h>
#include <linux/printk.h>
#include <linux/slab.h>

struct qcom_compat_heap_desc {
	const char *name;
	const char *primary;
	const char *fallback;
};

struct qcom_compat_heap {
	const struct qcom_compat_heap_desc *desc;
	struct dma_heap *primary;
	struct dma_heap *fallback;
	struct dma_heap *self;
};

static const struct qcom_compat_heap_desc qcom_compat_heaps[] = {
	/* System-backed heaps */
	{ "qcom,system",          "system",             NULL },
	{ "qcom,system-uncached", "system-uncached",    "system" },
	{ "qcom,system-movable",  "system",             NULL },
	{ "qcom,ubwcp",           "system",             NULL },

	/* CMA-backed non-secure heaps (from cape-dma-heaps.dtsi) */
	{ "qcom,display",         "default_cma_region", "system" },
	{ "qcom,demura",          "default_cma_region", "system" },
	{ "qcom,user-contig",     "default_cma_region", "system" },
	{ "qcom,adsp",            "default_cma_region", "system" },
	{ "qcom,sp-hlos",         "default_cma_region", "system" },
	{ "qcom,qseecom",         "qseecom_region",     "default_cma_region" },
	{ "qcom,qseecom-ta",      "qseecom_ta_region",  "default_cma_region" },
	{ "qcom,audio-ml",        "default_cma_region", "system" },
};

static struct dma_buf *qcom_compat_allocate(struct dma_heap *heap,
					    unsigned long len,
					    u32 fd_flags,
					    u64 heap_flags)
{
	struct qcom_compat_heap *qheap = dma_heap_get_drvdata(heap);
	struct dma_buf *dmabuf = ERR_PTR(-ENODEV);

	if (qheap->primary) {
		dmabuf = dma_heap_buffer_alloc(qheap->primary, len, fd_flags, heap_flags);
		if (!IS_ERR(dmabuf))
			return dmabuf;
	}

	if (qheap->fallback)
		dmabuf = dma_heap_buffer_alloc(qheap->fallback, len, fd_flags, heap_flags);

	return dmabuf;
}

static const struct dma_heap_ops qcom_compat_heap_ops = {
	.allocate = qcom_compat_allocate,
};

static int __init qcom_dma_heap_compat_init(void)
{
	int i, registered = 0;

	for (i = 0; i < ARRAY_SIZE(qcom_compat_heaps); i++) {
		const struct qcom_compat_heap_desc *d = &qcom_compat_heaps[i];
		struct dma_heap_export_info exp_info;
		struct qcom_compat_heap *qheap;
		struct dma_heap *existing;

		existing = dma_heap_find(d->name);
		if (existing) {
			dma_heap_put(existing);
			continue;
		}

		qheap = kzalloc(sizeof(*qheap), GFP_KERNEL);
		if (!qheap)
			return -ENOMEM;

		qheap->desc = d;
		if (d->primary)
			qheap->primary = dma_heap_find(d->primary);
		if (d->fallback)
			qheap->fallback = dma_heap_find(d->fallback);

		if (!qheap->primary && !qheap->fallback) {
			pr_warn("qcom_dma_heap_compat: no backing heap for %s\n", d->name);
			kfree(qheap);
			continue;
		}

		exp_info.name = d->name;
		exp_info.ops = &qcom_compat_heap_ops;
		exp_info.priv = qheap;

		qheap->self = dma_heap_add(&exp_info);
		if (IS_ERR(qheap->self)) {
			pr_warn("qcom_dma_heap_compat: failed to add %s: %pe\n",
				d->name, qheap->self);
			if (qheap->primary)
				dma_heap_put(qheap->primary);
			if (qheap->fallback)
				dma_heap_put(qheap->fallback);
			kfree(qheap);
			continue;
		}

		registered++;
	}

	pr_info("qcom_dma_heap_compat: registered %d/%zu vendor dma-buf heaps\n",
		registered, ARRAY_SIZE(qcom_compat_heaps));
	return 0;
}
module_init(qcom_dma_heap_compat_init);

MODULE_DESCRIPTION("Qualcomm vendor DMA-BUF heap compatibility layer for 6.18 ACK");
MODULE_LICENSE("GPL");
MODULE_IMPORT_NS("DMA_BUF_HEAP");
