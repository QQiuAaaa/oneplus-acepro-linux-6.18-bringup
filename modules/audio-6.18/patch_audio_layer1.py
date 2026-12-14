#!/usr/bin/env python3
import re
from pathlib import Path

DST = Path('/var/tmp/audio-kernel-6.18')

def fix_remove_to_void(path: Path, fn_name: str):
    s = path.read_text()
    pat = f"static int {fn_name}("
    if pat not in s:
        return
    idx = s.index(pat)
    end = s.index("\n}\n", idx)
    body = s[idx:end+3].replace(pat, f"static void {fn_name}(", 1)
    body = re.sub(r'\n\treturn [^;]+;\n\}$', '\n}', body)
    s = s[:idx] + body + s[end+3:]
    path.write_text(s)

# 1. ipc/gpr-lite.c
p = DST / 'ipc/gpr-lite.c'
s = p.read_text()
s = s.replace('static int gpr_device_match(struct device *dev, struct device_driver *drv)',
              'static int gpr_device_match(struct device *dev, const struct device_driver *drv)')
s = s.replace('static int gpr_uevent(struct device *dev, struct kobj_uevent_env *env)',
              'static int gpr_uevent(const struct device *dev, struct kobj_uevent_env *env)')
p.write_text(s)
fix_remove_to_void(p, 'gpr_device_remove')

# 2. ipc/audio-pkt.c
p = DST / 'ipc/audio-pkt.c'
s = p.read_text()
s = s.replace('class_create(THIS_MODULE, MODULE_NAME)', 'class_create(MODULE_NAME)')
p.write_text(s)
fix_remove_to_void(p, 'audio_pkt_remove')

# 3. dsp/adsp-loader.c
fix_remove_to_void(DST / 'dsp/adsp-loader.c', 'adsp_loader_remove')

# 4. dsp/audio_notifier.c
fix_remove_to_void(DST / 'dsp/audio_notifier.c', 'audio_notifier_remove')

# 5. dsp/spf-core.c
p = DST / 'dsp/spf-core.c'
s = p.read_text()
if '#include <linux/platform_device.h>' not in s:
    s = s.replace('#include <linux/module.h>', '#include <linux/module.h>\n#include <linux/platform_device.h>', 1)
p.write_text(s)
fix_remove_to_void(p, 'spf_core_remove')

# 6. dsp/msm_audio_ion.c
p = DST / 'dsp/msm_audio_ion.c'
s = p.read_text()
extra_inc = """#include <linux/of.h>
#include <linux/of_device.h>
#include <linux/iosys-map.h>
#include <linux/firmware/qcom/qcom_scm.h>
"""
if '#include <linux/iosys-map.h>' not in s:
    s = s.replace('#include <linux/module.h>', '#include <linux/module.h>\n' + extra_inc, 1)
s = s.replace('class_create(THIS_MODULE, DEVICE_NAME)', 'class_create(DEVICE_NAME)')
# Fix dma_buf_vmap -> dma_buf_vmap_unlocked
old_vmap = """\taddr = dma_buf_vmap(dma_buf);
\tif (!addr) {"""
new_vmap = """\t{
\t\tstruct iosys_map map = IOSYS_MAP_INIT_VADDR(NULL);
\t\tif (dma_buf_vmap_unlocked(dma_buf, &map) == 0)
\t\t\taddr = map.vaddr;
\t}
\tif (!addr) {"""
if old_vmap in s:
    s = s.replace(old_vmap, new_vmap, 1)
# Fix dma_buf_vunmap -> dma_buf_vunmap_unlocked
s = re.sub(r'dma_buf_vunmap\(([^,]+),\s*([^)]+)\);',
           r'{ struct iosys_map _m = IOSYS_MAP_INIT_VADDR(\2); dma_buf_vunmap_unlocked(\1, &_m); }', s)
p.write_text(s)
fix_remove_to_void(p, 'msm_audio_ion_remove')

# 7. Add hyp_assign_phys wrapper to compat618/audio_618_compat.h
c = DST / 'compat618/audio_618_compat.h'
cs = c.read_text()
if 'hyp_assign_phys' not in cs:
    cs = cs.replace('#endif', """#include <linux/firmware/qcom/qcom_scm.h>
#ifndef VMID_HLOS
#define VMID_HLOS QCOM_SCM_VMID_HLOS
#endif
#ifndef VMID_LPASS
#define VMID_LPASS 0x16
#endif
#ifndef VMID_ADSP_HEAP
#define VMID_ADSP_HEAP 0x22
#endif
#ifndef PERM_READ
#define PERM_READ QCOM_SCM_PERM_READ
#define PERM_WRITE QCOM_SCM_PERM_WRITE
#define PERM_EXEC QCOM_SCM_PERM_EXEC
#endif
static inline int hyp_assign_phys(phys_addr_t addr, u64 size,
                                  int *source_vm_list, int source_nelems,
                                  int *dest_vm_list, int *dest_perms,
                                  int dest_nelems)
{
    u64 src_vmids = 0;
    struct qcom_scm_vmperm dst[4];
    int i;
    if (dest_nelems > 4) return -EINVAL;
    for (i = 0; i < source_nelems; i++)
        src_vmids |= BIT_ULL(source_vm_list[i]);
    for (i = 0; i < dest_nelems; i++) {
        dst[i].vmid = dest_vm_list[i];
        dst[i].perm = dest_perms[i];
    }
    return qcom_scm_assign_mem(addr, size, &src_vmids, dst, dest_nelems);
}
#endif""")
    c.write_text(cs)

print("Layer 1 patches applied successfully!")
