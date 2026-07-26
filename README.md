# RTL8188FU / RTL8188FTV — Patched Driver for Modern Linux Kernels

A patched, working Linux driver for the **Realtek RTL8188FU / RTL8188FTV**
USB WiFi adapter (common cheap "802.11n" dongles, chipset ID `0bda:f179`),
fixed to build and run on **modern kernels (tested on Kali Linux, kernel
`7.0.12+kali-amd64`)** with **packet injection confirmed working** via
`aireplay-ng`.

Based on [libc0607/rtl8188fu-20230217](https://github.com/libc0607/rtl8188fu-20230217),
which itself is a fork of the aircrack-ng RTL8188 driver family adapted for
FPV use. That repo hadn't been updated for kernels released after ~2023, so
none of it would compile out of the box on a current Kali install. This repo
fixes that.

## Why you need this

The **stock `rtl8xxxu` driver bundled with Kali does *not* reliably support
packet injection** on this chipset. This patched driver does — confirmed via
real `aireplay-ng` injection tests (deauth packets acknowledged by a live
access point, 100% ACK rate).

## What was broken, and what this fixes

The original driver source predates several breaking kernel API changes.
This repo patches:

| # | Problem | Fix |
|---|---------|-----|
| 1 | `fatal error: halrf/halrf_psd.h: No such file or directory` | Missing `-I$(src)/hal/phydm` include path in `Makefile` |
| 2 | `implicit declaration of function 'del_timer_sync'` / `del_timer` / `from_timer` | Kernel ≥6.15 renamed these to `timer_delete_sync`, `timer_delete`, `timer_container_of` |
| 3 | Weird build errors around `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` | This line makes no sense in a WiFi driver (looks like a copy-paste leftover) and breaks on modern kernels — removed |
| 4 | `conflicting types for 'hmac_sha256'` | Modern kernels define their own `hmac_sha256()` in `crypto/sha2.h`. Renamed the driver's internal function to `rtw_hmac_sha256` to avoid the collision |
| 5 | `incompatible pointer types` for `set_wiphy_params`, `set_tx_power`, `get_tx_power`, `set_monitor_channel` | Modern kernels added new parameters (`radio_idx`, `link_id`, `struct net_device *dev`) to these `cfg80211_ops` callbacks for Multi-Link Operation (WiFi 7) support. Function signatures updated to match |
| 6 | `fatal error: asm/unaligned.h: No such file or directory` | Header moved to `linux/unaligned.h` in modern kernels |

All fixes are applied automatically by `install.sh` (or already baked into
`driver/` if you're using the pre-patched source in this repo).

## Requirements

- Kali Linux (or any Debian-based distro) — tested on kernel `7.0.12+kali-amd64`
- A RTL8188FU/RTL8188FTV adapter (USB ID `0bda:f179`, or similar RTL8188F variant)
- If running inside VMware/VirtualBox: the adapter must be passed through to
  the VM (USB 2.0 controller recommended — some of these old chipsets are
  flaky on USB 3.0 passthrough)

## Installation

```bash
git clone https://github.com/<your-username>/rtl8188fu-patched.git
cd rtl8188fu-patched
sudo ./install.sh
```

The script will:
1. Install build dependencies (`build-essential`, matching `linux-headers`, `dkms`, `git`, `bc`)
2. Apply all compatibility patches (safe to re-run, idempotent)
3. Build the module
4. Blacklist the stock `rtl8xxxu` driver so it doesn't grab the adapter first
5. Install the module and set it to autoload on every boot (`/etc/modules`)
6. Load it immediately

## Verifying it works

```bash
lsmod | grep 8188fu        # should show 8188fu loaded
iwconfig                   # should show wlan0
```

If `wlan0` doesn't appear, unplug and replug the adapter (or in a VM:
Removable Devices → Disconnect, then Connect again) so the USB device gets
re-probed by the new driver instead of whatever grabbed it first.

### Testing packet injection

```bash
sudo airmon-ng check kill
sudo airmon-ng start wlan0
```

> **Note:** with this driver, monitor mode is enabled directly on `wlan0`
> (it does *not* get renamed to `wlan0mon` like with older drivers). Use
> `wlan0` in all `aireplay-ng` / `airodump-ng` commands below.

Find a **strong, nearby** network to test against (weak/distant signals give
false negatives):

```bash
sudo airodump-ng wlan0
```

Note its BSSID and channel, then:

```bash
sudo iwconfig wlan0 channel <channel>
sudo aireplay-ng --test -a <BSSID> --ignore-negative-one wlan0
```

If `--test` reports "No Answer" (common — many modern routers silently
ignore broadcast probe requests even when injection works fine), confirm
injection more reliably with a directed deauth against a connected client:

```bash
# Terminal 1 — watch the network live
sudo airodump-ng -c <channel> --bssid <BSSID> wlan0

# Terminal 2 — send a directed deauth to a connected client
sudo aireplay-ng -0 5 -a <BSSID> -c <client MAC> --ignore-negative-one wlan0
```

If you see `ACKs` reported for the packets sent (e.g. `[64|64 ACKs]`), the
access point acknowledged frames sent by your card — injection is
**confirmed working**.

**Legal note:** only test against networks you own or have explicit
permission to test.

## Troubleshooting

- **`modprobe: FATAL: Module 8188fu not found`** — headers didn't match the
  running kernel when built. Run `sudo apt install linux-headers-$(uname -r)`,
  reboot, and re-run `install.sh`.
- **Module loads but `iwconfig` shows nothing** — the stock `rtl8xxxu`
  driver likely still grabbed the device first. Run:
  ```bash
  sudo rmmod rtl8xxxu
  ```
  then unplug/replug the adapter.
- **Unknown symbol errors on `insmod`** — `cfg80211`/`mac80211` aren't
  loaded. Run `sudo modprobe cfg80211` first.
- **`apt update`/`upgrade` fails with "Network is unreachable" on an IPv6
  address** — your network doesn't have working IPv6. Force IPv4:
  ```bash
  sudo apt update -o Acquire::ForceIPv4=true
  ```

## Repo structure

```
.
├── install.sh              # automated build/patch/install script
├── patch_cfg80211.py        # regex-based patch for cfg80211_ops signatures
├── driver/                  # driver source (pre-patched, based on
│                             #   libc0607/rtl8188fu-20230217)
└── README.md
```

## Credits

- Original driver: [libc0607/rtl8188fu-20230217](https://github.com/libc0607/rtl8188fu-20230217)
- Realtek, Aircrack-ng project, and everyone in the chain who maintains the
  RTL8188 driver family
