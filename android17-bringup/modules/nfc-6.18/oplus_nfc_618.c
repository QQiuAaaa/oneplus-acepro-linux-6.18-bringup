// SPDX-License-Identifier: GPL-2.0-only
/*
 * OnePlus Ace Pro (cape / ovaltine_21841) — NXP SN110T NFC NCI I2C Driver for Linux 6.18
 * Matches DT bindings in ovaltine-nfc-sn110t.dtsi:
 *   - compatible = "qcom,sn-nci"  (I2C @ 0x28 on i2c9 / qupv3_se9_i2c -> /dev/nq-nci)
 *   - compatible = "oplus-nfc-chipset" (-> /proc/oplus_nfc/chipset = "SN110T")
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/fs.h>
#include <linux/slab.h>
#include <linux/delay.h>
#include <linux/i2c.h>
#include <linux/irq.h>
#include <linux/interrupt.h>
#include <linux/gpio/consumer.h>
#include <linux/of.h>
#include <linux/of_device.h>
#include <linux/of_gpio.h>
#include <linux/platform_device.h>
#include <linux/miscdevice.h>
#include <linux/poll.h>
#include <linux/uaccess.h>
#include <linux/mutex.h>
#include <linux/spinlock.h>
#include <linux/regulator/consumer.h>
#include <linux/pinctrl/consumer.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>

#define NFC_DEV_NAME		"nq-nci"
#define MAX_BUFFER_SIZE		780
#define NCI_HEADER_LEN		3
#define WAKEUP_SRC_TIMEOUT	2000

/* Standard NXP / QTI SNxxx NCI ioctl ABI */
#define NFC_MAGIC		0xE9
#define NFC_SET_PWR		_IOW(NFC_MAGIC, 0x01, long)
#define ESE_SET_PWR		_IOW(NFC_MAGIC, 0x02, long)
#define ESE_GET_PWR		_IOR(NFC_MAGIC, 0x03, long)
#define NFC_GET_ESE_ACCESS	_IOW(NFC_MAGIC, 0x07, long)
#define NFC_SET_ESE_STATE	_IOW(NFC_MAGIC, 0x08, long)
#define NFC_GET_ESE_STATE	_IOR(NFC_MAGIC, 0x09, long)

enum nfc_pwr_mode {
	NFC_PWR_OFF = 0,
	NFC_PWR_ON = 1,
	NFC_PWR_FWDL = 2,
	NFC_PWR_VEN_RESET = 3,
	NFC_PWR_RESET_FWDL = 4,
};

struct sn_nci_dev {
	struct i2c_client	*client;
	struct miscdevice	miscdev;
	struct regulator	*vdd_1p8;
	struct pinctrl		*pinctrl;
	struct pinctrl_state	*pins_active;
	struct pinctrl_state	*pins_suspend;

	struct gpio_desc	*irq_gpiod;
	struct gpio_desc	*ven_gpiod;
	struct gpio_desc	*firm_gpiod;
	struct gpio_desc	*clkreq_gpiod;

	wait_queue_head_t	read_wq;
	struct mutex		read_mutex;
	struct mutex		dev_ref_mutex;
	spinlock_t		irq_enabled_lock;

	bool			irq_enabled;
	bool			irq_wake_up;
	int			dev_ref_count;
	unsigned long		ese_state;

	u8			*kbuf;
};

static void sn_nci_disable_irq(struct sn_nci_dev *nfc_dev)
{
	unsigned long flags;

	spin_lock_irqsave(&nfc_dev->irq_enabled_lock, flags);
	if (nfc_dev->irq_enabled) {
		disable_irq_nosync(nfc_dev->client->irq);
		nfc_dev->irq_enabled = false;
	}
	spin_unlock_irqrestore(&nfc_dev->irq_enabled_lock, flags);
}

static void sn_nci_enable_irq(struct sn_nci_dev *nfc_dev)
{
	unsigned long flags;

	spin_lock_irqsave(&nfc_dev->irq_enabled_lock, flags);
	if (!nfc_dev->irq_enabled) {
		nfc_dev->irq_enabled = true;
		enable_irq(nfc_dev->client->irq);
	}
	spin_unlock_irqrestore(&nfc_dev->irq_enabled_lock, flags);
}

