#!/usr/bin/env bash
# apply_persistent.sh — Install permanent power optimizations.
# Creates: udev rules, sysctl config, GRUB kernel params.
# Must be run as root: sudo bash apply_persistent.sh
# Requires one reboot (for GRUB params to take effect).

set -euo pipefail

ok()   { echo "  [OK]  $*"; }
skip() { echo "  [--]  $*"; }
info() { echo "  [>>]  $*"; }
warn() { echo "  [!!]  $*"; }

echo
echo "══════════════════════════════════════════════════"
echo "  Ryzen Power Optimization — Persistent Install"
echo "══════════════════════════════════════════════════"

# ── 1. sysctl: NMI watchdog + dirty writeback ──────────────────────────────────
echo
info "1/5  Installing sysctl config → /etc/sysctl.d/80-ryzen-power.conf"

cat > /etc/sysctl.d/80-ryzen-power.conf << 'EOF'
# Ryzen power optimization
# Disable NMI watchdog (saves ~0.5W, reduces interrupts)
kernel.nmi_watchdog = 0

# Increase dirty writeback interval to 60s (reduces disk wakeups)
vm.dirty_writeback_centisecs = 6000
EOF

sysctl -p /etc/sysctl.d/80-ryzen-power.conf
ok "sysctl config installed and applied"

# ── 2. udev: PCI runtime power management ─────────────────────────────────────
echo
info "2/5  Installing udev rules → /etc/udev/rules.d/40-ryzen-pci-pm.rules"

cat > /etc/udev/rules.d/40-ryzen-pci-pm.rules << 'EOF'
# Enable runtime power management for all PCI devices
SUBSYSTEM=="pci", ATTR{power/control}="auto"
SUBSYSTEM=="ata_port", KERNEL=="ata*", ATTR{device/power/control}="auto"
EOF

udevadm control --reload-rules
udevadm trigger --subsystem-match=pci
ok "PCI runtime PM udev rules installed"

# ── 3. udev: AMDGPU power profile on boot ─────────────────────────────────────
echo
info "3/5  Installing udev rule → /etc/udev/rules.d/41-amdgpu-power.rules"

cat > /etc/udev/rules.d/41-amdgpu-power.rules << 'EOF'
# AMDGPU: keep dynamic power management (auto) at boot
ACTION=="add", SUBSYSTEM=="drm", DRIVERS=="amdgpu", \
    ATTR{device/power_dpm_force_performance_level}="auto"
EOF

udevadm control --reload-rules
ok "AMDGPU udev rule installed"

# ── 4. GRUB: pcie_aspm=powersupersave kernel param ────────────────────────────
echo
info "4/5  Adding kernel parameters to GRUB"

GRUB_FILE=/etc/default/grub
GRUB_BACKUP="${GRUB_FILE}.bak.$(date +%Y%m%d_%H%M%S)"

# New params to add
NEW_PARAMS="pcie_aspm.policy=powersupersave nmi_watchdog=0"

# Read current default cmdline
current=$(grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$GRUB_FILE" | cut -d'"' -f2)

# Check if already added
if echo "$current" | grep -q "pcie_aspm.policy=powersupersave"; then
    skip "pcie_aspm.policy already in GRUB cmdline"
else
    cp "$GRUB_FILE" "$GRUB_BACKUP"
    ok "Backed up GRUB config to $GRUB_BACKUP"

    new_cmdline="${current} ${NEW_PARAMS}"
    # Trim leading/trailing spaces
    new_cmdline=$(echo "$new_cmdline" | sed 's/^ *//;s/ *$//')

    sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${new_cmdline}\"|" "$GRUB_FILE"
    ok "Updated GRUB_CMDLINE_LINUX_DEFAULT → \"${new_cmdline}\""

    update-grub 2>&1 | grep -E "Generating|Found|done" | sed 's/^/    /' || true
    ok "GRUB updated — reboot required for ASPM change to take effect"
fi

# ── 5. systemd service: set EPP to power at every boot ────────────────────────
echo
info "5/6  Installing systemd service for persistent EPP setting"

# Note: power-profiles-daemon is active; we create a service that runs AFTER
# it starts and overrides EPP to 'power' (most aggressive saving).
# PPD will still manage dynamic switching, but with a lower baseline.
cat > /etc/systemd/system/ryzen-epp-power.service << 'EOF'
[Unit]
Description=Set AMD CPU Energy Performance Preference to power
After=power-profiles-daemon.service
Wants=power-profiles-daemon.service

[Service]
Type=oneshot
ExecStart=/bin/bash -c '\
    if command -v powerprofilesctl > /dev/null 2>&1; then \
        powerprofilesctl set power-saver; \
    else \
        for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do \
            echo power > "$f"; \
        done; \
    fi'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable ryzen-epp-power.service
systemctl start ryzen-epp-power.service
ok "ryzen-epp-power.service installed and started"

# ── 6. Disable display manager — critical for headless servers ───────────────
echo
info "6/6  Disabling display manager (GDM) — headless server optimization"

if systemctl is-enabled gdm &>/dev/null || systemctl is-active gdm &>/dev/null; then
    systemctl disable gdm 2>/dev/null || true
    systemctl stop gdm 2>/dev/null   || true
    systemctl set-default multi-user.target
    ok "GDM disabled; default target set to multi-user.target"
    ok "GPU compositor (mutter-x11-frame/Xwayland) will no longer run at boot"
    warn "If you ever need a GUI, run: sudo systemctl start gdm"
elif systemctl get-default | grep -q graphical; then
    systemctl set-default multi-user.target
    ok "Switched default target to multi-user.target (GDM was already inactive)"
else
    skip "GDM already disabled / target already multi-user"
fi

echo
echo "══════════════════════════════════════════════════"
echo "  Persistent changes installed:"
echo "    /etc/sysctl.d/80-ryzen-power.conf"
echo "    /etc/udev/rules.d/40-ryzen-pci-pm.rules"
echo "    /etc/udev/rules.d/41-amdgpu-power.rules"
echo "    /etc/systemd/system/ryzen-epp-power.service"
echo "    /etc/default/grub (ASPM — needs reboot)"
echo "    GDM disabled + multi-user.target (no display compositor)"
echo
echo "  REBOOT REQUIRED for ASPM change to fully apply."
echo "══════════════════════════════════════════════════"
echo
