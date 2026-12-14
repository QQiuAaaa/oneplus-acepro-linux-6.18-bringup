#!/system/bin/sh
echo "=== find wcd938 / sound / waipio / tfa98 ==="
find /sys/devices -iname "*wcd938*" -o -iname "*sound*" -o -iname "*waipio*" -o -iname "*tfa98*" 2>/dev/null | head -n 60

echo "=== wcd938x-codec device dir ==="
for d in $(find /sys/devices -name "*wcd938x-codec*" 2>/dev/null); do
  echo "DIR: $d"
  ls -la "$d"
done

echo "=== sound device dir ==="
for d in $(find /sys/devices/platform -maxdepth 3 -name "*sound*" 2>/dev/null); do
  echo "DIR: $d"
  ls -la "$d"
done

echo "=== wcd938x DT node properties ==="
for d in $(find /proc/device-tree -name "*wcd938x*" 2>/dev/null); do
  echo "DT: $d"
  ls "$d"
done

echo "=== sound DT node properties ==="
for d in $(find /proc/device-tree/soc -maxdepth 2 -name "*sound*" 2>/dev/null); do
  echo "DT: $d"
  ls "$d"
  echo -n "status="; cat "$d/status" 2>/dev/null; echo ""
  echo -n "compatible="; tr '\0' ' ' < "$d/compatible" 2>/dev/null; echo ""
  echo -n "model="; tr '\0' ' ' < "$d/qcom,model" 2>/dev/null; echo ""
  echo -n "asoc-codec-names="; tr '\0' ',' < "$d/asoc-codec-names" 2>/dev/null; echo ""
done

echo "=== /dev/snd ==="
ls -la /dev/snd 2>/dev/null
echo "=== /proc/asound/cards ==="
cat /proc/asound/cards 2>/dev/null