static irqreturn_t sn_nci_irq_handler(int irq, void *dev_id)
{
	struct sn_nci_dev *nfc_dev = dev_id;

	if (device_may_wakeup(&nfc_dev->client->dev))
		pm_wakeup_event(&nfc_dev->client->dev, WAKEUP_SRC_TIMEOUT);

	sn_nci_disable_irq(nfc_dev);
	wake_up(&nfc_dev->read_wq);

	return IRQ_HANDLED;
}

static int sn_nci_set_pwr(struct sn_nci_dev *nfc_dev, unsigned long arg)
{
	if (!nfc_dev->ven_gpiod)
		return -ENODEV;

	switch (arg) {
	case NFC_PWR_OFF:
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 0);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 0);
		usleep_range(10000, 10500);
		break;
	case NFC_PWR_ON:
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 0);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 1);
		usleep_range(10000, 10500);
		break;
	case NFC_PWR_FWDL:
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 1);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 0);
		usleep_range(10000, 10500);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 1);
		usleep_range(10000, 10500);
		break;
	case NFC_PWR_VEN_RESET:
	case 5: /* MODE_POWER_RESET */
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 0);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 0);
		usleep_range(10000, 10500);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 1);
		usleep_range(10000, 10500);
		break;
	case 4: /* MODE_FW_DWND_HIGH */
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 1);
		usleep_range(10000, 10500);
		break;
	case 6: /* MODE_FW_GPIO_LOW */
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 0);
		usleep_range(10000, 10500);
		break;
	case 7: /* SN110T VEN_CFG / POWER_ON */
		if (nfc_dev->firm_gpiod)
			gpiod_set_value_cansleep(nfc_dev->firm_gpiod, 0);
		gpiod_set_value_cansleep(nfc_dev->ven_gpiod, 1);
		usleep_range(10000, 10500);
		break;
	default:
		dev_warn(&nfc_dev->client->dev, "sn_nci: unknown pwr arg=%lu\n", arg);
		return -EINVAL;
	}
	return 0;
}

static int sn_nci_open(struct inode *inode, struct file *filp)
{
	struct sn_nci_dev *nfc_dev = container_of(filp->private_data,
						  struct sn_nci_dev, miscdev);
	filp->private_data = nfc_dev;

	mutex_lock(&nfc_dev->dev_ref_mutex);
	if (nfc_dev->dev_ref_count == 0) {
		if (nfc_dev->pinctrl && nfc_dev->pins_active)
			pinctrl_select_state(nfc_dev->pinctrl, nfc_dev->pins_active);
		sn_nci_enable_irq(nfc_dev);
	}
	nfc_dev->dev_ref_count++;
	mutex_unlock(&nfc_dev->dev_ref_mutex);

	return 0;
}

static int sn_nci_release(struct inode *inode, struct file *filp)
{
	struct sn_nci_dev *nfc_dev = filp->private_data;

	mutex_lock(&nfc_dev->dev_ref_mutex);
	if (nfc_dev->dev_ref_count > 0)
		nfc_dev->dev_ref_count--;
	if (nfc_dev->dev_ref_count == 0) {
		sn_nci_disable_irq(nfc_dev);
		if (nfc_dev->pinctrl && nfc_dev->pins_suspend)
			pinctrl_select_state(nfc_dev->pinctrl, nfc_dev->pins_suspend);
	}
	mutex_unlock(&nfc_dev->dev_ref_mutex);

	return 0;
}

static ssize_t sn_nci_read(struct file *filp, char __user *buf,
			   size_t count, loff_t *offset)
{
	struct sn_nci_dev *nfc_dev = filp->private_data;
	int ret;
	size_t total_len;

	if (count > MAX_BUFFER_SIZE)
		count = MAX_BUFFER_SIZE;
	if (count == 0)
		return 0;

	mutex_lock(&nfc_dev->read_mutex);

	if (!gpiod_get_value_cansleep(nfc_dev->irq_gpiod)) {
		if (filp->f_flags & O_NONBLOCK) {
			ret = -EAGAIN;
			goto out;
		}
		sn_nci_enable_irq(nfc_dev);
		ret = wait_event_interruptible(nfc_dev->read_wq,
			!nfc_dev->irq_enabled ||
			gpiod_get_value_cansleep(nfc_dev->irq_gpiod));
		if (ret) {
			sn_nci_disable_irq(nfc_dev);
			goto out;
		}
	}

	ret = i2c_master_recv(nfc_dev->client, nfc_dev->kbuf, count);
	if (ret < 0)
		goto out;
	total_len = ret;

	if (copy_to_user(buf, nfc_dev->kbuf, total_len)) {
		ret = -EFAULT;
		goto out;
	}
	ret = total_len;

out:
	mutex_unlock(&nfc_dev->read_mutex);
	return ret;
}

