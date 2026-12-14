// SPDX-License-Identifier: GPL-2.0-only
#include <linux/kobject.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/remoteproc.h>
#include <linux/slab.h>
#include <linux/sysfs.h>

struct cape_dsp_loader {
	struct kobject kobj;
	struct mutex lock;
	struct rproc *running;
	phandle target;
};

static ssize_t boot_store(struct kobject *kobj, struct kobj_attribute *attr,
			  const char *buf, size_t count)
{
	struct cape_dsp_loader *loader =
		container_of(kobj, struct cape_dsp_loader, kobj);
	struct rproc *rproc;
	unsigned int command;
	int ret = 0;

	ret = kstrtouint(buf, 0, &command);
	if (ret)
		return ret;
	if (command > 1)
		return -EINVAL;

	mutex_lock(&loader->lock);
	if (command && !loader->running) {
		rproc = rproc_get_by_phandle(loader->target);
		if (!rproc) {
			ret = -ENODEV;
		} else {
			ret = rproc_boot(rproc);
			if (ret)
				rproc_put(rproc);
			else
				loader->running = rproc;
		}
	} else if (!command && loader->running) {
		ret = rproc_shutdown(loader->running);
		if (!ret) {
			rproc_put(loader->running);
			loader->running = NULL;
		}
	}
	mutex_unlock(&loader->lock);

	return ret ? ret : count;
}

static ssize_t boot_show(struct kobject *kobj, struct kobj_attribute *attr,
			 char *buf)
{
	struct cape_dsp_loader *loader =
		container_of(kobj, struct cape_dsp_loader, kobj);
	bool running;

	mutex_lock(&loader->lock);
	running = loader->running != NULL;
	mutex_unlock(&loader->lock);
	return sysfs_emit(buf, "%u\n", running);
}

static struct kobj_attribute boot_attr =
	__ATTR(boot, 0644, boot_show, boot_store);

static struct attribute *cape_dsp_attrs[] = {
	&boot_attr.attr,
	NULL,
};
ATTRIBUTE_GROUPS(cape_dsp);

static void cape_dsp_release(struct kobject *kobj)
{
	kfree(container_of(kobj, struct cape_dsp_loader, kobj));
}

static const struct kobj_type cape_dsp_ktype = {
	.release = cape_dsp_release,
	.sysfs_ops = &kobj_sysfs_ops,
	.default_groups = cape_dsp_groups,
};

static int cape_dsp_probe(struct platform_device *pdev)
{
	const char *name = of_device_get_match_data(&pdev->dev);
	struct cape_dsp_loader *loader;
	struct device_node *target;
	struct rproc *rproc;
	phandle handle;
	int ret;

	if (!name)
		return -ENODEV;
	target = of_parse_phandle(pdev->dev.of_node, "qcom,rproc-handle", 0);
	if (!target)
		return -EINVAL;
	if (!of_device_is_available(target)) {
		of_node_put(target);
		return -ENODEV;
	}
	handle = target->phandle;
	of_node_put(target);

	rproc = rproc_get_by_phandle(handle);
	if (!rproc)
		return dev_err_probe(&pdev->dev, -EPROBE_DEFER,
				     "waiting for remoteproc\n");
	rproc_put(rproc);

	loader = kzalloc(sizeof(*loader), GFP_KERNEL);
	if (!loader)
		return -ENOMEM;
	mutex_init(&loader->lock);
	loader->target = handle;
	ret = kobject_init_and_add(&loader->kobj, &cape_dsp_ktype, kernel_kobj,
				   "%s", name);
	if (ret) {
		kobject_put(&loader->kobj);
		return ret;
	}
	platform_set_drvdata(pdev, loader);
	return 0;
}

static void cape_dsp_remove(struct platform_device *pdev)
{
	struct cape_dsp_loader *loader = platform_get_drvdata(pdev);
	int ret;

	kobject_del(&loader->kobj);
	if (loader->running) {
		ret = rproc_shutdown(loader->running);
		if (ret)
			dev_warn(&pdev->dev, "remoteproc shutdown failed: %d\n",
				 ret);
		rproc_put(loader->running);
	}
	kobject_put(&loader->kobj);
}

static const struct of_device_id cape_dsp_match[] = {
	{ .compatible = "qcom,adsp-loader", .data = "boot_adsp" },
	{ .compatible = "qcom,cdsp-loader", .data = "boot_cdsp" },
	{ .compatible = "qcom,slpi-loader", .data = "boot_slpi" },
	{}
};
MODULE_DEVICE_TABLE(of, cape_dsp_match);

static struct platform_driver cape_dsp_driver = {
	.probe = cape_dsp_probe,
	.remove = cape_dsp_remove,
	.driver = {
		.name = "cape-dsp-loader",
		.of_match_table = cape_dsp_match,
		.suppress_bind_attrs = true,
	},
};
module_platform_driver(cape_dsp_driver);

MODULE_DESCRIPTION("Cape vendor init remote processor controls");
MODULE_LICENSE("GPL");
