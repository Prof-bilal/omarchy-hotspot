#!/usr/bin/env python3
"""Hotspot helper for the Omarchy shell plugin abullah.hotspot.

Commands:
  hotspot.py status        Print a JSON snapshot of upstream, AP state, clients.
  hotspot.py start S P [B] Start sharing (create_ap concurrent, or nmcli AP).
                           S = SSID, P = password, B = band ("bg"/"a"/"" = auto).
  hotspot.py stop          Stop create_ap and/or nmcli AP profiles.
  hotspot.py get-password  Print the saved hotspot password (empty if none).

Modes:
  concurrent — driver advertises managed+AP on one radio (same channel). Uses
               create_ap so this PC stays on Wi-Fi while phones join.
  exclusive  — one role only. Needs ethernet/USB-tether upstream; Wi-Fi becomes AP.
"""

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

CON_NAME = "Omarchy Hotspot"
SHAREABLE_UPSTREAM = {
    "ethernet", "wwan", "bluetooth", "bond", "bridge", "vlan",
    "gsm", "cdma",
}
PREF_24 = (6, 1, 11, 3, 9, 2, 4, 5, 7, 8, 10, 12, 13)
PREF_5 = (149, 153, 157, 161, 165)

PLUGIN_DIR = Path(__file__).resolve().parent
STATE_DIR = Path.home() / ".local" / "share" / "abullah.hotspot"
STATE_DIR.mkdir(parents=True, exist_ok=True)
PIDFILE = STATE_DIR / "create_ap.pid"
LOGFILE = STATE_DIR / "create_ap.log"
PREFS_FILE = STATE_DIR / "prefs.json"


def run(cmd, timeout=30):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except FileNotFoundError:
        return None
    except subprocess.TimeoutExpired:
        class R:
            returncode = 124
            stdout = ""
            stderr = "command timed out"
        return R()


def emit(obj):
    print(json.dumps(obj))


def fail(code, detail=""):
    emit({"ok": False, "error": code, "detail": detail})
    sys.exit(0)


def unescape_nm(value):
    out = []
    i = 0
    while i < len(value):
        if value[i] == "\\" and i + 1 < len(value):
            nxt = value[i + 1]
            if nxt == "x" and i + 3 < len(value):
                try:
                    out.append(chr(int(value[i + 2:i + 4], 16)))
                    i += 4
                    continue
                except ValueError:
                    pass
            out.append(nxt)
            i += 2
        else:
            out.append(value[i])
            i += 1
    return "".join(out)


def nmcli_active_connections():
    p = run(["nmcli", "-t", "-f", "NAME,DEVICE", "connection", "show", "--active"])
    if p is None or p.returncode != 0:
        return {}
    result = {}
    for line in p.stdout.splitlines():
        if ":" not in line:
            continue
        name, _, dev = line.partition(":")
        result.setdefault(dev, []).append(unescape_nm(name))
    return result


def nmcli_devices():
    p = run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE", "device"])
    devices = []
    if p is None or p.returncode != 0:
        return devices
    for line in p.stdout.splitlines():
        parts = line.split(":")
        if len(parts) < 3:
            continue
        devices.append({"dev": parts[0], "type": parts[1], "state": parts[2]})
    return devices


def is_up(state):
    return state == "connected" or state.startswith("connected ")


def iw_info(dev):
    info = {"type": "", "channel": None, "ssid": ""}
    p = run(["iw", "dev", dev, "info"])
    if p is None or p.returncode != 0:
        return info
    for line in p.stdout.splitlines():
        line = line.strip()
        if line.startswith("type "):
            info["type"] = line.split(None, 1)[1]
        elif line.startswith("channel "):
            m = re.match(r"channel\s+(\d+)", line)
            if m:
                info["channel"] = int(m.group(1))
        elif line.startswith("ssid "):
            info["ssid"] = line.split(None, 1)[1]
    return info


