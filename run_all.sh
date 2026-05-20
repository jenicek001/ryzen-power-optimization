#!/usr/bin/env bash
# run_all.sh — Run full Ryzen power optimization: status → runtime → persistent → verify.
# Usage: sudo bash run_all.sh

set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo
echo "╔══════════════════════════════════════════════════╗"
echo "║   Ryzen Power Optimization — Full Run            ║"
echo "╚══════════════════════════════════════════════════╝"

echo
echo "━━━ BEFORE ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
bash "$DIR/status.sh"

echo
echo "━━━ APPLYING RUNTIME CHANGES ━━━━━━━━━━━━━━━━━━━━━"
bash "$DIR/apply_runtime.sh"

echo
echo "━━━ INSTALLING PERSISTENT CHANGES ━━━━━━━━━━━━━━━━"
bash "$DIR/apply_persistent.sh"

echo
echo "━━━ AFTER ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
bash "$DIR/status.sh"

echo
echo "━━━ GPU POWER (rocm-smi) ━━━━━━━━━━━━━━━━━━━━━━━━━"
if command -v rocm-smi &>/dev/null; then
    rocm-smi --showpower 2>/dev/null || rocm-smi -P 2>/dev/null || true
else
    echo "  rocm-smi not in PATH"
fi

echo
echo "╔══════════════════════════════════════════════════╗"
echo "║  Done. Please REBOOT for ASPM to fully apply.   ║"
echo "║  After reboot, run: bash status.sh              ║"
echo "╚══════════════════════════════════════════════════╝"
echo
