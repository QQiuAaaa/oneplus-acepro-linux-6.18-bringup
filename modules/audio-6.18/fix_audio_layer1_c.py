#!/usr/bin/env python3
import re
from pathlib import Path
DST = Path('/var/tmp/audio-kernel-6.18')

# 1. ipc/audio-pkt.c
p = DST / 'ipc/audio-pkt.c'
s = p.read_text()
idx = s.index('static int audio_pkt_remove(')
end = s.index('\n}\n', idx)
body = s[idx:end+3]
if 'return 0;' not in body:
    body = body[:-2] + '\treturn 0;\n}\n'
s = s[:idx] + body + s[end+3:]
lines = s.splitlines()
for i, l in enumerate(lines):
    if '.remove' in l and i > 700:
        fn = l.split('=')[1].strip().rstrip(',')
        print("audio-pkt platform remove fn:", fn)
        s = re.sub(rf'static int {fn}\(struct platform_device \*(\w+)\)', rf'static void {fn}(struct platform_device *\1)', s)
        idx2 = s.index(f'static void {fn}(')
        end2 = s.index('\n}\n', idx2)
        b2 = re.sub(r'\breturn\s+[^;]+;', 'return;', s[idx2:end2+3])
        s = s[:idx2] + b2 + s[end2+3:]
        break
p.write_text(s)

# 2. dsp/msm_audio_ion.c: add local hyp_assign_phys wrapper using qcom_scm_assign_mem
p = DST / 'dsp/msm_audio_ion.c'
s = p.read_text()
wrapper = """
static int hyp_assign_phys(phys_addr_t addr, u64 size,
			   int *source_vm_list, int source_nelems,
			   int *dest_vm_list, int *dest_perms,
			   int dest_nelems)
{
	u64 src_vmids = 0;
	struct qcom_scm_vmperm dst[4];
	int i;
	if (dest_nelems > 4)
		return -EINVAL;
	for (i = 0; i < source_nelems; i++)
		src_vmids |= BIT_ULL(source_vm_list[i]);
	for (i = 0; i < dest_nelems; i++) {
		dst[i].vmid = dest_vm_list[i];
		dst[i].perm = dest_perms[i];
	}
	return qcom_scm_assign_mem(addr, size, &src_vmids, dst, dest_nelems);
}
"""
if 'static int hyp_assign_phys(' not in s:
    s = s.replace('#include <soc/qcom/secure_buffer.h>', '#include <soc/qcom/secure_buffer.h>\n' + wrapper, 1)
p.write_text(s)
