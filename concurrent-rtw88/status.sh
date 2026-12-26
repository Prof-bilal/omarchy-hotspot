#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"

echo "=== kernel ==="
uname -r

echo
echo "=== PCI wifi ==="
lspci -nnk 2>/dev/null | grep -A3 -E 'Network controller|Wireless' || true

echo
echo "=== loaded Realtek wifi modules ==="
lsmod | grep -E '^rtw' || echo "(none)"

echo
echo "=== driver bound to first wifi iface ==="
for iface in /sys/class/net/*/wireless; do
  dev=$(basename "$(dirname "$iface")")
  if [[ -e /sys/class/net/$dev/device/driver ]]; then
    echo -n "$dev → "
    readlink -f "/sys/class/net/$dev/device/driver"
  fi
done

echo
echo "=== interface combinations ==="
phy=$(iw dev 2>/dev/null | awk '/wiphy/{print "phy"$2; exit}')
if [[ -n "${phy:-}" ]]; then
  iw phy "$phy" info 2>/dev/null | grep -A8 -E 'valid interface combinations|interface combinations' || true
else
  iw phy 2>/dev/null | grep -A8 -E 'valid interface combinations|interface combinations' || echo "(iw phy failed)"
fi

echo
echo "=== experiment ==="
if [[ -f /etc/modprobe.d/abullah-rtw88-concurrent.conf ]] || [[ -f /etc/modprobe.d/rtw88.conf ]]; then
  echo "blacklist: ACTIVE"
else
  echo "blacklist: inactive (stock driver on next boot)"
fi
if command -v dkms >/dev/null; then
  dkms status 2>/dev/null | grep rtw88 || echo "dkms: rtw88 not installed"
else
  echo "dkms: not installed"
fi
[[ -d "$ROOT/rtw88/.git" ]] && echo "source: $ROOT/rtw88" || echo "source: not cloned yet (enable.sh will clone)"

echo
echo "=== wifi link ==="
nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null | grep wifi || true
