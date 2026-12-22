#ifndef _FP_618_COMPAT_H
#define _FP_618_COMPAT_H
#include <linux/pinctrl/consumer.h>
#include <linux/gpio.h>
#include <linux/notifier.h>
#include <linux/time.h>
#include "touchpanel_event_notify.h"

static inline int devm_gpio_request(struct device *dev, unsigned int gpio, const char *label)
{
    return gpio_request(gpio, label);
}
#endif
