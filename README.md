# Omarchy Hotspot

One-click Wi‑Fi hotspot for [Omarchy](https://omarchy.org/) — a bar widget that shares your internet with phones and laptops.

<p align="center">
  <strong>Stay online on Wi‑Fi and share at the same time</strong> when your card supports it<br/>
  — or share over ethernet / USB tether on any machine.
</p>

## Install (Omarchy)

```bash
git clone https://github.com/Prof-bilal/omarchy-hotspot.git
cd omarchy-hotspot
chmod +x scripts/*.sh concurrent-rtw88/*.sh
./scripts/install.sh
```

Approve the password prompts (packages + polkit). When it finishes, a **Hotspot** icon appears on the bar (right side).

### Use it

1. Click the hotspot icon  
2. Set network name + password (8+ characters)  
3. **Start sharing**  
4. Join from your phone  

### Uninstall

```bash
./scripts/uninstall.sh
```

---

## How sharing works

| Your setup | What happens |
|------------|----------------|
| **Ethernet or USB phone tether** plugged in | Wi‑Fi becomes the hotspot. Works on almost every PC. |
| **Wi‑Fi only**, card supports concurrent AP+STA | Stays on your Wi‑Fi and shares it (`create_ap`). Same channel. |
| **Wi‑Fi only**, card does **not** support concurrent mode | Plugin blocks start (would leave phones with no internet). Use ethernet, USB tether, a USB Wi‑Fi dongle, or the optional RTL8821CE driver kit below. |

Check your card:

```bash
iw phy | grep -A8 'valid interface combinations'
```

You want a line like `#{ managed } <= 1, #{ AP ...`. If you see `interface combinations are not supported`, you need ethernet/dongle/driver kit.

---

## Optional: RTL8821CE concurrent driver

Some Omarchy laptops use **Realtek RTL8821CE** (`10ec:c821`). Stock `rtw88` often hides concurrent mode. This repo includes an **isolated DKMS kit** that unlocks it.

```bash
# only if lspci shows RTL8821CE AND combinations are "not supported"
./concurrent-rtw88/status.sh
./concurrent-rtw88/enable.sh
# reboot, then use the bar hotspot as usual

# undo anytime
./concurrent-rtw88/disable.sh   # then reboot
```

Details: [`concurrent-rtw88/README.md`](concurrent-rtw88/README.md).

> Stock kernel modules stay on disk. `disable.sh` + reboot restores Omarchy’s normal Wi‑Fi driver.

---

## What gets installed

| Piece | Where |
|-------|--------|
| Bar plugin `abullah.hotspot` | `~/.config/omarchy/plugins/abullah.hotspot/` |
| `create_ap` (if missing) | `/usr/bin/create_ap` |
| `hostapd`, `dnsmasq` | system packages |
| Polkit rule | allows the bar to start `create_ap` without a password every click |

---

## Requirements

- Omarchy (Arch + Hyprland + Omarchy shell)
- Wi‑Fi adapter that supports **AP mode** (`iw list` → `Supported interface modes` → `AP`)
- For Wi‑Fi→Wi‑Fi share: concurrent AP+STA **or** the RTL8821CE kit above

---

## Repo layout

```text
omarchy-hotspot/
├── scripts/install.sh          # one-shot installer
├── scripts/uninstall.sh
├── plugin/abullah.hotspot/     # Omarchy shell bar plugin
├── polkit/                     # passwordless create_ap for active session
└── concurrent-rtw88/           # optional RTL8821CE DKMS helper
```

---

## Troubleshooting

**“Wi-Fi share ready” never appears**  
→ Card has no concurrent mode. Plug ethernet/USB tether, or run the RTL8821CE kit if that is your chip.

**Phone joins but no internet**  
→ You started an AP without an upstream. Stop the hotspot, connect this PC to internet first, then start again.

**Channel / “not compatible with channels”**  
→ Prefer **2.4 GHz** or Auto. Concurrent share must match the channel of the network you are already on.

**After `enable.sh` Wi‑Fi is gone**  
```bash
./concurrent-rtw88/disable.sh && reboot
```

---

## Credits

- Hotspot plumbing: [`create_ap` / linux-wifi-hotspot](https://github.com/lakinduakash/linux-wifi-hotspot)
- Concurrent Realtek driver source: [`lwfinger/rtw88`](https://github.com/lwfinger/rtw88)
- Desktop: [Omarchy](https://omarchy.org/)

## License

MIT — see [LICENSE](LICENSE).
