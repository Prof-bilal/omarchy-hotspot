#!/usr/bin/env bash
# Persist concurrent-capable rtw88 via DKMS + blacklist stock modules.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/rtw88"
MARKER=/etc/modprobe.d/abullah-rtw88-concurrent.conf

echo "This installs out-of-tree rtw88 (lwfinger) via DKMS and blacklists"
echo "the stock in-kernel rtw88_* modules. After reboot, Wi-Fi uses the"
echo "experimental driver (needed for Wi-Fi→Wi-Fi hotspot on RTL8821CE)."
echo
echo "Undo anytime:  $ROOT/disable.sh && reboot"
echo

# deps
if ! command -v dkms >/dev/null; then
  echo "==> Installing dkms"
  if command -v omarchy-shell >/dev/null; then
    omarchy-shell -q omarchy.polkit expect "pacman -S --needed --noconfirm dkms" \
      "Omarchy Hotspot concurrent kit needs DKMS"
  fi
  pkexec pacman -S --needed --noconfirm dkms
fi

hdr="linux-headers"
# Prefer matching running kernel headers on Omarchy
if pacman -Q linux-omarchy-headers &>/dev/null; then
  :
elif pacman -Q "linux-headers" &>/dev/null; then
  :
else
  echo "warning: install kernel headers matching $(uname -r) if the build fails"
fi

if [[ ! -d "$SRC/.git" ]]; then
  echo "==> Cloning https://github.com/lwfinger/rtw88"
  git clone --depth 1 https://github.com/lwfinger/rtw88.git "$SRC"
fi

echo "==> Building (smoke check)"
make -C "$SRC" -j"$(nproc)"

if command -v omarchy-shell >/dev/null; then
  omarchy-shell -q omarchy.polkit expect "dkms add/install rtw88 + blacklist" \
    "Omarchy Hotspot enables an isolated concurrent Wi-Fi driver via DKMS"
fi

pkexec bash -c "
set -euo pipefail
SRC='$SRC'
MARKER='$MARKER'
rm -rf /usr/src/rtw88-0.6
mkdir -p /usr/src/rtw88-0.6
cp -a \"\$SRC\"/. /usr/src/rtw88-0.6/
# drop built objects from the copy to keep source clean for DKMS
make -C /usr/src/rtw88-0.6 clean >/dev/null 2>&1 || true
install -Dm644 \"\$SRC/rtw88.conf\" \"\$MARKER\"
install -Dm644 \"\$SRC/rtw88.conf\" /etc/modprobe.d/rtw88.conf
dkms remove -m rtw88 -v 0.6 --all 2>/dev/null || true
dkms add -m rtw88 -v 0.6
dkms install -m rtw88 -v 0.6 --force
dkms status | grep rtw88 || true
echo
echo 'DKMS install finished. Reboot to load the experimental driver.'
echo 'Then run: $ROOT/status.sh'
"
