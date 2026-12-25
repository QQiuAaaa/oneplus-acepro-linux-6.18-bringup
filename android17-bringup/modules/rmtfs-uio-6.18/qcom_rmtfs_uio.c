// SPDX-License-Identifier: GPL-2.0-only
/*
 * Qualcomm RMTFS Shared Memory UIO bridge for Linux 6.18 + Android rmt_storage.
 */

#include <linux/err.h>
#include <linux/firmware/qcom/qcom_scm.h>
#include <linux/kernel.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/uio_driver.h>

#define NUM_MAX_VMIDS 2

struct qcom_rmtfs_uio {
	struct uio_info uinfo;
	phys_addr_t addr;
	phys_addr_t size;
	u64 perms;
};

static int qcom_rmtfs_uio_mmap(struct uio_info *info, struct vm_area_struct *vma)
{
	struct qcom_rmtfs_uio *ctx = info->priv;
	unsigned long size = vma->vm_end - vma->vm_start;

	if (size > ctx->size)
		return -EINVAL;

	vma->vm_page_prot = pgprot_writecombine(vma->vm_page_prot);
	return remap_pfn_range(vma, vma->vm_start,
			       ctx->addr >> PAGE_SHIFT,
			       size, vma->vm_page_prot);
}

static int qcom_rmtfs_uio_probe(struct platform_device *pdev)
{
	struct device_node *node = pdev->dev.of_node;
	struct qcom_scm_vmperm perms[NUM_MAX_VMIDS + 1];
	struct reserved_mem *rmem;
	struct qcom_rmtfs_uio *ctx;
	u32 vmid[NUM_MAX_VMIDS];
	int num_vmids, ret, i;

	rmem = of_reserved_mem_lookup(node);
	if (!rmem) {
		dev_err(&pdev->dev, "failed to lookup reserved-memory\n");
		return -EINVAL;
	}

	ctx = devm_kzalloc(&pdev->dev, sizeof(*ctx), GFP_KERNEL);
	if (!ctx)
		return -ENOMEM;

	ctx->addr = rmem->base;
	ctx->size = rmem->size;

	if (of_property_read_bool(node, "qcom,use-guard-pages")) {
		ctx->addr += SZ_4K;
		ctx->size -= 2 * SZ_4K;
	}

	num_vmids = of_property_count_u32_elems(node, "qcom,vmid");
	if (num_vmids == -EINVAL) {
		num_vmids = 0;
	} else if (num_vmids < 0) {
		return num_vmids;
	} else if (num_vmids > NUM_MAX_VMIDS) {
		num_vmids = NUM_MAX_VMIDS;
	}

	if (num_vmids > 0) {
		ret = of_property_read_u32_array(node, "qcom,vmid", vmid, num_vmids);
		if (ret < 0)
			return ret;

		if (!qcom_scm_is_available())
			return -EPROBE_DEFER;

		perms[0].vmid = QCOM_SCM_VMID_HLOS;
		perms[0].perm = QCOM_SCM_PERM_RW;
		for (i = 0; i < num_vmids; i++) {
			perms[i + 1].vmid = vmid[i];
			perms[i + 1].perm = QCOM_SCM_PERM_RW;
		}

		ctx->perms = BIT(QCOM_SCM_VMID_HLOS);
		ret = qcom_scm_assign_mem(ctx->addr, ctx->size,
					  &ctx->perms, perms, num_vmids + 1);
		if (ret < 0) {
			dev_err(&pdev->dev, "qcom_scm_assign_mem failed: %d\n", ret);
			return ret;
		}
	}

	ctx->uinfo.name = "rmtfs";
	ctx->uinfo.version = "1.0";
	ctx->uinfo.irq = UIO_IRQ_NONE;
	ctx->uinfo.priv = ctx;
	ctx->uinfo.mmap = qcom_rmtfs_uio_mmap;
	ctx->uinfo.mem[0].name = "rmtfs";
	ctx->uinfo.mem[0].addr = ctx->addr;
	ctx->uinfo.mem[0].size = ctx->size;
	ctx->uinfo.mem[0].memtype = UIO_MEM_PHYS;

	ret = uio_register_device(&pdev->dev, &ctx->uinfo);
	if (ret) {
		dev_err(&pdev->dev, "uio_register_device failed: %d\n", ret);
		goto err_unassign;
	}

	platform_set_drvdata(pdev, ctx);
	dev_info(&pdev->dev, "registered UIO rmtfs v1.0 region %pa size 0x%zx\n",
		 &ctx->addr, (size_t)ctx->size);
	return 0;

err_unassign:
	if (ctx->perms) {
		struct qcom_scm_vmperm hlos = {
			.vmid = QCOM_SCM_VMID_HLOS,
			.perm = QCOM_SCM_PERM_RW,
		};
		qcom_scm_assign_mem(ctx->addr, ctx->size, &ctx->perms, &hlos, 1);
	}
	return ret;
}

static void qcom_rmtfs_uio_remove(struct platform_device *pdev)
{
	struct qcom_rmtfs_uio *ctx = platform_get_drvdata(pdev);

	uio_unregister_device(&ctx->uinfo);
	if (ctx->perms) {
		struct qcom_scm_vmperm hlos = {
			.vmid = QCOM_SCM_VMID_HLOS,
			.perm = QCOM_SCM_PERM_RW,
		};
		qcom_scm_assign_mem(ctx->addr, ctx->size, &ctx->perms, &hlos, 1);
	}
}

static const struct of_device_id qcom_rmtfs_uio_of_match[] = {
	{ .compatible = "qcom,rmtfs-mem" },
	{}
};
MODULE_DEVICE_TABLE(of, qcom_rmtfs_uio_of_match);

static struct platform_driver qcom_rmtfs_uio_driver = {
	.probe = qcom_rmtfs_uio_probe,
	.remove = qcom_rmtfs_uio_remove,
	.driver = {
		.name = "qcom_rmtfs_uio",
		.of_match_table = qcom_rmtfs_uio_of_match,
	},
};
module_platform_driver(qcom_rmtfs_uio_driver);

MODULE_DESCRIPTION("Qualcomm RMTFS Shared Memory UIO Driver for 6.18");
MODULE_LICENSE("GPL");
