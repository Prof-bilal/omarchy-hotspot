#!/usr/bin/env bash
# Temporary in-memory driver swap (no DKMS). Reboot always restores stock.
# Prefer enable.sh for a lasting setup; this is for a quick probe.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
MODDIR="$ROOT/rtw88"
LOG="$ROOT/try-live.log"
HELPER="$ROOT/_try-live-helper.sh"

if [[ ! -d "$MODDIR/.git" ]]; then
  echo "Cloning rtw88…"
  git clone --depth 1 https://github.com/lwfinger/rtw88.git "$MODDIR"
fi

need=(rtw_core.ko rtw_pci.ko rtw_8821c.ko rtw_8821ce.ko)
for m in "${need[@]}"; do
  [[ -f "$MODDIR/$m" ]] || { make -C "$MODDIR" -j"$(nproc)"; break; }
done

cat >"$HELPER" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
MODE="${1:?mode}"
ROOT="${2:?root}"
MODDIR="$ROOT/rtw88"
LOG="$ROOT/try-live.log"
exec >>"$LOG" 2>&1
echo "==== $(date -Is) mode=$MODE ===="

if [[ "$MODE" == "restore" ]]; then
  for m in rtw_8821ce rtw_8821c rtw_pci rtw_core; do
    lsmod | grep -q "^${m} " && rmmod "$m" || true
  done
  modprobe rtw88_8821ce || true
  sleep 1
  nmcli radio wifi on || true
  echo "Stock restore done."
  exit 0
fi

nmcli radio wifi off || true
sleep 1
for m in rtw88_8821ce rtw88_8821c rtw88_pci rtw88_core; do
  lsmod | grep -q "^${m} " && rmmod "$m"
done
insmod "$MODDIR/rtw_core.ko"
insmod "$MODDIR/rtw_pci.ko"
insmod "$MODDIR/rtw_8821c.ko"
insmod "$MODDIR/rtw_8821ce.ko"
sleep 2
nmcli radio wifi on || true
sleep 3
phy=$(iw dev 2>/dev/null | awk '/wiphy/{print "phy"$2; exit}')
iw phy "$phy" info 2>/dev/null | grep -A8 -E 'valid interface combinations|interface combinations' || true
nmcli device status || true
# Reconnect is left to NetworkManager / the user after the radio comes back.
CHAN=$(iw dev 2>/dev/null | sed -n 's/.*channel \([0-9]\+\).*/\1/p' | head -1)
CHAN=${CHAN:-6}
if command -v create_ap >/dev/null; then
  timeout 15s create_ap -c "$CHAN" --freq-band 2.4 \
    "$(iw dev | awk '/Interface/{print $2; exit}')" \
    "$(iw dev | awk '/Interface/{print $2; exit}')" \
    OmarchyConcurrentTest 'TestPass1234' || true
fi
echo "==== try-live done; experimental driver still loaded ===="
EOS
chmod +x "$HELPER"

if [[ "${1:-}" == "--restore" ]]; then
  cmd=("$HELPER" restore "$ROOT")
  command -v omarchy-shell >/dev/null && \
    omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "Restore stock Wi-Fi driver"
  pkexec "${cmd[@]}"
  "$ROOT/status.sh"
  exit 0
fi

echo "Temporary swap — undo with: $0 --restore   OR reboot"
cmd=("$HELPER" swap "$ROOT")
command -v omarchy-shell >/dev/null && \
  omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "Temporary concurrent Wi-Fi driver probe"
pkexec "${cmd[@]}"
tail -40 "$LOG" || true
"$ROOT/status.sh"