static ssize_t sn_nci_write(struct file *filp, const char __user *buf,
			    size_t count, loff_t *offset)
{
	struct sn_nci_dev *nfc_dev = filp->private_data;
	int ret, retries = 3;

	if (count > MAX_BUFFER_SIZE)
		count = MAX_BUFFER_SIZE;

	mutex_lock(&nfc_dev->read_mutex);
	if (copy_from_user(nfc_dev->kbuf, buf, count)) {
		mutex_unlock(&nfc_dev->read_mutex);
		return -EFAULT;
	}

	do {
		ret = i2c_master_send(nfc_dev->client, nfc_dev->kbuf, count);
		if (ret == (int)count)
			break;
		usleep_range(1000, 1500);
	} while (--retries > 0);

	mutex_unlock(&nfc_dev->read_mutex);
	return (ret == (int)count) ? count : (ret < 0 ? ret : -EIO);
}

static __poll_t sn_nci_poll(struct file *filp, poll_table *wait)
{
	struct sn_nci_dev *nfc_dev = filp->private_data;
	__poll_t mask = 0;

	poll_wait(filp, &nfc_dev->read_wq, wait);
	if (gpiod_get_value_cansleep(nfc_dev->irq_gpiod))
		mask |= EPOLLIN | EPOLLRDNORM;
	else
		sn_nci_enable_irq(nfc_dev);

	return mask;
}

static long sn_nci_ioctl(struct file *filp, unsigned int cmd, unsigned long arg)
{
	struct sn_nci_dev *nfc_dev = filp->private_data;

	if (_IOC_TYPE(cmd) != NFC_MAGIC) {
		dev_warn(&nfc_dev->client->dev, "sn_nci: unhandled ioctl 0x%x arg=%lu\n", cmd, arg);
		return -ENOTTY;
	}

	switch (_IOC_NR(cmd)) {
	case 0x01:
		return sn_nci_set_pwr(nfc_dev, arg);
	case 0x02:
	case 0x08:
		nfc_dev->ese_state = arg;
		return 0;
	case 0x03:
	case 0x09:
		return nfc_dev->ese_state;
	case 0x04:
	case 0x05:
	case 0x06:
	case 0x07:
		return 0;
	default:
		dev_warn(&nfc_dev->client->dev, "sn_nci: unhandled NFC_MAGIC ioctl 0x%x nr=0x%x arg=%lu\n", cmd, _IOC_NR(cmd), arg);
		return -ENOTTY;
	}
}

static const struct file_operations sn_nci_fops = {
	.owner		= THIS_MODULE,
	.llseek		= noop_llseek,
	.read		= sn_nci_read,
	.write		= sn_nci_write,
	.poll		= sn_nci_poll,
	.open		= sn_nci_open,
	.release	= sn_nci_release,
	.unlocked_ioctl	= sn_nci_ioctl,
	.compat_ioctl	= sn_nci_ioctl,
};

