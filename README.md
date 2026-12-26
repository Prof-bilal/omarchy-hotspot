# Omarchy Hotspot

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Plugin](https://img.shields.io/badge/plugin-abullah.hotspot%20v1.2.0-teal.svg)](plugin/abullah.hotspot/manifest.json)
[![Omarchy](https://img.shields.io/badge/desktop-Omarchy-black.svg)](https://omarchy.org/)

One-click Wi‑Fi hotspot for [Omarchy](https://omarchy.org/) — a bar widget that shares this computer’s internet with phones and laptops.

<p align="center">
  <img src="docs/assets/hotspot-panel.png" alt="Omarchy Hotspot panel — Wi-Fi share ready" width="420"/>
</p>

<p align="center">
  <img src="docs/assets/bar.png" alt="Omarchy top bar with Hotspot widget installed" width="100%"/>
</p>

**Stay on Wi‑Fi and share at the same time** when your card supports concurrent AP+STA — or share over ethernet / USB tether on almost any machine.

---

## Install

**Prerequisites (Omarchy / Arch):** `git`, `pkexec` (polkit), and a Wi‑Fi adapter. The installer pulls the rest.

```bash
git clone https://github.com/Prof-bilal/omarchy-hotspot.git
cd omarchy-hotspot
chmod +x scripts/*.sh concurrent-rtw88/*.sh
./scripts/install.sh
```

What `install.sh` does (from the script):

1. Installs **hostapd** and **dnsmasq** via `pacman` if missing  
2. Installs **create_ap** from [linux-wifi-hotspot v5.0.0](https://github.com/lakinduakash/linux-wifi-hotspot) (`make install-cli-only`) if `create_ap` is not on `PATH`  
3. Installs the polkit policy so the bar can run `create_ap` without a password every click  
4. Copies `plugin/abullah.hotspot` → `~/.config/omarchy/plugins/abullah.hotspot/`  
5. Runs `omarchy bar put abullah.hotspot --section right` when `omarchy` is available  

Approve the polkit / password prompts when asked.

### First success

1. Click the **Hotspot** icon on the bar (right section by default).  
2. Set a network name and a password (at least 8 characters).  
3. Click **Start sharing**.  
4. Join from your phone.

### Uninstall

```bash
./scripts/uninstall.sh
```

Removes the plugin, bar entry, polkit rule, and `~/.local/share/abullah.hotspot` state.  
Does **not** remove `hostapd`, `dnsmasq`, or `create_ap` (shared system tools).  
Does **not** remove the optional RTL8821CE DKMS kit — see below.

---

## How sharing works

| Your setup | Behaviour |
|------------|-----------|
| **Ethernet or USB phone tether** connected | Wi‑Fi becomes the hotspot (`nmcli` AP). Works on almost every PC. |
| **Wi‑Fi only**, card supports concurrent AP+STA | Stays on your Wi‑Fi and shares it via `create_ap` (same channel). |
| **Wi‑Fi only**, no concurrent mode | Start is blocked (phones would join with no upstream). Use ethernet, USB tether, a USB Wi‑Fi dongle, or the RTL8821CE kit. |

Check your card:

```bash
iw phy | grep -A8 'valid interface combinations'
```

You want a line like `#{ managed } <= 1, #{ AP ...`.  
If you see `interface combinations are not supported`, you need ethernet, a dongle, or the driver kit below.

---

## Optional: RTL8821CE concurrent driver

Some Omarchy laptops use **Realtek RTL8821CE** (`10ec:c821`). Stock `rtw88` often reports that interface combinations are not supported. This repo ships an isolated **DKMS** helper that installs [lwfinger/rtw88](https://github.com/lwfinger/rtw88) and blacklists the in-kernel `rtw88_*` modules.

```bash
# Only if lspci shows RTL8821CE AND combinations are unsupported
./concurrent-rtw88/status.sh
./concurrent-rtw88/enable.sh
# reboot, then use the bar hotspot as usual

# Undo anytime
./concurrent-rtw88/disable.sh   # then reboot
```

Stock modules remain on disk. `disable.sh` + reboot restores Omarchy’s normal Wi‑Fi driver.  
Details: [`concurrent-rtw88/README.md`](concurrent-rtw88/README.md).

---

## CLI helper (optional)

The bar calls `hotspot.py`. You can use it from a terminal too:

```bash
PLUGIN=~/.config/omarchy/plugins/abullah.hotspot

python3 -B "$PLUGIN/hotspot.py" status
python3 -B "$PLUGIN/hotspot.py" start 'MyHotspot' 'at-least-8-chars' bg
python3 -B "$PLUGIN/hotspot.py" stop
python3 -B "$PLUGIN/hotspot.py" get-password
```

| Command | Arguments | Output |
|---------|-----------|--------|
| `status` | — | One JSON object (`ok`, `ap`, `mode`, `problem`, …) |
| `start` | `SSID` `PASSWORD` `[band]` | JSON status on success; `band` is `bg`, `a`, or omit/empty for auto |
| `stop` | — | JSON with `stopped` and fresh status |
| `get-password` | — | Raw password text (or empty line) |

`status` fields that matter for debugging: `mode` (`concurrent` \| `exclusive`), `concurrent_ap`, `create_ap`, `problem`, `ethernet_ready`.

---

## What gets installed

| Piece | Path |
|-------|------|
| Bar plugin `abullah.hotspot` v1.2.0 | `~/.config/omarchy/plugins/abullah.hotspot/` |
| Saved SSID/password prefs | `~/.local/share/abullah.hotspot/prefs.json` |
| `create_ap` (if missing) | `/usr/bin/create_ap` |
| Polkit action + rule | `/usr/share/polkit-1/actions/org.abullah.create-ap.policy`, `.../rules.d/90-abullah-create-ap.rules` |

---

## Requirements

- [Omarchy](https://omarchy.org/) (Arch + Hyprland + Omarchy shell)
- Wi‑Fi adapter with **AP** mode (`iw list` → Supported interface modes → `AP`)
- For Wi‑Fi→Wi‑Fi share: concurrent AP+STA **or** the RTL8821CE kit
- `python3`, `nmcli`, `iw` (normally already present on Omarchy)

---

## Repo layout

```text
omarchy-hotspot/
├── scripts/install.sh          # one-shot installer
├── scripts/uninstall.sh
├── plugin/abullah.hotspot/     # Omarchy shell bar plugin
├── polkit/                     # create_ap policy for active sessions
├── concurrent-rtw88/           # optional RTL8821CE DKMS helper
├── docs/assets/                # bar screenshots
└── docs/x-post-draft.md        # sample social post
```

---

## Troubleshooting

**No Hotspot icon after install**  
Run `omarchy bar put abullah.hotspot --section right`, or add it from Omarchy bar settings. Then `omarchy-shell shell reloadPlugins`.

**Panel says Wi‑Fi upstream / Start disabled**  
Your card cannot share while staying on Wi‑Fi. Plug ethernet/USB tether, add a USB Wi‑Fi dongle, or use `./concurrent-rtw88/` on RTL8821CE.

**Phone joins but has no internet**  
There was no usable upstream when the AP started. Stop the hotspot, confirm this PC can browse, then start again.

**“not compatible with channels” / band errors**  
Prefer **2.4 GHz** or Auto. Concurrent share must use the **same channel** as the network you are already on.

**After `enable.sh`, Wi‑Fi is gone**  
```bash
./concurrent-rtw88/disable.sh && reboot
```

**Debug snapshot**  
```bash
python3 -B ~/.config/omarchy/plugins/abullah.hotspot/hotspot.py status | python3 -m json.tool
```

---

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

- Hotspot plumbing: [`create_ap` / linux-wifi-hotspot](https://github.com/lakinduakash/linux-wifi-hotspot)
- Concurrent Realtek driver source: [`lwfinger/rtw88`](https://github.com/lwfinger/rtw88)
- Desktop: [Omarchy](https://omarchy.org/)

## License

MIT — see [LICENSE](LICENSE).
