#ifndef _CAM_618_COMPAT_H
#define _CAM_618_COMPAT_H
#include <linux/vmalloc.h>
#include <linux/pinctrl/consumer.h>
#include <linux/gpio.h>
#include <linux/of_gpio.h>
#include <linux/of_device.h>
#include <linux/string.h>
#include <linux/timer.h>
#include <linux/interconnect.h>

#ifndef strlcpy
#define strlcpy strscpy
#endif

#ifndef del_timer_sync
#define del_timer_sync timer_delete_sync
#endif

#ifndef V4L2_SUBDEV_NAME_SIZE
#define V4L2_SUBDEV_NAME_SIZE 32
#endif

#ifndef of_gpio_count
static inline int of_gpio_count(struct device_node *np)
{
	return of_count_phandle_with_args(np, "gpios", "#gpio-cells");
}
#endif

#ifndef of_get_gpio
static inline int of_get_gpio(struct device_node *np, int index)
{
	return of_get_named_gpio(np, "gpios", index);
}
#endif

static inline int devm_gpio_request(struct device *dev, unsigned gpio, const char *label)
{
	return gpio_request(gpio, label);
}

static inline void devm_gpio_free(struct device *dev, unsigned gpio)
{
	gpio_free(gpio);
}

static inline struct icc_path *icc_get(struct device *dev, const int src_id, const int dst_id)
{
	/* Upstream 6.18 uses of_icc_get by DT interconnect-names; return NULL (safe no-op for icc_set_bw) if not in DT */
	struct icc_path *p = of_icc_get_by_index(dev, 0);
	return IS_ERR(p) ? NULL : p;
}

#ifndef _CAM_STRUCT_GPIO_DEFINED
#define _CAM_STRUCT_GPIO_DEFINED
struct gpio {
	unsigned gpio;
	unsigned long flags;
	const char *label;
};

static inline int cam_compat_gpio_request_array(const struct gpio *array, size_t num)
{
	int i, err;
	for (i = 0; i < (int)num; i++) {
		err = gpio_request_one(array[i].gpio, array[i].flags, array[i].label);
		if (err) {
			while (i--)
				gpio_free(array[i].gpio);
			return err;
		}
	}
	return 0;
}

static inline void cam_compat_gpio_free_array(const struct gpio *array, size_t num)
{
	while (num--)
		gpio_free((array++)->gpio);
}
#define gpio_request_array cam_compat_gpio_request_array
#define gpio_free_array cam_compat_gpio_free_array
#endif
#endif