static int sn_nci_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct sn_nci_dev *nfc_dev;
	u32 vdd_uv[2];
	int ret;

	if (!i2c_check_functionality(client->adapter, I2C_FUNC_I2C))
		return -ENODEV;

	nfc_dev = devm_kzalloc(dev, sizeof(*nfc_dev), GFP_KERNEL);
	if (!nfc_dev)
		return -ENOMEM;

	nfc_dev->kbuf = devm_kzalloc(dev, MAX_BUFFER_SIZE, GFP_KERNEL);
	if (!nfc_dev->kbuf)
		return -ENOMEM;

	nfc_dev->client = client;
	i2c_set_clientdata(client, nfc_dev);

	nfc_dev->vdd_1p8 = devm_regulator_get_optional(dev, "qcom,sn-vdd-1p8");
	if (!IS_ERR(nfc_dev->vdd_1p8)) {
		if (!of_property_read_u32_array(dev->of_node, "qcom,sn-vdd-1p8-voltage", vdd_uv, 2))
			regulator_set_voltage(nfc_dev->vdd_1p8, vdd_uv[0], vdd_uv[1]);
		ret = regulator_enable(nfc_dev->vdd_1p8);
		if (ret) {
			dev_err(dev, "sn_nci: vdd-1p8 enable failed: %d\n", ret);
			return ret;
		}
	} else {
		nfc_dev->vdd_1p8 = NULL;
	}

	nfc_dev->pinctrl = devm_pinctrl_get(dev);
	if (!IS_ERR(nfc_dev->pinctrl)) {
		nfc_dev->pins_active = pinctrl_lookup_state(nfc_dev->pinctrl, "nfc_active");
		if (IS_ERR(nfc_dev->pins_active))
			nfc_dev->pins_active = NULL;
		nfc_dev->pins_suspend = pinctrl_lookup_state(nfc_dev->pinctrl, "nfc_suspend");
		if (IS_ERR(nfc_dev->pins_suspend))
			nfc_dev->pins_suspend = NULL;
		if (nfc_dev->pins_active)
			pinctrl_select_state(nfc_dev->pinctrl, nfc_dev->pins_active);
	} else {
		nfc_dev->pinctrl = NULL;
	}

	nfc_dev->irq_gpiod = devm_gpiod_get(dev, "qcom,sn-irq", GPIOD_IN);
	if (IS_ERR(nfc_dev->irq_gpiod))
		return dev_err_probe(dev, PTR_ERR(nfc_dev->irq_gpiod), "failed to get qcom,sn-irq\n");

	nfc_dev->ven_gpiod = devm_gpiod_get(dev, "qcom,sn-ven", GPIOD_OUT_LOW);
	if (IS_ERR(nfc_dev->ven_gpiod))
		return dev_err_probe(dev, PTR_ERR(nfc_dev->ven_gpiod), "failed to get qcom,sn-ven\n");

	nfc_dev->firm_gpiod = devm_gpiod_get_optional(dev, "qcom,sn-firm", GPIOD_OUT_LOW);
	if (IS_ERR(nfc_dev->firm_gpiod))
		nfc_dev->firm_gpiod = NULL;

	nfc_dev->clkreq_gpiod = devm_gpiod_get_optional(dev, "qcom,sn-clkreq", GPIOD_IN);
	if (IS_ERR(nfc_dev->clkreq_gpiod))
		nfc_dev->clkreq_gpiod = NULL;

	init_waitqueue_head(&nfc_dev->read_wq);
	mutex_init(&nfc_dev->read_mutex);
	mutex_init(&nfc_dev->dev_ref_mutex);
	spin_lock_init(&nfc_dev->irq_enabled_lock);

	if (client->irq <= 0)
		client->irq = gpiod_to_irq(nfc_dev->irq_gpiod);

	nfc_dev->irq_enabled = true;
	ret = devm_request_irq(dev, client->irq, sn_nci_irq_handler,
			       IRQF_TRIGGER_HIGH, NFC_DEV_NAME, nfc_dev);
	if (ret) {
		dev_err(dev, "sn_nci: request_irq(%d) failed: %d\n", client->irq, ret);
		goto err_reg;
	}
	sn_nci_disable_irq(nfc_dev);

	nfc_dev->miscdev.minor = MISC_DYNAMIC_MINOR;
	nfc_dev->miscdev.name = NFC_DEV_NAME;
	nfc_dev->miscdev.fops = &sn_nci_fops;
	ret = misc_register(&nfc_dev->miscdev);
	if (ret) {
		dev_err(dev, "sn_nci: misc_register failed: %d\n", ret);
		goto err_reg;
	}

	device_init_wakeup(dev, true);
	dev_info(dev, "sn_nci: SN110T NFC probed at 0x%02x (irq=%d) -> /dev/%s\n",
		 client->addr, client->irq, NFC_DEV_NAME);
	return 0;

err_reg:
	if (nfc_dev->vdd_1p8)
		regulator_disable(nfc_dev->vdd_1p8);
	return ret;
}

static void sn_nci_remove(struct i2c_client *client)
{
	struct sn_nci_dev *nfc_dev = i2c_get_clientdata(client);

	device_init_wakeup(&client->dev, false);
	sn_nci_disable_irq(nfc_dev);
	misc_deregister(&nfc_dev->miscdev);
	if (nfc_dev->vdd_1p8)
		regulator_disable(nfc_dev->vdd_1p8);
}

static int sn_nci_suspend(struct device *dev)
{
	struct sn_nci_dev *nfc_dev = dev_get_drvdata(dev);

	if (device_may_wakeup(dev) && nfc_dev->irq_enabled) {
		if (!enable_irq_wake(nfc_dev->client->irq))
			nfc_dev->irq_wake_up = true;
	}
	return 0;
}

