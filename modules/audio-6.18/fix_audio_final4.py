#!/usr/bin/env python3
from pathlib import Path

DST = Path('/var/tmp/audio-kernel-6.18')

# 1. asoc/msm_common.c: prepend #include <linux/cpu.h>
p = DST / 'asoc/msm_common.c'
s = p.read_text()
if '#include <linux/cpu.h>' not in s:
    s = '#include <linux/cpu.h>\n' + s
    p.write_text(s)

# 2. asoc/codecs/msm-cdc-pinctrl.c: prepend of_platform.h & pinctrl/consumer.h
p = DST / 'asoc/codecs/msm-cdc-pinctrl.c'
s = p.read_text()
if '#include <linux/pinctrl/consumer.h>' not in s:
    s = '#include <linux/of_platform.h>\n#include <linux/pinctrl/consumer.h>\n' + s
    p.write_text(s)

# 3. wsa883x.c & wcd938x.c: remove obsolete 5.10 regmap_irq_chip fields type_base / mask_writeonly
for rel in ('asoc/codecs/wsa883x/wsa883x.c', 'asoc/codecs/wcd938x/wcd938x.c'):
    p = DST / rel
    lines = p.read_text().splitlines()
    out = []
    for l in lines:
        if '.type_base' in l or '.mask_writeonly' in l:
            out.append('/* 6.18 compat: ' + l + ' */')
        else:
            out.append(l)
    p.write_text('\n'.join(out) + '\n')

print("Final 4 fixes applied!")
