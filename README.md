# Ryzen Mobile Power Optimization (Linux)

Reduce idle package power on AMD Ryzen Mobile / APU systems from **~20+ W down to ~5–7 W**
using only kernel tunables — no undervolting, no hardware mods.

---

## System Under Test

| Property | Value |
|---|---|
| Machine | GMKTec Mini PC |
| OS | Ubuntu 24.04.4 LTS (Noble Numbat) |
| Kernel | 6.14.0-33-generic |
| CPU scaling driver | `amd-pstate-epp` (active/EPP mode) |
| Measured with | `rocm-smi --showpower` (Socket Graphics Package Power) |

---

## Problem

`rocm-smi` reported **~23 W** idle package power. The electrical grid measurement
confirmed this matched real consumption. For a mini PC used as a low-load server/desktop,
this is 3–5× higher than it should be.

---

## Root Cause Analysis

### What was already working (out of the box)
| Setting | Value | Notes |
|---|---|---|
| CPU scaling driver | `amd-pstate-epp` | Correct; enabled in Ubuntu 24.04 by default |
| CPU governor | `powersave` | Correct |
| Audio power save | `power_save=1` | Already set |
| USB autosuspend | `2s` | Already enabled |
| AMDGPU perf level | `auto` | Correct |

### What was NOT set (causing high idle)
| Setting | Default | Optimal | Impact |
|---|---|---|---|
| EPP (Energy Performance Preference) | `balance_performance` | `power` | **High** — CPU doesn't drop to deepest idle states |
| PCIe ASPM policy | `default` | `powersupersave` | **High** — PCIe links stay active, each drawing ~0.5–1 W |
| PCI Runtime Power Management | 26/45 devices `on` | all `auto` | **High** — idle PCI endpoints never power-gate |
| NMI watchdog | `1` (enabled) | `0` | Medium — generates periodic NMI interrupts, prevents deep C-states |
| VM dirty writeback | `500cs` (5 s) | `6000cs` (60 s) | Low — unnecessary disk wakeups |

### Key insight: EPP + ASPM are the two biggest levers
- **EPP `balance_performance`** tells the CPU firmware it should be biased toward
  performance even at idle. Switching to `power` lets the hardware enter PC6/PC10
  deep package C-states.
- **ASPM `default`** defers to the firmware/BIOS ASPM negotiation. Many BIOSes
  leave ASPM partly disabled. Forcing `powersupersave` enables L1.2 sub-states on
  all PCIe links that support it, which is the dominant saving on APU platforms
  where the SoC has many internal PCIe endpoints.
- **PCI Runtime PM**: 26 of 45 PCI devices were stuck in `on` mode. Setting them
  to `auto` allows the kernel to suspend idle endpoints after a timeout.

---

## Measured Results

| State | Package Power (rocm-smi) |
|---|---|
| Before (all defaults) | **~23 W** |
| After runtime changes | **~6 W** |
| Reduction | **~73%** |

ASPM `powersupersave` was applied at runtime via sysfs (`powersupersave` already
listed as available). After a reboot with the kernel parameter
`pcie_aspm.policy=powersupersave`, an additional ~0.5–1 W reduction is expected
as ASPM is negotiated from firmware init time.

---

## Files in This Repository

| File | Purpose |
|---|---|
| `status.sh` | Read-only diagnostic — shows all power-relevant settings + live rocm-smi reading. Run before/after to compare. |
| `apply_runtime.sh` | Applies all optimizations **immediately** via sysfs/sysctl. **No files modified. Reverts on reboot.** Use this to test first. |
| `apply_persistent.sh` | Installs persistent changes: udev rules, sysctl drop-in, systemd service, GRUB kernel params. Requires one reboot for ASPM param. |
| `run_all.sh` | Convenience wrapper: runs status → runtime → persistent → status again. |

---

## Usage

### 1. Test first (no permanent changes)

```bash
# Baseline reading
bash status.sh

# Apply runtime changes — reverts on reboot
sudo bash apply_runtime.sh

# Measure after ~5s (wait for C-states to settle)
sleep 5 && rocm-smi --showpower
```

### 2. Make permanent (after confirming stability)

```bash
sudo bash apply_persistent.sh

# Then reboot for ASPM kernel param to take effect
sudo reboot
```

### 3. Verify after reboot

```bash
bash status.sh
rocm-smi --showpower
```

---

## What `apply_persistent.sh` Installs

### `/etc/sysctl.d/80-ryzen-power.conf`
```ini
kernel.nmi_watchdog = 0
vm.dirty_writeback_centisecs = 6000
```

### `/etc/udev/rules.d/40-ryzen-pci-pm.rules`
```
SUBSYSTEM=="pci", ATTR{power/control}="auto"
SUBSYSTEM=="ata_port", KERNEL=="ata*", ATTR{device/power/control}="auto"
```

### `/etc/udev/rules.d/41-amdgpu-power.rules`
```
ACTION=="add", SUBSYSTEM=="drm", DRIVERS=="amdgpu", \
    ATTR{device/power_dpm_force_performance_level}="auto"
```

### `/etc/systemd/system/ryzen-epp-power.service`
Runs at boot (after `power-profiles-daemon`) and sets the PPD profile to
`power-saver`, which in turn sets EPP to `power` on all cores via the
`amd-pstate-epp` driver.

### `/etc/default/grub` (modified)
Appends to `GRUB_CMDLINE_LINUX_DEFAULT`:
```
pcie_aspm.policy=powersupersave nmi_watchdog=0
```

---

## Further Tuning (not applied here)

| Technique | Potential saving | Risk |
|---|---|---|
| `amdgpu.ppfeaturemask` tune (enable GFXOFF) | ~1 W | Some systems have idle crashes with GFXOFF — test carefully |
| RyzenAdj: lower stapm/fast/slow limits | 1–3 W | May throttle burst performance |
| Disable unused PCIe devices in BIOS (e.g. unused M.2 slots) | ~0.5 W/slot | Safe if slots truly unused |
| Kernel `amd_pstate=guided` mode | Marginal | Changes scheduler hints, minimal idle impact |
| `powertop --auto-tune` | ~0.5 W | Can break USB devices; prefer explicit rules |

---

## References

- [ArchWiki: Power management](https://wiki.archlinux.org/title/Power_management)
- [ArchWiki: AMDGPU](https://wiki.archlinux.org/title/AMDGPU)
- [ArchWiki: TLP](https://wiki.archlinux.org/title/TLP)
- [TLP Processor settings](https://linrunner.de/tlp/settings/processor.html)
- [amd-pstate kernel driver docs](https://docs.kernel.org/admin-guide/pm/amd-pstate.html)
- [Linux PCIe ASPM docs](https://wireless.docs.kernel.org/en/latest/en/users/documentation/aspm.html)
