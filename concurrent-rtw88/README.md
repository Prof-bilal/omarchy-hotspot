# Optional: concurrent Wi‑Fi driver for RTL8821CE

Stock Omarchy/kernel `rtw88` often reports:

```text
interface combinations are not supported
```

on **Realtek RTL8821CE**. Without concurrent AP+STA you cannot stay on Wi‑Fi
and run a hotspot on the same card.

This kit installs an out-of-tree [lwfinger/rtw88](https://github.com/lwfinger/rtw88)
build via **DKMS** that advertises:

```text
#{ managed } <= 1, #{ AP, P2P-client, P2P-GO } <= 1, total <= 2, #channels <= 1
```

## Safety

| Action | Effect |
|--------|--------|
| `./enable.sh` | DKMS install + blacklist stock `rtw88_*` → **reboot** |
| `./disable.sh` | Remove DKMS + blacklist → **reboot** restores stock |
| Reboot with kit disabled | Always back to Omarchy’s in-kernel driver |

Stock modules stay on disk under `/lib/modules/.../kernel/.../rtw88/`.

## Who needs this?

Only if:

1. `lspci -nnk | grep -A3 Network` shows **RTL8821CE** / `10ec:c821`
2. `iw phy | grep combinations` says combinations are **not supported**
3. You want Wi‑Fi → Wi‑Fi sharing (no ethernet)

If `iw phy` already shows `managed` + `AP` together, **skip this kit**.

## Usage

```bash
cd concurrent-rtw88
./status.sh      # chip + current driver
./enable.sh      # install (needs reboot)
# after reboot:
./status.sh      # should show valid interface combinations
./disable.sh     # undo (needs reboot)
```

## Limits

- Hotspot must use the **same channel** as your upstream Wi‑Fi.
- Throughput is shared (one radio).
- Other Realtek chips may or may not work — this was verified on RTL8821CE.
