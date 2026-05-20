#!/usr/bin/env bash
# apply_runtime.sh — Apply all power optimizations immediately (no reboot needed).
# Must be run as root: sudo bash apply_runtime.sh

set -euo pipefail

ok()   { echo "  [OK]  $*"; }
skip() { echo "  [--]  $*"; }
info() { echo "  [>>]  $*"; }

echo
echo "══════════════════════════════════════════════════"
echo "  Ryzen Power Optimization — Runtime Apply"
echo "══════════════════════════════════════════════════"

# ── 1. Power Profiles Daemon → power-saver ────────────────────────────────────
echo
info "1/6  Setting power-profiles-daemon to power-saver"
if command -v powerprofilesctl &>/dev/null; then
    powerprofilesctl set power-saver
    ok "PPD profile = $(powerprofilesctl get)"
    # PPD sets EPP automatically; show result
    epp=$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo "N/A")
    ok "EPP is now: $epp"
else
    # Fallback: set EPP directly
    skip "power-profiles-daemon not found, setting EPP directly"
    for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
        echo power > "$f"
    done
    ok "EPP set to 'power' on all cores"
fi

# ── 2. PCIe ASPM → powersupersave ─────────────────────────────────────────────
echo
info "2/6  Setting PCIe ASPM policy to powersupersave"
if echo powersupersave > /sys/module/pcie_aspm/parameters/policy 2>/dev/null; then
    ok "ASPM = $(cat /sys/module/pcie_aspm/parameters/policy)"
else
    skip "ASPM policy write failed (may need pcie_aspm=force kernel param)"
fi

# ── 3. PCI Runtime Power Management → auto ────────────────────────────────────
echo
info "3/6  Setting all PCI devices to runtime autosuspend"
count=0
for dev in /sys/bus/pci/devices/*/power/control; do
    if echo auto > "$dev" 2>/dev/null; then
        count=$((count + 1))
    fi
done
ok "Set $count PCI devices to auto"

# ── 4. AMDGPU power profile → POWER_SAVING ────────────────────────────────────
echo
info "4/6  AMDGPU power settings"
GPU_PERF=/sys/class/drm/card0/device/power_dpm_force_performance_level
GPU_PROFILE=/sys/class/drm/card0/device/pp_power_profile_mode

if [ -f "$GPU_PERF" ]; then
    # Keep auto (best for APU — lets firmware manage clocks)
    echo auto > "$GPU_PERF"
    ok "GPU performance level = auto"
else
    skip "GPU sysfs not found"
fi

if [ -f "$GPU_PROFILE" ]; then
    # Profile 2 = POWER_SAVING
    echo manual > "$GPU_PERF"
    echo 2 > "$GPU_PROFILE"
    ok "GPU power profile = POWER_SAVING (2)"
fi

# ── 5. Disable NMI Watchdog ────────────────────────────────────────────────────
echo
info "5/6  Disabling NMI watchdog"
echo 0 > /proc/sys/kernel/nmi_watchdog
ok "nmi_watchdog = $(cat /proc/sys/kernel/nmi_watchdog)"

# ── 6. VM dirty writeback — increase interval ──────────────────────────────────
echo
info "6/6  Setting dirty writeback interval to 60s"
echo 6000 > /proc/sys/vm/dirty_writeback_centisecs
ok "dirty_writeback_centisecs = $(cat /proc/sys/vm/dirty_writeback_centisecs)"

echo
echo "══════════════════════════════════════════════════"
echo "  Runtime changes applied. Check rocm-smi for power."
echo "  Run apply_persistent.sh to survive reboots."
echo "══════════════════════════════════════════════════"
echo
