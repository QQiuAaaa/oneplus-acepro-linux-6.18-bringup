#!/usr/bin/env python3
import os, re, shutil
from pathlib import Path

DST = Path('/var/tmp/audio-kernel-6.18')
OP510 = Path('/opt/op_src/kernel/include')

# 1. Missing compat headers
(DST / 'compat618/inc/linux/qti-regmap-debugfs.h').write_text("""#ifndef _COMPAT_QTI_REGMAP_DEBUGFS_H
#define _COMPAT_QTI_REGMAP_DEBUGFS_H
#include <linux/regmap.h>
static inline int devm_regmap_qti_debugfs_register(struct device *dev, struct regmap *map) { return 0; }
static inline void devm_regmap_qti_debugfs_unregister(struct device *dev, struct regmap *map) {}
#endif
""")

os.makedirs(DST / 'compat618/inc/linux/pinctrl', exist_ok=True)
if (OP510 / 'linux/pinctrl/qcom-pinctrl.h').exists():
    shutil.copy(OP510 / 'linux/pinctrl/qcom-pinctrl.h', DST / 'compat618/inc/linux/pinctrl/')
else:
    (DST / 'compat618/inc/linux/pinctrl/qcom-pinctrl.h').write_text("#ifndef _COMPAT_QCOM_PINCTRL_H\n#define _COMPAT_QCOM_PINCTRL_H\n#endif\n")

os.makedirs(DST / 'compat618/inc/dt-bindings/sound', exist_ok=True)
for cand in (DST / 'include/dt-bindings/sound/audio-codec-port-types.h',
             OP510 / 'dt-bindings/sound/audio-codec-port-types.h'):
    if cand.exists():
        shutil.copy(cand, DST / 'compat618/inc/dt-bindings/sound/')
        break
else:
    (DST / 'compat618/inc/dt-bindings/sound/audio-codec-port-types.h').write_text("""#ifndef _AUDIO_CODEC_PORT_TYPES_H
#define _AUDIO_CODEC_PORT_TYPES_H
#define HPH_L 1
#define HPH_R 2
#define CLSH 3
#define COMP_L 4
#define COMP_R 5
#define LO 6
#define DSD_L 7
#define DSD_R 8
#define MBHC 9
#define ADC1 10
#define ADC2 11
#define ADC3 12
#define ADC4 13
#define DMIC0 14
#define DMIC1 15
#define DMIC2 16
#define DMIC3 17
#define DMIC4 18
#define DMIC5 19
#define DMIC6 20
#define DMIC7 21
#define SPKR_L 22
#define SPKR_L_COMP 23
#define SPKR_L_BOOST 24
#define SPKR_L_VI 25
#define SPKR_R 26
#define SPKR_R_COMP 27
#define SPKR_R_BOOST 28
#define SPKR_R_VI 29
#define HAPTICS 30
#endif
""")

# Add fsa4480_check_cross_conn
p_fsa = DST / 'compat618/inc/linux/soc/qcom/fsa4480-i2c.h'
s_fsa = p_fsa.read_text()
if 'fsa4480_check_cross_conn' not in s_fsa:
    s_fsa = s_fsa.replace('#endif', 'static inline int fsa4480_check_cross_conn(struct device_node *node) { return 0; }\n#endif')
    p_fsa.write_text(s_fsa)

# 2. Disable unused msm_hdmi_codec_rx in config/waipioauto.conf
p_conf = DST / 'config/waipioauto.conf'
s_conf = p_conf.read_text()
s_conf = s_conf.replace('export CONFIG_SND_SOC_MSM_HDMI_CODEC_RX=m', '# export CONFIG_SND_SOC_MSM_HDMI_CODEC_RX=m')
s_conf = s_conf.replace('export CONFIG_SND_SOC_WCD937X=m', '# export CONFIG_SND_SOC_WCD937X=m')
s_conf = s_conf.replace('export CONFIG_SND_SOC_WCD937X_SLAVE=m', '# export CONFIG_SND_SOC_WCD937X_SLAVE=m')
s_conf = s_conf.replace('export CONFIG_SND_SWR_HAPTICS=m', '# export CONFIG_SND_SWR_HAPTICS=m')
p_conf.write_text(s_conf)

# 3. Fix asoc/msm_common.c
p = DST / 'asoc/msm_common.c'
s = p.read_text()
if '#include <linux/cpu.h>' not in s:
    s = s.replace('#include <linux/module.h>', '#include <linux/module.h>\n#include <linux/cpu.h>', 1)
s = s.replace('rtd->num_codecs', 'rtd->dai_link->num_codecs')
s = re.sub(r'\brtd->num\b', 'rtd->id', s)
s = s.replace('asoc_rtd_to_codec(', 'snd_soc_rtd_to_codec(')
s = s.replace('asoc_rtd_to_cpu(', 'snd_soc_rtd_to_cpu(')
s = re.sub(r'(\w+)\(\)\s*\n\{', r'\1(void)\n{', s)
p.write_text(s)

# 4. Fix asoc/codecs/msm-cdc-supply.c
p = DST / 'asoc/codecs/msm-cdc-supply.c'
s = p.read_text()
if '#include <linux/of_platform.h>' not in s:
    s = s.replace('#include <linux/module.h>', '#include <linux/module.h>\n#include <linux/of_platform.h>', 1)
p.write_text(s)

# 5. Fix asoc/codecs/wcd-mbhc-v2.c: snd_soc_card_jack_new 6-arg -> snd_soc_card_jack_new_pins
p = DST / 'asoc/codecs/wcd-mbhc-v2.c'
s = p.read_text()
s = s.replace('snd_soc_card_jack_new(', 'snd_soc_card_jack_new_pins(')
p.write_text(s)

# 6. Batch fix across all asoc/ .c files:
#    - get_channel_map(struct snd_soc_dai * -> const struct snd_soc_dai *
#    - platform_driver .remove -> void
for cfile in (DST / 'asoc').rglob('*.c'):
    s = cfile.read_text()
    orig = s
    # get_channel_map const snd_soc_dai
    s = re.sub(r'(get_channel_map\s*\(\s*)struct snd_soc_dai\s*\*', r'\1const struct snd_soc_dai *', s)
    # asoc_rtd_to_codec / cpu
    s = s.replace('asoc_rtd_to_codec(', 'snd_soc_rtd_to_codec(')
    s = s.replace('asoc_rtd_to_cpu(', 'snd_soc_rtd_to_cpu(')
    # platform_driver remove -> void
    for m in re.finditer(r'\.remove\s*=\s*(\w+)\s*,', s):
        fn = m.group(1)
        pat = f'static int {fn}(struct platform_device'
        if pat in s:
            idx = s.index(pat)
            end = s.index('\n}\n', idx)
            body = s[idx:end+3].replace(f'static int {fn}(', f'static void {fn}(', 1)
            body = re.sub(r'\breturn\s+[^;]+;', 'return;', body)
            s = s[:idx] + body + s[end+3:]
    if s != orig:
        cfile.write_text(s)

print("Layer 3-5 batch patches applied!")
