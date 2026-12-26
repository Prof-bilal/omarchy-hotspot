#!/usr/bin/env bash
# Remove the Omarchy Hotspot plugin and polkit helper.
# Does NOT remove hostapd/dnsmasq/create_ap packages (shared tools).
# Does NOT remove the concurrent rtw88 DKMS kit — run concurrent-rtw88/disable.sh for that.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN_DST="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/abullah.hotspot"
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/abullah.hotspot"

echo "==> Stopping any running hotspot"
if [[ -x "$PLUGIN_DST/hotspot.py" ]]; then
  python3 "$PLUGIN_DST/hotspot.py" stop >/dev/null 2>&1 || true
fi
if command -v create_ap >/dev/null; then
  pkexec create_ap --stop wlp1s0 >/dev/null 2>&1 || true
  pkexec create_ap --list-running 2>/dev/null | awk '{print $1}' | while read -r id; do
    [[ -n "$id" ]] && pkexec create_ap --stop "$id" >/dev/null 2>&1 || true
  done
fi

echo "==> Removing bar plugin"
if command -v omarchy >/dev/null; then
  omarchy bar drop abullah.hotspot 2>/dev/null || true
fi
rm -rf "$PLUGIN_DST"
rm -rf "$STATE_DIR"

echo "==> Removing polkit policy"
if command -v omarchy-shell >/dev/null; then
  omarchy-shell -q omarchy.polkit expect "remove create_ap polkit policy" \
    "Omarchy Hotspot uninstall removes its polkit rule"
fi
pkexec bash -c "
rm -f /usr/share/polkit-1/actions/org.abullah.create-ap.policy
rm -f /usr/share/polkit-1/rules.d/90-abullah-create-ap.rules
" 2>/dev/null || true

echo
echo "Plugin removed."
echo "If you enabled the RTL8821CE concurrent driver, also run:"
echo "  $ROOT/concurrent-rtw88/disable.sh && reboot"
