#ifndef _TP_618_COMPAT_H_
#define _TP_618_COMPAT_H_
#include <linux/version.h>
#include <linux/pinctrl/consumer.h>
#include <linux/gpio.h>
#include <linux/of_gpio.h>
#include <linux/gpio/consumer.h>
#include <linux/spi/spi.h>
#include <linux/of.h>
#include <linux/device.h>
#include <linux/string.h>
#include <linux/hrtimer.h>

#ifndef strlcpy
#define strlcpy strscpy
#endif

#ifndef MSM_DRM_EVENT_FOR_TOUCH
#define MSM_DRM_EVENT_FOR_TOUCH 0x05
#endif

static inline int of_get_named_gpio_flags(struct device_node *np,
					  const char *list_name, int index,
					  void *flags_ptr)
{
	struct of_phandle_args gpiospec;
	u32 *flags = (u32 *)flags_ptr;
	int ret;
	if (flags)
		*flags = 0;
	ret = of_parse_phandle_with_args(np, list_name, "#gpio-cells", index, &gpiospec);
	if (ret)
		return ret;
	if (flags && gpiospec.args_count > 1)
		*flags = gpiospec.args[1];
	of_node_put(gpiospec.np);
	return of_get_named_gpio(np, list_name, index);
}

static inline int tp_compat_devm_gpio_request(struct device *dev, unsigned int gpio, const char *label)
{
	return devm_gpio_request_one(dev, gpio, GPIOF_IN, label);
}
#ifndef devm_gpio_request
#define devm_gpio_request(dev, gpio, label) tp_compat_devm_gpio_request((dev), (gpio), (label))
#endif
#endif
