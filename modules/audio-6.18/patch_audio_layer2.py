#!/usr/bin/env python3
import re
from pathlib import Path

DST = Path('/var/tmp/audio-kernel-6.18')

def fix_plat_remove(path: Path):
    s = path.read_text()
    for m in re.finditer(r'\.remove\s*=\s*(\w+)\s*,', s):
        fn = m.group(1)
        pat = f'static int {fn}(struct platform_device'
        if pat in s:
            idx = s.index(pat)
            end = s.index('\n}\n', idx)
            body = s[idx:end+3].replace(f'static int {fn}(', f'static void {fn}(', 1)
            body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
            s = s[:idx] + body + s[end+3:]
    path.write_text(s)

# 1. soc/soundwire.c
p = DST / 'soc/soundwire.c'
s = p.read_text()
s = s.replace('of_modalias_node(', 'of_alias_from_compatible(')
s = s.replace('WARN_ON(!soundwire_type.p)', 'WARN_ON(!bus_is_registered(&soundwire_type))')
s = s.replace('static int swr_match_device(struct device *dev, struct device_driver *driver)',
              'static int swr_match_device(struct device *dev, const struct device_driver *driver)')
p.write_text(s)

# 2. soc/pinctrl-lpi.c
p = DST / 'soc/pinctrl-lpi.c'
s = p.read_text()
incs = """#include <linux/pinctrl/pinctrl.h>
#include <linux/pinctrl/pinconf-generic.h>
#include <linux/pinctrl/pinmux.h>
#include <linux/gpio/driver.h>
"""
if '#include <linux/pinctrl/pinctrl.h>' not in s:
    s = s.replace('#include <linux/module.h>', '#include <linux/module.h>\n' + incs, 1)
p.write_text(s)
fix_plat_remove(p)

# 3. soc/swr-mstr-ctrl.c
fix_plat_remove(DST / 'soc/swr-mstr-ctrl.c')

print("Layer 2 patches applied!")
