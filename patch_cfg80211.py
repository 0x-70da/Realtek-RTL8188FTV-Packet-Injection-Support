#!/usr/bin/env python3
"""
patch_cfg80211.py <path/to/ioctl_cfg80211.c>

Patches the four cfg80211_ops callbacks whose signatures changed in modern
kernels (Multi-Link Operation / WiFi 7 support added new parameters):

  - cfg80211_rtw_set_wiphy_params : + int radio_idx
  - cfg80211_rtw_set_txpower      : + int radio_idx
  - cfg80211_rtw_get_txpower      : + int radio_idx, unsigned int link_id
  - cfg80211_rtw_set_monitor_channel : + struct net_device *dev

Safe to re-run (checks before patching).
"""
import re
import sys

if len(sys.argv) != 2:
    print(__doc__)
    sys.exit(1)

path = sys.argv[1]
with open(path, "r") as f:
    content = f.read()

changed = False

# --- set_wiphy_params ---
pattern = re.compile(
    r"static int cfg80211_rtw_set_wiphy_params\(struct wiphy \*wiphy, u32 changed\)"
)
if pattern.search(content):
    content = pattern.sub(
        "static int cfg80211_rtw_set_wiphy_params(struct wiphy *wiphy, int radio_idx, u32 changed)",
        content,
    )
    changed = True
    print("[+] Patched set_wiphy_params")
elif "int radio_idx, u32 changed)" in content:
    print("[=] set_wiphy_params already patched")
else:
    print("[!] set_wiphy_params pattern not found — check manually")

# --- set_txpower ---
pattern = re.compile(
    r"(static int cfg80211_rtw_set_txpower\(struct wiphy \*wiphy,\s*"
    r"#if \(LINUX_VERSION_CODE >= KERNEL_VERSION\(3, 8, 0\)\)\s*"
    r"struct wireless_dev \*wdev,\s*"
    r"#endif\s*)"
    r"enum nl80211_tx_power_setting type, int mbm\)\s*"
    r"(#else\s*enum tx_power_setting type, int dbm\)\s*#endif\s*\{)"
)
if pattern.search(content):
    content = pattern.sub(
        r"\1int radio_idx, enum nl80211_tx_power_setting type, int mbm)\n{",
        content,
    )
    changed = True
    print("[+] Patched set_txpower")
elif re.search(r"cfg80211_rtw_set_txpower[\s\S]{0,200}int radio_idx, enum nl80211_tx_power_setting", content):
    print("[=] set_txpower already patched")
else:
    print("[!] set_txpower pattern not found — check manually")

# --- get_txpower ---
pattern = re.compile(
    r"(static int cfg80211_rtw_get_txpower\(struct wiphy \*wiphy,\s*"
    r"#if \(LINUX_VERSION_CODE >= KERNEL_VERSION\(3, 8, 0\)\)\s*"
    r"struct wireless_dev \*wdev,\s*"
    r"#endif\s*)"
    r"int \*dbm\)\s*\{"
)
if pattern.search(content):
    content = pattern.sub(
        r"\1int radio_idx, unsigned int link_id, int *dbm)\n{",
        content,
    )
    changed = True
    print("[+] Patched get_txpower")
elif re.search(r"cfg80211_rtw_get_txpower[\s\S]{0,200}int radio_idx, unsigned int link_id", content):
    print("[=] get_txpower already patched")
else:
    print("[!] get_txpower pattern not found — check manually")

# --- set_monitor_channel ---
pattern = re.compile(
    r"static int cfg80211_rtw_set_monitor_channel\(struct wiphy \*wiphy\s*\n"
)
if pattern.search(content) and "cfg80211_rtw_set_monitor_channel(struct wiphy *wiphy\n        , struct net_device *dev" not in content:
    content = pattern.sub(
        "static int cfg80211_rtw_set_monitor_channel(struct wiphy *wiphy\n        , struct net_device *dev\n",
        content,
    )
    changed = True
    print("[+] Patched set_monitor_channel")
elif "cfg80211_rtw_set_monitor_channel(struct wiphy *wiphy\n        , struct net_device *dev" in content:
    print("[=] set_monitor_channel already patched")
else:
    print("[!] set_monitor_channel pattern not found — check manually")

with open(path, "w") as f:
    f.write(content)

print("[*] Done." if changed else "[*] No changes made (already patched or patterns not found).")