static int sn_nci_resume(struct device *dev)
{
	struct sn_nci_dev *nfc_dev = dev_get_drvdata(dev);

	if (nfc_dev->irq_wake_up) {
		disable_irq_wake(nfc_dev->client->irq);
		nfc_dev->irq_wake_up = false;
	}
	return 0;
}

static DEFINE_SIMPLE_DEV_PM_OPS(sn_nci_pm_ops, sn_nci_suspend, sn_nci_resume);

static const struct of_device_id sn_nci_of_match[] = {
	{ .compatible = "qcom,sn-nci" },
	{ }
};
MODULE_DEVICE_TABLE(of, sn_nci_of_match);

static const struct i2c_device_id sn_nci_id[] = {
	{ "sn-nci", 0 },
	{ }
};
MODULE_DEVICE_TABLE(i2c, sn_nci_id);

static struct i2c_driver sn_nci_i2c_driver = {
	.driver = {
		.name = "sn-nci",
		.of_match_table = sn_nci_of_match,
		.pm = pm_sleep_ptr(&sn_nci_pm_ops),
	},
	.probe = sn_nci_probe,
	.remove = sn_nci_remove,
	.id_table = sn_nci_id,
};

/* Companion OPLUS NFC chipset procfs node (/proc/oplus_nfc/chipset) */
static struct proc_dir_entry *oplus_nfc_proc_dir;
static const char *oplus_nfc_chipset_name = "SN110T";

static int oplus_nfc_chipset_show(struct seq_file *m, void *v)
{
	seq_puts(m, oplus_nfc_chipset_name);
	return 0;
}

static int oplus_nfc_chipset_open(struct inode *inode, struct file *file)
{
	return single_open(file, oplus_nfc_chipset_show, NULL);
}

static const struct proc_ops oplus_nfc_chipset_fops = {
	.proc_open	= oplus_nfc_chipset_open,
	.proc_read	= seq_read,
	.proc_lseek	= seq_lseek,
	.proc_release	= single_release,
};

static int oplus_nfc_chipset_probe(struct platform_device *pdev)
{
	const char *name = NULL;

	if (!of_property_read_string(pdev->dev.of_node, "chipset-21841", &name))
		oplus_nfc_chipset_name = name;

	oplus_nfc_proc_dir = proc_mkdir("oplus_nfc", NULL);
	if (oplus_nfc_proc_dir)
		proc_create("chipset", 0444, oplus_nfc_proc_dir, &oplus_nfc_chipset_fops);

	dev_info(&pdev->dev, "oplus_nfc_chipset: %s\n", oplus_nfc_chipset_name);
	return 0;
}

static void oplus_nfc_chipset_remove(struct platform_device *pdev)
{
	if (oplus_nfc_proc_dir) {
		remove_proc_subtree("oplus_nfc", NULL);
		oplus_nfc_proc_dir = NULL;
	}
}

static const struct of_device_id oplus_nfc_chipset_of_match[] = {
	{ .compatible = "oplus-nfc-chipset" },
	{ }
};
MODULE_DEVICE_TABLE(of, oplus_nfc_chipset_of_match);

static struct platform_driver oplus_nfc_chipset_driver = {
	.driver = {
		.name = "oplus-nfc-chipset",
		.of_match_table = oplus_nfc_chipset_of_match,
	},
	.probe = oplus_nfc_chipset_probe,
	.remove = oplus_nfc_chipset_remove,
};

static int __init oplus_nfc_init(void)
{
	int ret;

	ret = platform_driver_register(&oplus_nfc_chipset_driver);
	if (ret)
		return ret;

	ret = i2c_add_driver(&sn_nci_i2c_driver);
	if (ret) {
		platform_driver_unregister(&oplus_nfc_chipset_driver);
		return ret;
	}
	return 0;
}

static void __exit oplus_nfc_exit(void)
{
	i2c_del_driver(&sn_nci_i2c_driver);
	platform_driver_unregister(&oplus_nfc_chipset_driver);
}

module_init(oplus_nfc_init);
module_exit(oplus_nfc_exit);

MODULE_DESCRIPTION("NXP SN110T NFC NCI & OPLUS Chipset Driver for Linux 6.18 (cape)");
MODULE_LICENSE("GPL v2");
