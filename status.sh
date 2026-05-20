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

section "Display Server / GPU Compositor (⚠ major power source if headless)"
gdm_active=$(systemctl is-active gdm 2>/dev/null)
gdm_enabled=$(systemctl is-enabled gdm 2>/dev/null)
echo "  gdm.service: active=$gdm_active  enabled=$gdm_enabled"
echo "  default.target: $(systemctl get-default 2>/dev/null)"
if pgrep -x 'Xorg' &>/dev/null || pgrep -x 'Xwayland' &>/dev/null; then
    echo "  ⚠  X11/Xwayland process is running — GPU compositor active"
fi
if pgrep -x 'mutter' &>/dev/null || pgrep -f 'mutter-x11' &>/dev/null; then
    echo "  ⚠  mutter compositor is running — GPU rendering to virtual framebuffer"
fi
drm_clients=$(sudo cat /sys/kernel/debug/dri/0/clients 2>/dev/null | grep -v '^\s*command' | grep -v '^$' | wc -l)
echo "  DRM GPU clients: $drm_clients"

section "Power — GPU hwmon (kernel sensor, accurate)"
if [ -f /sys/class/hwmon/hwmon2/power1_input ]; then
    awk '{printf "  GPU hwmon power: %.2fW\n", $1/1000000}' /sys/class/hwmon/hwmon2/power1_input
else
    # fallback: find amdgpu hwmon
    for d in /sys/class/hwmon/hwmon*/; do
        if grep -q amdgpu "${d}name" 2>/dev/null && [ -f "${d}power1_input" ]; then
            awk '{printf "  GPU hwmon power: %.2fW\n", $1/1000000}' "${d}power1_input"
        fi
    done
fi

section "Power — CPU RAPL (requires root)"
if [ -r /sys/class/powercap/intel-rapl:0/energy_uj ]; then
    e1=$(cat /sys/class/powercap/intel-rapl:0/energy_uj)
    sleep 1
    e2=$(cat /sys/class/powercap/intel-rapl:0/energy_uj)
    echo "  CPU package-0: $(echo "scale=2; ($e2-$e1)/1000000" | bc)W  (1s sample)"
elif [ "$(id -u)" != "0" ]; then
    echo "  (run as root to read RAPL CPU package power)"
fi

echo
