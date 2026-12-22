#!/usr/bin/env python3
"""
Convert ColorOS 17 /my_product/etc/audio_policy_configuration.xml from
QTI PAL A2DP offload to standard AOSP SW A2DP (audio.bluetooth.default.so).
"""
import sys
import xml.etree.ElementTree as ET

if len(sys.argv) != 3:
    print(f"Usage: {sys.argv[0]} <input audio_policy_configuration.xml> <output xml>")
    sys.exit(1)

ET.register_namespace("xi", "http://www.w3.org/2001/XInclude")
tree = ET.parse(sys.argv[1])
root = tree.getroot()
modules = root.find("modules")

a2dp_sinks = {"BT A2DP Out", "BT A2DP Headphones", "BT A2DP Speaker"}
for mod in modules.findall("module"):
    if mod.get("name") == "primary":
        dp = mod.find("devicePorts")
        for d in list(dp):
            if d.get("tagName") in a2dp_sinks:
                dp.remove(d)
        rt = mod.find("routes")
        for r in list(rt):
            if r.get("sink") in a2dp_sinks:
                rt.remove(r)

bt_xml = """<module name="bluetooth" halVersion="2.0">
            <mixPorts>
                <mixPort name="a2dp output" role="source"/>
                <mixPort name="hearing aid output" role="source">
                    <profile name="" format="AUDIO_FORMAT_PCM_16_BIT"
                             samplingRates="24000 16000" channelMasks="AUDIO_CHANNEL_OUT_STEREO"/>
                </mixPort>
            </mixPorts>
            <devicePorts>
                <devicePort tagName="BT A2DP Out" type="AUDIO_DEVICE_OUT_BLUETOOTH_A2DP" role="sink">
                    <profile name="" format="AUDIO_FORMAT_PCM_16_BIT"
                             samplingRates="44100 48000" channelMasks="AUDIO_CHANNEL_OUT_STEREO"/>
                </devicePort>
                <devicePort tagName="BT A2DP Headphones" type="AUDIO_DEVICE_OUT_BLUETOOTH_A2DP_HEADPHONES" role="sink">
                    <profile name="" format="AUDIO_FORMAT_PCM_16_BIT"
                             samplingRates="44100 48000" channelMasks="AUDIO_CHANNEL_OUT_STEREO"/>
                </devicePort>
                <devicePort tagName="BT A2DP Speaker" type="AUDIO_DEVICE_OUT_BLUETOOTH_A2DP_SPEAKER" role="sink">
                    <profile name="" format="AUDIO_FORMAT_PCM_16_BIT"
                             samplingRates="44100 48000" channelMasks="AUDIO_CHANNEL_OUT_STEREO"/>
                </devicePort>
                <devicePort tagName="BT Hearing Aid Out" type="AUDIO_DEVICE_OUT_HEARING_AID" role="sink"/>
            </devicePorts>
            <routes>
                <route type="mix" sink="BT A2DP Out" sources="a2dp output"/>
                <route type="mix" sink="BT A2DP Headphones" sources="a2dp output"/>
                <route type="mix" sink="BT A2DP Speaker" sources="a2dp output"/>
                <route type="mix" sink="BT Hearing Aid Out" sources="hearing aid output"/>
            </routes>
        </module>"""

modules.append(ET.fromstring(bt_xml))
tree.write(sys.argv[2], encoding="UTF-8", xml_declaration=True)
ET.parse(sys.argv[2])
print("Wrote validated SW A2DP audio policy:", sys.argv[2])
