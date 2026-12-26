#!/usr/bin/env bash
# Install Omarchy Hotspot bar plugin + create_ap + polkit helper.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN_SRC="$ROOT/plugin/abullah.hotspot"
PLUGIN_DST="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/abullah.hotspot"

echo "==> Omarchy Hotspot installer"
echo "    repo: $ROOT"
echo

if [[ ! -d "$PLUGIN_SRC" ]]; then
  echo "error: plugin sources missing at $PLUGIN_SRC" >&2
  exit 1
fi

# --- dependencies -----------------------------------------------------------
need_pacman=()
command -v hostapd >/dev/null || need_pacman+=(hostapd)
command -v dnsmasq >/dev/null || need_pacman+=(dnsmasq)
command -v create_ap >/dev/null || true

if ((${#need_pacman[@]})); then
  echo "==> Installing packages: ${need_pacman[*]}"
  if command -v omarchy-shell >/dev/null; then
    omarchy-shell -q omarchy.polkit expect "pacman -S --needed --noconfirm ${need_pacman[*]}" \
      "Omarchy Hotspot needs hostapd/dnsmasq"
  fi
  pkexec pacman -S --needed --noconfirm "${need_pacman[@]}"
fi

if ! command -v create_ap >/dev/null; then
  echo "==> Installing create_ap (CLI from linux-wifi-hotspot)"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  git clone --depth 1 --branch v5.0.0 https://github.com/lakinduakash/linux-wifi-hotspot.git "$tmp/lwh"
  if command -v omarchy-shell >/dev/null; then
    omarchy-shell -q omarchy.polkit expect "make -C $tmp/lwh install-cli-only" \
      "Omarchy Hotspot installs create_ap"
  fi
  pkexec make -C "$tmp/lwh" install-cli-only
  trap - EXIT
  rm -rf "$tmp"
fi

# --- polkit (passwordless create_ap for active session) ---------------------
echo "==> Installing polkit policy for create_ap"
if command -v omarchy-shell >/dev/null; then
  omarchy-shell -q omarchy.polkit expect "install create_ap polkit policy" \
    "Omarchy Hotspot installs a polkit rule so the bar can start the hotspot"
fi
pkexec bash -c "
set -e
install -Dm644 '$ROOT/polkit/org.abullah.create-ap.policy' \
  /usr/share/polkit-1/actions/org.abullah.create-ap.policy
install -Dm644 '$ROOT/polkit/90-abullah-create-ap.rules' \
  /usr/share/polkit-1/rules.d/90-abullah-create-ap.rules
"

# --- plugin -----------------------------------------------------------------
echo "==> Installing bar plugin → $PLUGIN_DST"
mkdir -p "$(dirname "$PLUGIN_DST")"
rm -rf "$PLUGIN_DST"
cp -a "$PLUGIN_SRC" "$PLUGIN_DST"
chmod +x "$PLUGIN_DST/hotspot.py"

# --- bar --------------------------------------------------------------------
if command -v omarchy >/dev/null; then
  echo "==> Putting abullah.hotspot on the bar (right)"
  omarchy bar put abullah.hotspot --section right 2>/dev/null \
    || omarchy bar put abullah.hotspot 2>/dev/null \
    || echo "    (open Omarchy menu → bar settings if the icon is missing)"
  omarchy-shell shell reloadPlugins 2>/dev/null || true
fi

echo
echo "Done."
echo
echo "  Click the hotspot icon on the bar to share your connection."
echo
echo "Hardware notes"
echo "  • Ethernet / USB tether  → works on almost every machine"
echo "  • Wi-Fi → Wi-Fi share    → needs concurrent AP+STA on your card"
echo "    Check:  iw phy | grep -A5 'valid interface combinations'"
echo "  • RTL8821CE without concurrent support → optional driver kit:"
echo "      $ROOT/concurrent-rtw88/enable.sh"
echo "    Undo:   $ROOT/concurrent-rtw88/disable.sh   (then reboot)"
echo
echo "Uninstall:  $ROOT/scripts/uninstall.sh"
