#!/usr/bin/env bash
# Remove DKMS experiment and blacklist so the next reboot uses stock Wi-Fi.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"

echo "This removes the experimental DKMS rtw88 and its blacklist."
echo "After reboot, Omarchy's stock in-kernel driver is used again."
echo

if command -v omarchy-shell >/dev/null; then
  omarchy-shell -q omarchy.polkit expect "dkms remove rtw88 + unblacklist" \
    "Omarchy Hotspot disables the experimental Wi-Fi driver"
fi

pkexec bash -c "
set -euo pipefail
dkms remove -m rtw88 -v 0.6 --all 2>/dev/null || true
rm -f /etc/modprobe.d/abullah-rtw88-concurrent.conf
rm -f /etc/modprobe.d/rtw88.conf
rm -rf /usr/src/rtw88-0.6
rm -rf /lib/modules/\$(uname -r)/updates/dkms/rtw88 2>/dev/null || true
# remove loose updates copies of rtw_*.ko if present
rm -f /lib/modules/\$(uname -r)/updates/dkms/rtw_*.ko* 2>/dev/null || true
depmod -a || true
echo 'Experiment disabled. Reboot now to load stock Wi-Fi.'
"
