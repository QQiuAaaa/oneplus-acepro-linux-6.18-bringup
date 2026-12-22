#include <linux/module.h>
#include <linux/miscdevice.h>
#include <linux/fs.h>
#include <linux/uaccess.h>
#include <linux/netdevice.h>
#include <linux/delay.h>
#include <net/net_namespace.h>

static ssize_t cape_wifi_write(struct file *file, const char __user *buf,
			       size_t count, loff_t *ppos)
{
	char kbuf[32];
	size_t len = min(count, sizeof(kbuf) - 1);
	struct net_device *ndev;
	int i;

	if (copy_from_user(kbuf, buf, len))
		return -EFAULT;
	kbuf[len] = '\0';

	if (strstr(kbuf, "ON") || strstr(kbuf, "WAIT_FOR_READY")) {
		for (i = 0; i < 50; i++) {
			ndev = dev_get_by_name(&init_net, "wlan0");
			if (ndev) {
				dev_put(ndev);
				break;
			}
			msleep(100);
		}
	}
	return count;
}

static const struct file_operations cape_wifi_fops = {
	.owner = THIS_MODULE,
	.write = cape_wifi_write,
};

static struct miscdevice cape_wifi_device = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "wlan",
	.fops = &cape_wifi_fops,
	.mode = 0660,
};

static int __init cape_wifi_ctrl_init(void)
{
	int ret = misc_register(&cape_wifi_device);
	if (ret)
		pr_err("cape_wifi_ctrl: misc_register failed: %d\n", ret);
	else
		pr_info("cape_wifi_ctrl: registered /dev/wlan for ath11k\n");
	return ret;
}

static void __exit cape_wifi_ctrl_exit(void)
{
	misc_deregister(&cape_wifi_device);
}

module_init(cape_wifi_ctrl_init);
module_exit(cape_wifi_ctrl_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Cape stock Wi-Fi HAL control interface for ath11k");