def phy_for_dev(dev):
    p = run(["iw", "dev", dev, "info"])
    if p is None or p.returncode != 0:
        return ""
    for line in p.stdout.splitlines():
        line = line.strip()
        if line.startswith("wiphy "):
            return "phy" + line.split()[1]
    try:
        with open(f"/sys/class/net/{dev}/phy80211/name", encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return ""


def usable_channels(dev):
    result = {"bg": [], "a": []}
    phy = phy_for_dev(dev)
    p = run(["iw", "phy", phy, "info"] if phy else ["iw", "list"])
    if p is None or p.returncode != 0:
        return {"bg": list(PREF_24), "a": list(PREF_5)}

    band = None
    in_freqs = False
    for raw in p.stdout.splitlines():
        line = raw.strip()
        if line.startswith("Band "):
            m = re.match(r"Band\s+(\d+)", line)
            band = None
            in_freqs = False
            if m:
                n = int(m.group(1))
                if n == 1:
                    band = "bg"
                elif n == 2:
                    band = "a"
            continue
        if band and line.startswith("Frequencies:"):
            in_freqs = True
            continue
        if not in_freqs or not band:
            continue
        if not line.startswith("*"):
            if line:
                in_freqs = False
            continue
        m = re.search(r"\[(\d+)\]", line)
        if not m:
            continue
        ch = int(m.group(1))
        lower = line.lower()
        if "disabled" in lower or "no ir" in lower:
            continue
        result[band].append(ch)
    return result


def pick_channel(dev, band):
    usable = usable_channels(dev)
    prefs = PREF_24 if band == "bg" else PREF_5
    have = set(usable.get(band, []))
    for ch in prefs:
        if ch in have:
            return ch
    if have:
        return sorted(have)[0]
    return None


def resolve_band_and_channel(dev, band):
    usable = usable_channels(dev)
    if band == "a":
        if not usable["a"]:
            return None, None, "no_5ghz"
        return "a", pick_channel(dev, "a"), None
    if not usable["bg"]:
        if usable["a"]:
            return "a", pick_channel(dev, "a"), None
        return None, None, "no_channel"
    return "bg", pick_channel(dev, "bg"), None


def supports_concurrent_ap(dev):
    phy = phy_for_dev(dev)
    p = run(["iw", "phy", phy, "info"] if phy else ["iw", "list"])
    if p is None or p.returncode != 0:
        return False
    text = p.stdout
    if "interface combinations are not supported" in text:
        return False
    # managed + AP on same channel
    if re.search(
        r"#\{\s*managed\s*\}.*#\{\s*AP|#\{\s*AP.*#\{\s*managed",
        text,
        re.S,
    ):
        return True
    if "#{ managed } <= 1, #{ AP" in text or "#{ managed } <= 1, #{ AP," in text:
        return True
    return False


def create_ap_available():
    p = run(["which", "create_ap"])
    return p is not None and p.returncode == 0 and bool(p.stdout.strip())


def create_ap_running():
    p = run(["pkexec", "create_ap", "--list-running"], timeout=15)
    if p is None or p.returncode != 0:
        return False
    return bool(p.stdout.strip())


def default_route_dev():
    p = run(["ip", "-j", "route", "show", "default"])
    if p is not None and p.returncode == 0:
        try:
            routes = json.loads(p.stdout)
            best = None
            for r in routes:
                metric = r.get("metric", 0)
                if best is None or metric < best.get("metric", 0):
                    best = r
            if best and best.get("dev"):
                return best["dev"]
        except (ValueError, AttributeError):
            pass
    p = run(["ip", "route", "show", "default"])
    if p is not None and p.returncode == 0:
        m = re.search(r"\bdev\s+(\S+)", p.stdout)
        if m:
            return m.group(1)
    return ""


def find_shareable_upstream(devices, active):
    type_rank = {
        "ethernet": 0, "bond": 1, "bridge": 1, "vlan": 2,
        "wwan": 3, "gsm": 3, "cdma": 3, "bluetooth": 4,
    }
    candidates = []
    for d in devices:
        if d["type"] not in SHAREABLE_UPSTREAM:
            continue
        if not is_up(d["state"]):
            continue
        if d["dev"] in ("lo",):
            continue
        rank = type_rank.get(d["type"], 50)
        candidates.append((rank, d))
    candidates.sort(key=lambda x: (x[0], x[1]["dev"]))
    if candidates:
        d = candidates[0][1]
        names = active.get(d["dev"], [])
        return {
            "dev": d["dev"],
            "type": d["type"],
            "name": names[0] if names else "",
            "shareable": True,
        }
    route_dev = default_route_dev()
    if route_dev:
        for d in devices:
            if d["dev"] == route_dev and d["type"] in SHAREABLE_UPSTREAM and is_up(d["state"]):
                names = active.get(route_dev, [])
                return {
                    "dev": route_dev,
                    "type": d["type"],
                    "name": names[0] if names else "",
                    "shareable": True,
                }
    return {"dev": "", "type": "", "name": "", "shareable": False}


def connection_ssid(name):
    p = run(["nmcli", "-g", "802-11-wireless.ssid", "connection", "show", name])
    if p is None or p.returncode != 0:
        return ""
    return unescape_nm(p.stdout.strip())


def connection_exists(name):
    p = run(["nmcli", "-t", "-f", "NAME", "connection", "show"])
    if p is None or p.returncode != 0:
        return False
    for line in p.stdout.splitlines():
        if unescape_nm(line.strip()) == name:
            return True
    return False


def load_prefs():
    prefs = {"ssid": "", "band": "auto", "password": ""}
    if PREFS_FILE.exists():
        try:
            data = json.loads(PREFS_FILE.read_text(encoding="utf-8"))
            prefs.update({k: data[k] for k in prefs if k in data})
        except (OSError, ValueError):
            pass
    return prefs


def save_prefs(ssid, password, band):
    prefs = load_prefs()
    prefs["ssid"] = ssid
    prefs["band"] = band if band in ("a", "bg", "auto", "") else "auto"
    if password:
        prefs["password"] = password
    PREFS_FILE.write_text(json.dumps(prefs), encoding="utf-8")
    # Also keep NM profile in sync for password retrieval / exclusive mode.
    ensure_nm_profile(ssid, password, band)


def ensure_nm_profile(ssid, password, band):
    """Store credentials in the NM profile without activating it."""
    nm_band = band if band in ("a", "bg") else ""
    base = [
        "802-11-wireless.mode", "ap",
        "802-11-wireless.ssid", ssid,
        "ipv4.method", "shared",
        "ipv6.method", "ignore",
        "connection.autoconnect", "no",
        "802-11-wireless-security.key-mgmt", "wpa-psk",
        "802-11-wireless-security.proto", "rsn",
        "802-11-wireless-security.pairwise", "ccmp",
        "802-11-wireless-security.group", "ccmp",
        "802-11-wireless-security.psk", password,
    ]
    if nm_band:
        base += ["802-11-wireless.band", nm_band]
    if connection_exists(CON_NAME):
        run(["nmcli", "connection", "modify", CON_NAME] + base, timeout=20)
    else:
        run([
            "nmcli", "connection", "add", "type", "wifi",
            "con-name", CON_NAME, "ifname", "*",
        ] + base, timeout=20)


def ap_clients(dev):
    clients = []
    p = run(["ip", "-j", "neigh", "show", "dev", dev])
    if p is not None and p.returncode == 0:
        try:
            for entry in json.loads(p.stdout):
                state = entry.get("state", "")
                dst = entry.get("dst", "")
                if dst and state not in ("FAILED", "INCOMPLETE"):
                    clients.append(dst)
        except (ValueError, AttributeError):
            pass
    p = run(["iw", "dev", dev, "station", "dump"])
    if p is not None and p.returncode == 0:
        for m in re.finditer(r"^\s*Station\s+([0-9a-fA-F:]+)", p.stdout, re.M):
            clients.append(m.group(1))
    seen = set()
    out = []
    for c in clients:
        if c not in seen:
            seen.add(c)
            out.append(c)
    return out


def _find_ap_interfaces_v2():
    """Parse `iw dev` (full dump). `iw dev ap0 info` often omits ssid/channel."""
    aps = []
    p = run(["iw", "dev"])
    if p is None or p.returncode != 0:
        return aps
    cur = None
    for raw in p.stdout.splitlines():
        line = raw.strip()
        if line.startswith("Interface "):
            if cur and cur.get("type") == "AP":
                aps.append(cur)
            cur = {"dev": line.split(None, 1)[1], "ssid": "", "channel": None, "type": ""}
        elif cur is None:
            continue
        elif line.startswith("type "):
            cur["type"] = line.split(None, 1)[1]
        elif line.startswith("ssid "):
            cur["ssid"] = line.split(None, 1)[1]
        elif line.startswith("channel "):
            m = re.match(r"channel\s+(\d+)", line)
            if m:
                cur["channel"] = int(m.group(1))
    if cur and cur.get("type") == "AP":
        aps.append(cur)
    return [{"dev": a["dev"], "ssid": a["ssid"], "channel": a["channel"]} for a in aps]


def build_status():
    devices = nmcli_devices()
    active = nmcli_active_connections()
    route_dev = default_route_dev()
    wifi = [d for d in devices if d["type"] == "wifi"]

    aps = _find_ap_interfaces_v2()
    ap = {"active": False, "dev": "", "ssid": "", "channel": None, "clients": [], "backend": ""}
    if aps:
        a = aps[0]
        backend = "create_ap" if create_ap_running() or a["dev"].startswith("ap") else "nmcli"
        # create_ap --list-running may need root; also treat ap0 as create_ap
        if a["dev"] != (wifi[0]["dev"] if wifi else "") and a["dev"].startswith("ap"):
            backend = "create_ap"
        elif connection_exists(CON_NAME):
            # If our NM profile is active on this device, it's nmcli
            conns = active.get(a["dev"], [])
            if CON_NAME in conns:
                backend = "nmcli"
        ap.update({
            "active": True,
            "dev": a["dev"],
            "ssid": a["ssid"] or a["dev"],
            "channel": a["channel"],
            "clients": ap_clients(a["dev"]),
            "backend": backend,
        })

    shareable = find_shareable_upstream(devices, active)
    upstream = {"dev": route_dev, "type": "", "name": "", "shareable": False}
    if route_dev:
        for d in devices:
            if d["dev"] == route_dev:
                upstream["type"] = d["type"]
                break
        conns = active.get(route_dev, [])
        if conns:
            upstream["name"] = conns[0]
        upstream["shareable"] = bool(shareable["dev"]) and (
            route_dev == shareable["dev"] or upstream["type"] in SHAREABLE_UPSTREAM
        )

    ethernet_ready = bool(shareable["dev"]) and shareable["type"] in (
        "ethernet", "bond", "bridge", "vlan", "wwan", "gsm", "cdma", "bluetooth",
    )

    # Candidate wifi card for AP / create_ap
    pool = [d for d in wifi]
    candidate = pool[0]["dev"] if pool else ""
    candidate_connected = bool(pool and pool[0]["state"] == "connected")
    for d in pool:
        if d["state"] == "connected":
            candidate = d["dev"]
            candidate_connected = True
            break

    concurrent = bool(candidate and supports_concurrent_ap(candidate))
    has_create_ap = create_ap_available()
    # Concurrent Wi-Fi share needs create_ap (NM alone rarely does virt AP well).
    can_wifi_share = concurrent and has_create_ap

    bands = {"bg": False, "a": False}
    if candidate:
        usable = usable_channels(candidate)
        bands = {"bg": bool(usable["bg"]), "a": bool(usable["a"])}

    problem = ""
    mode = ""
    if not wifi:
        problem = "no_wifi"
    elif ap["active"]:
        mode = "concurrent" if ap["backend"] == "create_ap" else "exclusive"
    elif can_wifi_share:
        mode = "concurrent"
        # Wi-Fi share is available — no problem even if upstream is wifi.
        if not route_dev:
            problem = "no_upstream"
    elif not candidate:
        all_off = all(
            d["state"] in ("unavailable", "disconnected")
            or d["state"].startswith("unavailable")
            for d in wifi
        )
        problem = "wifi_off" if all_off else "no_wifi_device"
    elif shareable["dev"]:
        mode = "exclusive"
    else:
        # No concurrent driver / no create_ap, and no ethernet.
        problem = "wifi_upstream"
        mode = "exclusive"

    prefs = load_prefs()
    saved = {"ssid": prefs.get("ssid") or "", "band": prefs.get("band") or "auto", "password_set": bool(prefs.get("password"))}
    if not saved["ssid"] and connection_exists(CON_NAME):
        saved["ssid"] = connection_ssid(CON_NAME)
        p = run(["nmcli", "-g", "802-11-wireless.band", "connection", "show", CON_NAME])
        if p is not None and p.returncode == 0:
            band = p.stdout.strip()
            saved["band"] = band if band in ("a", "bg") else "auto"
        p = run(["nmcli", "-s", "-g", "802-11-wireless-security.psk", "connection", "show", CON_NAME])
        saved["password_set"] = bool(
            p is not None and p.returncode == 0 and p.stdout.strip() not in ("", "--")
        )

    hostname = ""
    try:
        hostname = __import__("socket").gethostname().split(".")[0]
    except Exception:
        pass

    return {
        "ok": True,
        "ap": ap,
        "upstream": upstream,
        "shareable": shareable,
        "ethernet_ready": ethernet_ready,
        "candidate": candidate,
        "candidate_connected": candidate_connected,
        "bands": bands,
        "concurrent_ap": concurrent,
        "create_ap": has_create_ap,
        "mode": mode,
        "problem": problem,
        "saved": saved,
        "suggested_ssid": hostname,
    }


def cmd_status():
    emit(build_status())


def cmd_get_password():
    prefs = load_prefs()
    if prefs.get("password"):
        print(prefs["password"])
        return
    if not connection_exists(CON_NAME):
        print("")
        return
    p = run(["nmcli", "-s", "-g", "802-11-wireless-security.psk", "connection", "show", CON_NAME])
    if p is not None and p.returncode == 0:
        val = p.stdout.strip()
        print("" if val in ("", "--") else val)
    else:
        print("")


def validate(ssid, password):
    ssid = ssid.strip()
    if not ssid or len(ssid.encode("utf-8")) > 32:
        return None, "bad_ssid"
    if len(password) < 8 or len(password) > 63:
        return None, "bad_password"
    return (ssid, password), None


def start_create_ap(dev, ssid, password, band):
    """Share Wi-Fi via create_ap on the same radio (concurrent)."""
    info = iw_info(dev)
    # Must stay on the STA channel when #channels <= 1.
    channel = info.get("channel")
    if channel is None:
        nm_band, channel, err = resolve_band_and_channel(dev, band if band in ("a", "bg") else "")
        if err:
            fail(err)
    freq = "2.4" if channel <= 14 else "5"
    # If user forced a band that conflicts with current STA channel, prefer STA channel.
    if band == "a" and channel <= 14:
        fail("channel_mismatch", "Connected on 2.4 GHz — pick Auto or 2.4 GHz, or join a 5 GHz network first.")
    if band == "bg" and channel > 14:
        fail("channel_mismatch", "Connected on 5 GHz — pick Auto or 5 GHz, or join a 2.4 GHz network first.")

    # Stop any previous instance first.
    run(["pkexec", "create_ap", "--stop", dev], timeout=20)

    cmd = [
        "pkexec", "create_ap",
        "--daemon",
        "--pidfile", str(PIDFILE),
        "--logfile", str(LOGFILE),
        "--no-haveged",
        "-c", str(channel),
        "--freq-band", freq,
        dev, dev,
        ssid, password,
    ]
    p = run(cmd, timeout=45)
    if p is None:
        fail("create_ap_missing", "create_ap not found")
    if p.returncode != 0:
        detail = ((p.stderr or "") + "\n" + (p.stdout or "")).strip()[:500]
        # Read logfile for more detail
        try:
            detail = (detail + "\n" + LOGFILE.read_text(encoding="utf-8")[-400:]).strip()[:500]
        except OSError:
            pass
        fail("create_ap_start", detail or "create_ap failed")

    # Wait for AP iface; ssid/channel show up a moment after AP-ENABLED.
    for _ in range(40):
        time.sleep(0.5)
        aps = _find_ap_interfaces_v2()
        if aps and aps[0].get("ssid"):
            emit(build_status())
            return
    # AP exists but ssid not visible yet — still treat as success and use requested SSID.
    aps = _find_ap_interfaces_v2()
    if aps:
        st = build_status()
        if st["ap"]["active"] and not st["ap"]["ssid"]:
            st["ap"]["ssid"] = ssid
        emit(st)
        return
    fail("not_ap", "create_ap started but no AP interface appeared")


def start_nmcli(dev, ssid, password, band):
    nm_band, channel, band_err = resolve_band_and_channel(dev, band)
    if band_err:
        fail(band_err, f"usable={usable_channels(dev)}")
    if not nm_band or channel is None:
        fail("no_channel", f"band={band!r}")

    base = [
        "802-11-wireless.mode", "ap",
        "802-11-wireless.ssid", ssid,
        "802-11-wireless.band", nm_band,
        "802-11-wireless.channel", str(channel),
        "connection.interface-name", dev,
        "ipv4.method", "shared",
        "ipv6.method", "ignore",
        "connection.autoconnect", "no",
        "802-11-wireless-security.key-mgmt", "wpa-psk",
        "802-11-wireless-security.proto", "rsn",
        "802-11-wireless-security.pairwise", "ccmp",
        "802-11-wireless-security.group", "ccmp",
        "802-11-wireless-security.psk", password,
    ]
    created = False
    if connection_exists(CON_NAME):
        args = ["nmcli", "connection", "modify", CON_NAME] + base
    else:
        args = [
            "nmcli", "connection", "add", "type", "wifi",
            "ifname", dev, "con-name", CON_NAME,
        ] + base
        created = True

    p = run(args, timeout=30)
    if p is None or p.returncode != 0:
        fail("nmcli_modify", (p.stderr if p else "nmcli not found").strip()[:400])

    p = run(["nmcli", "connection", "up", CON_NAME], timeout=60)
    if p is None or p.returncode != 0:
        detail = (p.stderr if p else "nmcli not found").strip()[:400]
        if "not compatible with channels" in detail.lower() or "channel" in detail.lower():
            for fallback_ch in (6, 1, 11):
                if fallback_ch == channel:
                    continue
                run([
                    "nmcli", "connection", "modify", CON_NAME,
                    "802-11-wireless.band", "bg",
                    "802-11-wireless.channel", str(fallback_ch),
                ], timeout=15)
                p2 = run(["nmcli", "connection", "up", CON_NAME], timeout=60)
                if p2 is not None and p2.returncode == 0:
                    p = p2
                    detail = ""
                    break
                detail = (p2.stderr if p2 else detail).strip()[:400]
        if p is None or p.returncode != 0:
            if created:
                run(["nmcli", "connection", "delete", CON_NAME], timeout=15)
            fail("nmcli_up", detail)

    for _ in range(10):
        time.sleep(0.5)
        if iw_info(dev)["type"] == "AP":
            emit(build_status())
            return
    fail("not_ap", dev)


def cmd_start(ssid, password, band):
    valid, err = validate(ssid, password)
    if err:
        fail(err)
    ssid, password = valid
    band = band if band in ("a", "bg") else ""

    st = build_status()
    if st["ap"]["active"]:
        fail("already_on")
    if st["problem"]:
        fail(st["problem"], st.get("candidate", ""))
    dev = st["candidate"]
    if not dev:
        fail("no_wifi_device")

    save_prefs(ssid, password, band or "auto")

    if st.get("mode") == "concurrent" and st.get("create_ap"):
        start_create_ap(dev, ssid, password, band)
    else:
        if not st.get("shareable", {}).get("dev") and not st.get("ethernet_ready"):
            fail("wifi_upstream")
        start_nmcli(dev, ssid, password, band)


def cmd_stop():
    stopped = False
    # Stop create_ap (any wifi iface)
    devices = nmcli_devices()
    wifi = [d["dev"] for d in devices if d["type"] == "wifi"]
    for dev in wifi + ["wlp1s0", "ap0"]:
        p = run(["pkexec", "create_ap", "--stop", dev], timeout=20)
        if p is not None and p.returncode == 0:
            stopped = True
    if PIDFILE.exists():
        try:
            PIDFILE.unlink()
        except OSError:
            pass

    # Stop nmcli AP profiles
    active = nmcli_active_connections()
    for d in devices:
        if d["type"] != "wifi":
            continue
        if iw_info(d["dev"])["type"] != "AP":
            continue
        for name in active.get(d["dev"], []):
            p = run(["nmcli", "connection", "down", name], timeout=30)
            if p is not None and p.returncode == 0:
                stopped = True
    if connection_exists(CON_NAME):
        p = run(["nmcli", "-t", "-f", "NAME", "connection", "show", "--active"])
        if p is not None and any(
            unescape_nm(line.strip()) == CON_NAME for line in p.stdout.splitlines()
        ):
            p2 = run(["nmcli", "connection", "down", CON_NAME], timeout=30)
            if p2 is not None and p2.returncode == 0:
                stopped = True

    emit({"ok": True, "stopped": stopped, **{k: v for k, v in build_status().items() if k != "ok"}})


def main():
    if len(sys.argv) < 2:
        fail("usage")
    cmd = sys.argv[1]
    if cmd == "status":
        cmd_status()
    elif cmd == "get-password":
        cmd_get_password()
    elif cmd == "start":
        if len(sys.argv) < 4:
            fail("usage")
        cmd_start(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "")
    elif cmd == "stop":
        cmd_stop()
    else:
        fail("usage")


if __name__ == "__main__":
    main()
