#!/usr/bin/env bash
set -euo pipefail
DLKM=/mnt/c/op618_work/display_66align_20261213/vendor_dlkm_a_final.img
KO_DIR=/mnt/c/op618_work/display_66align_20261213/audio_kos
WORK=/dev/shm/inject_audio

umount "$WORK/mnt" 2>/dev/null || true
rm -rf "$WORK"
mkdir -p "$WORK/mnt"
cp "$DLKM" "$WORK/dlkm.img"

mount -o loop,rw "$WORK/dlkm.img" "$WORK/mnt"

ORDER=(
  q6_pdr_dlkm.ko
  q6_notifier_dlkm.ko
  snd_event_dlkm.ko
  gpr_dlkm.ko
  spf_core_dlkm.ko
  adsp_loader_dlkm.ko
  audio_prm_dlkm.ko
  audpkt_ion_dlkm.ko
  audio_pkt_dlkm.ko
  q6_dlkm.ko
  pinctrl_lpi_dlkm.ko
  swr_dlkm.ko
  swr_ctrl_dlkm.ko
  wcd_core_dlkm.ko
  lpass_cdc_dlkm.ko
  lpass_cdc_va_macro_dlkm.ko
  lpass_cdc_tx_macro_dlkm.ko
  lpass_cdc_rx_macro_dlkm.ko
  lpass_cdc_wsa_macro_dlkm.ko
  lpass_cdc_wsa2_macro_dlkm.ko
  wcd9xxx_dlkm.ko
  mbhc_dlkm.ko
  wcd938x_slave_dlkm.ko
  wcd938x_dlkm.ko
  wsa883x_dlkm.ko
  swr_dmic_dlkm.ko
  stub_dlkm.ko
  tfa98xx-v6_dlkm.ko
  machine_dlkm.ko
)

for ko in "${ORDER[@]}"; do
  cp "$KO_DIR/$ko" "$WORK/mnt/lib/modules/$ko"
  chmod 0644 "$WORK/mnt/lib/modules/$ko"
  chown 0:0 "$WORK/mnt/lib/modules/$ko"
  setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/$ko"
  grep -qx "$ko" "$WORK/mnt/lib/modules/modules.load" || echo "$ko" >> "$WORK/mnt/lib/modules/modules.load"
done

# Rebuild clean modules.dep entries for the 29 new audio modules using modinfo depends
python3 - "$WORK/mnt/lib/modules" "${ORDER[@]}" <<'PY'
import sys, os, subprocess
moddir = sys.argv[1]
new_kos = sys.argv[2:]
# Build map from module name (with _ and -) to filename
name_to_file = {}
for fn in os.listdir(moddir):
    if fn.endswith('.ko'):
        base = fn[:-3]
        name_to_file[base] = fn
        name_to_file[base.replace('-', '_')] = fn
        name_to_file[base.replace('_', '-')] = fn

dep_path = os.path.join(moddir, 'modules.dep')
existing = [l for l in open(dep_path).read().splitlines() if not any(l.startswith(f'/vendor/lib/modules/{k}:') for k in new_kos)]

def get_deps(ko_fn, seen=None):
    if seen is None: seen = []
    out = subprocess.check_output(['modinfo', '-F', 'depends', os.path.join(moddir, ko_fn)], text=True).strip()
    if not out: return seen
    for d in out.split(','):
        d = d.strip()
        if not d: continue
        dfn = name_to_file.get(d) or name_to_file.get(d.replace('-', '_'))
        if dfn and dfn not in seen:
            seen.append(dfn)
            get_deps(dfn, seen)
    return seen

for ko in new_kos:
    deps = get_deps(ko)
    dep_str = ' '.join(f'/vendor/lib/modules/{d}' for d in deps)
    line = f'/vendor/lib/modules/{ko}:' + (f' {dep_str}' if dep_str else '')
    existing.append(line)

open(dep_path, 'w').write('\n'.join(existing) + '\n')
print(f"Updated modules.dep with {len(new_kos)} audio modules")
PY

setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/modules.load"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/modules.dep"
sync
umount "$WORK/mnt"

e2fsck -fn "$WORK/dlkm.img"
mount -o loop,ro "$WORK/dlkm.img" "$WORK/mnt"
getfattr -n security.selinux "$WORK/mnt/lib/modules/tfa98xx-v6_dlkm.ko" "$WORK/mnt/lib/modules/machine_dlkm.ko" "$WORK/mnt/lib/modules/modules.load" "$WORK/mnt/lib/modules/modules.dep"
umount "$WORK/mnt"

cp "$WORK/dlkm.img" "$DLKM"
sha256sum "$DLKM"
rm -rf "$WORK"
