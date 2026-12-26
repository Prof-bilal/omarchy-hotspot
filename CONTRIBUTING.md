# Contributing to Omarchy Hotspot

Thanks for helping. Keep changes small, match Omarchy’s plugin style, and never claim hardware behaviour you have not measured.

## Development setup

```bash
git clone https://github.com/Prof-bilal/omarchy-hotspot.git
cd omarchy-hotspot
chmod +x scripts/*.sh concurrent-rtw88/*.sh
./scripts/install.sh
```

The installer copies `plugin/abullah.hotspot` into
`~/.config/omarchy/plugins/abullah.hotspot/`. Omarchy reloads that folder on
save; you can also force a reload:

```bash
omarchy-shell shell reloadPlugins
```

While iterating, either:

- Edit files under `~/.config/omarchy/plugins/abullah.hotspot/` and copy back into `plugin/` before committing, or  
- Edit `plugin/abullah.hotspot/` in the repo and re-run `./scripts/install.sh` (it replaces the installed copy).

## Project map

| Path | Role |
|------|------|
| `plugin/abullah.hotspot/Panel.qml` | Bar widget + keyboard panel UI |
| `plugin/abullah.hotspot/hotspot.py` | `status` / `start` / `stop` / `get-password` |
| `plugin/abullah.hotspot/i18n/en.json` | User-visible strings |
| `plugin/abullah.hotspot/manifest.json` | Plugin id `abullah.hotspot`, version |
| `polkit/` | Allows active sessions to run `/usr/bin/create_ap` |
| `scripts/install.sh` | Packages + plugin + bar put |
| `scripts/uninstall.sh` | Removes plugin + polkit (not hostapd/create_ap) |
| `concurrent-rtw88/` | Optional RTL8821CE DKMS kit |

## Coding guidelines

- **QML:** Follow Omarchy Commons / `Panel` patterns already used in `Panel.qml`. Keep strings in `i18n/en.json` via `strings.t(...)`.
- **Python:** One JSON object on stdout for `status` / `start` / `stop`. Errors use `{"ok": false, "error": "<code>", "detail": "..."}` and exit 0 (the panel parses JSON either way).
- **Do not** hard-code interface names like `wlp1s0` in new code. Prefer discovery via `nmcli` / `iw`. (`uninstall.sh` still passes `wlp1s0` as one `--stop` hint; improve that if you touch uninstall.)
- **Docs:** Every command, flag, and path in the README must match a file or a command you ran. Mark guesses clearly.
- **Secrets:** Never commit `prefs.json`, passwords, or live NetworkManager connection dumps.

## Local checks before a PR

```bash
# Python syntax
python3 -m py_compile plugin/abullah.hotspot/hotspot.py

# Status should return JSON with ok:true when Wi-Fi is up
python3 -B plugin/abullah.hotspot/hotspot.py status | python3 -m json.tool

# Optional: start/stop only if you are ready to broadcast
# python3 -B ~/.config/omarchy/plugins/abullah.hotspot/hotspot.py start 'TestSSID' 'TestPass1234' bg
# python3 -B ~/.config/omarchy/plugins/abullah.hotspot/hotspot.py stop
```

On Omarchy you can also smoke-check the widget:

```bash
omarchy agent look plugin ~/.config/omarchy/plugins/abullah.hotspot
```

## Pull requests

1. Fork and branch from `main`.  
2. Keep the PR focused (UI *or* driver kit *or* docs — avoid mixing large unrelated changes).  
3. Update `plugin/abullah.hotspot/manifest.json` `version` when behaviour changes.  
4. Update the README (and `concurrent-rtw88/README.md` if you touch that kit) in the same PR.  
5. Describe what you tested: Omarchy version / kernel (`uname -r`), Wi‑Fi chip (`lspci -nnk`), and whether concurrent mode was available (`iw phy`).

## Reporting issues

Include:

- Omarchy / kernel: `uname -r`  
- Wi‑Fi device: `lspci -nnk | grep -A3 Network` (or USB equivalent)  
- `iw phy | grep -A8 'valid interface combinations'`  
- Output of:  
  `python3 -B ~/.config/omarchy/plugins/abullah.hotspot/hotspot.py status`  
- What you expected vs what happened (phone join? internet? error string?)

Redact SSIDs and passwords if you paste logs.

## License

By contributing you agree your changes are licensed under the MIT License in [LICENSE](LICENSE).
