# X / Twitter post drafts

Copy one. Keep the link. Do not claim “works on every laptop without ethernet” — concurrent Wi‑Fi share is hardware-dependent.

---

## Short (recommended)

```text
Built a one-click Wi-Fi hotspot for Omarchy.

Bar widget → share ethernet or Wi-Fi. On concurrent cards (incl. RTL8821CE with the optional driver kit) you stay online while phones join.

Install:
git clone https://github.com/Prof-bilal/omarchy-hotspot
cd omarchy-hotspot && ./scripts/install.sh
```

Attach: `docs/assets/hotspot-panel.png` (and optionally `docs/assets/bar.png`).

---

## Thread (3 posts)

**1/3**
```text
Omarchy was missing an easy hotspot button — so I shipped one.

Click the bar → set name/password → Start sharing.
Phones join. You keep working.
```

**2/3**
```text
How it picks a path:
• Ethernet / USB tether → Wi-Fi becomes the AP
• Concurrent Wi-Fi card → stay online and share (create_ap)
• RTL8821CE without concurrent mode → optional DKMS kit in the repo

Not magic: one radio still needs driver support for AP+STA.
```

**3/3**
```text
Install on Omarchy:

git clone https://github.com/Prof-bilal/omarchy-hotspot
cd omarchy-hotspot
chmod +x scripts/*.sh concurrent-rtw88/*.sh
./scripts/install.sh

MIT · feedback welcome
https://github.com/Prof-bilal/omarchy-hotspot
```

---

## Image-first caption

```text
Hotspot on the Omarchy bar.

One install script. Optional Realtek concurrent driver for Wi-Fi→Wi-Fi share.

https://github.com/Prof-bilal/omarchy-hotspot
```

---

## What not to say

- “Works on all Omarchy devices with only Wi-Fi” — false for many cards  
- “Faster than your router” — unverified  
- Exact Mbps numbers — not measured for a public claim here  
