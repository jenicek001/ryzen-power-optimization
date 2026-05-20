#!/usr/bin/env bash
# status.sh — Show current power-related settings
# No root required. Run before and after to compare.

SEP="─────────────────────────────────────────────"

section() { echo; echo "$SEP"; echo "  $1"; echo "$SEP"; }

section "CPU Scaling Driver & EPP"
for cpu in /sys/devices/system/cpu/cpu{0..3}/cpufreq; do
    id=$(basename $(dirname $cpu))
    drv=$(cat $cpu/scaling_driver 2>/dev/null)
    gov=$(cat $cpu/scaling_governor 2>/dev/null)
    epp=$(cat $cpu/energy_performance_preference 2>/dev/null)
    printf "  %-6s  driver=%-18s  gov=%-12s  epp=%s\n" "$id" "$drv" "$gov" "$epp"
done

section "Power Profiles Daemon"
if command -v powerprofilesctl &>/dev/null; then
    echo "  Active profile: $(powerprofilesctl get)"
else
    echo "  power-profiles-daemon not installed"
fi

section "TLP"
if systemctl is-active --quiet tlp 2>/dev/null; then
    echo "  TLP: active"
else
    echo "  TLP: inactive"
fi

section "PCIe ASPM Policy"
echo "  $(cat /sys/module/pcie_aspm/parameters/policy 2>/dev/null || echo 'N/A')"

section "PCI Runtime Power Management"
total=0; on=0; auto=0
for f in /sys/bus/pci/devices/*/power/control; do
    [ -f "$f" ] || continue
    val=$(cat "$f" 2>/dev/null)
    total=$((total + 1))
    [ "$val" = "on" ]   && on=$((on + 1))
    [ "$val" = "auto" ] && auto=$((auto + 1))
done
echo "  Total PCI devices: $total   |  on: $on   |  auto: $auto"

section "AMDGPU"
if [ -f /sys/class/drm/card0/device/power_dpm_force_performance_level ]; then
    echo "  perf_level: $(cat /sys/class/drm/card0/device/power_dpm_force_performance_level)"
fi
if [ -f /sys/class/drm/card0/device/pp_power_profile_mode ]; then
    echo "  power_profile_mode:"
    grep '\*' /sys/class/drm/card0/device/pp_power_profile_mode | sed 's/^/    /'
fi

section "USB Autosuspend"
echo "  usbcore.autosuspend = $(cat /sys/module/usbcore/parameters/autosuspend 2>/dev/null)"

section "Audio Power Save"
for f in /sys/module/snd_hda_intel/parameters/power_save \
          /sys/module/snd_hda_intel/parameters/power_save_controller; do
    [ -f "$f" ] && printf "  %-50s = %s\n" "$(basename $f)" "$(cat $f)"
done

section "NMI Watchdog"
echo "  nmi_watchdog = $(cat /proc/sys/kernel/nmi_watchdog 2>/dev/null)"

section "VM Dirty Writeback"
echo "  dirty_writeback_centisecs = $(cat /proc/sys/vm/dirty_writeback_centisecs 2>/dev/null)"

section "SATA Link Power"
if ls /sys/class/scsi_host/host*/link_power_management_policy 2>/dev/null | grep -q host; then
    grep . /sys/class/scsi_host/host*/link_power_management_policy
else
    echo "  No SATA hosts found (likely NVMe-only system)"
fi

section "rocm-smi GPU Power"
if command -v rocm-smi &>/dev/null; then
    rocm-smi --showpower 2>/dev/null | grep -E "GPU|Power|Watt" | sed 's/^/  /'
else
    echo "  rocm-smi not found"
fi

echo
