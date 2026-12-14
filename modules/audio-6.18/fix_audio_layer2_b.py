#!/usr/bin/env python3
import re
from pathlib import Path

DST = Path('/var/tmp/audio-kernel-6.18')

# 1. soc/pinctrl-lpi.c
p = DST / 'soc/pinctrl-lpi.c'
s = p.read_text()
s = s.replace('PIN_CONFIG_OUTPUT', 'PIN_CONFIG_LEVEL')
# Change static void lpi_gpio_set(...) to static int lpi_gpio_set(...) returning 0
pat = 'static void lpi_gpio_set('
if pat in s:
    idx = s.index(pat)
    end = s.index('\n}\n', idx)
    body = s[idx:end+3].replace(pat, 'static int lpi_gpio_set(', 1)
    body = body[:-2] + '\treturn 0;\n}\n'
    s = s[:idx] + body + s[end+3:]
p.write_text(s)

# 2. soc/soundwire.c
p = DST / 'soc/soundwire.c'
s = p.read_text()
s = s.replace('static int swr_device_match(struct device *dev, struct device_driver *drv)',
              'static int swr_device_match(struct device *dev, const struct device_driver *drv)')
s = s.replace('WARN_ON(!bus_is_registered(&soundwire_type))', 'false')
p.write_text(s)
print("Fixed Layer 2 remaining issues!")
