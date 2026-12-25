#!/system/bin/sh
# Only run on Linux 6.18 bringup kernel (no-op on stock 5.10)
case "$(uname -r)" in
  6.18*) ;;
  *) exit 0 ;;
esac

(
  # 1. Wait up to 45s for firmware_mnt, uio0 (rmtfs v1.0), and rmt_storage
  i=0
  while [ $i -lt 45 ]; do
    if [ -f /vendor/firmware_mnt/image/modem.mdt ] && [ -c /dev/uio0 ] && pgrep -f rmt_storage >/dev/null 2>&1; then
      break
    fi
    sleep 1
    i=$((i + 1))
  done

  sleep 2

  # 2. Boot MPSS (modem.mdt)
  for d in /sys/class/remoteproc/remoteproc*; do
    [ -r "$d/name" ] || continue
    name="$(cat "$d/name" 2>/dev/null)"
    case "$name" in
      modem|4080000.remoteproc*)
        state="$(cat "$d/state" 2>/dev/null)"
        if [ "$state" != "running" ]; then
          echo "99-modem-boot: starting $d ($name, state=$state)" > /dev/kmsg
          echo start > "$d/state" 2>/dev/kmsg
          sleep 3
        fi
        ;;
    esac
  done

  # 3. Load Qualcomm IPA + RMNET modules once firmware_mnt & modem are up
  if [ -d /data/adb/ipa_kos ]; then
    # Linux 6.18 enforces SELinux netlink_route_socket nlmsg xperm which stock vendor sepolicy lacks
    /data/adb/ksud sepolicy patch "permissive vendor_netmgrd" >/dev/null 2>&1 || true
    /data/adb/ksud sepolicy patch "permissive hal_tetheroffload_default" >/dev/null 2>&1 || true

    for ko in ipa_fmwk.ko gsim.ko ipam.ko ipanetm.ko rmnet_ctl.ko rmnet_core.ko; do
      [ -f "/data/adb/ipa_kos/$ko" ] && insmod "/data/adb/ipa_kos/$ko" 2>/dev/kmsg
    done
    sleep 1
    ip link set rmnet_ipa0 up 2>/dev/null || true
    stop vendor.ipacm 2>/dev/null || true
    stop vendor.netmgrd 2>/dev/null || true
    sleep 1
    start vendor.ipacm 2>/dev/null || true
    start vendor.netmgrd 2>/dev/null || true
    sleep 3
    # Restart IMS daemon once rmnet_data* interfaces are up so VoLTE/VoNR registers cleanly
    stop vendor.imsdaemon 2>/dev/null || true
    sleep 1
    start vendor.imsdaemon 2>/dev/null || true
    echo "99-modem-boot: IPA + RMNET loaded, sepolicy patched, netmgrd/ipacm/imsdaemon restarted" > /dev/kmsg
  fi
) &