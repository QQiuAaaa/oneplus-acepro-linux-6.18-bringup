#!/usr/bin/env python3
import re
from pathlib import Path

DST = Path('/var/tmp/audio-kernel-6.18')

# 1. Clean audio_618_compat.h (keep only strlcpy)
(DST / 'compat618/audio_618_compat.h').write_text("""#ifndef _AUDIO_618_COMPAT_H
#define _AUDIO_618_COMPAT_H
#include <linux/version.h>
#include <linux/string.h>
#ifndef strlcpy
#define strlcpy strscpy
#endif
#endif
""")

# 2. Fix ipc/audio-pkt.c: restore gpr_device remove to int, fix platform remove to void, fix class_create
p = DST / 'ipc/audio-pkt.c'
s = p.read_text()
s = s.replace('static void audio_pkt_remove(struct gpr_device *adev)', 'static int audio_pkt_remove(struct gpr_device *adev)')
s = re.sub(r'class_create\(\s*THIS_MODULE\s*,', 'class_create(', s)
# Find platform_driver remove fn name near line 741
m = re.search(r'\.remove\s*=\s*(\w+)\s*,[\s\S]{0,120}audio_pkt_driver', s)
if m:
    fn = m.group(1)
    s = re.sub(rf'static int {fn}\(struct platform_device \*(\w+)\)', rf'static void {fn}(struct platform_device *\1)', s)
    idx = s.index(f'static void {fn}(')
    end = s.index('\n}\n', idx)
    body = re.sub(r'\breturn\s+[^;]+;', 'return;', s[idx:end+3])
    s = s[:idx] + body + s[end+3:]
p.write_text(s)

# 3. Fix dsp/adsp-loader.c: replace return ...; inside adsp_loader_remove with return;
p = DST / 'dsp/adsp-loader.c'
s = p.read_text()
idx = s.index('static void adsp_loader_remove(')
end = s.index('\n}\n', idx)
body = re.sub(r'\breturn\s+[^;]+;', 'return;', s[idx:end+3])
s = s[:idx] + body + s[end+3:]
p.write_text(s)

# 4. Fix dsp/spf-core.c and dsp/audio_notifier.c platform remove
for rel in ('dsp/spf-core.c', 'dsp/audio_notifier.c'):
    p = DST / rel
    s = p.read_text()
    for m in re.finditer(r'\.remove\s*=\s*(\w+)\s*,', s):
        fn = m.group(1)
        pat = f'static int {fn}(struct platform_device'
        if pat in s:
            idx = s.index(pat)
            end = s.index('\n}\n', idx)
            body = s[idx:end+3].replace(f'static int {fn}(', f'static void {fn}(', 1)
            body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
            s = s[:idx] + body + s[end+3:]
    p.write_text(s)

# 5. Fix dsp/msm_audio_ion.c: include soc/qcom/secure_buffer.h + class_create
p = DST / 'dsp/msm_audio_ion.c'
s = p.read_text()
if '#include <soc/qcom/secure_buffer.h>' not in s:
    s = s.replace('#include <linux/iosys-map.h>', '#include <linux/iosys-map.h>\n#include <soc/qcom/secure_buffer.h>', 1)
s = re.sub(r'class_create\(\s*THIS_MODULE\s*,', 'class_create(', s)
p.write_text(s)

print("Fixed Layer 1 remaining issues!")
