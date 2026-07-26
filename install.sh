#!/bin/bash
#
# install.sh — Automated build & install script for the RTL8188FU/RTL8188FTV
# driver, patched to compile and run packet injection on modern Linux kernels
# (tested on Kali Linux, kernel 7.0.12+kali-amd64).
#
# Based on libc0607/rtl8188fu-20230217 with the following fixes applied:
#   1. Missing include path for hal/phydm (halrf_psd.h not found)
#   2. Old timer API (del_timer_sync, del_timer, from_timer -> renamed in
#      modern kernels to timer_delete_sync, timer_delete, timer_container_of)
#   3. Stray/invalid MODULE_IMPORT_NS() line unrelated to a WiFi driver
#   4. hmac_sha256() name collision with the kernel's own crypto/sha2.h
#   5. cfg80211_ops callback signature mismatches (set_wiphy_params,
#      set_tx_power, get_tx_power, set_monitor_channel gained new params
#      in modern kernels for Multi-Link Operation / WiFi 7 support)
#   6. asm/unaligned.h moved to linux/unaligned.h
#
# Usage:
#   git clone <this repo>
#   cd rtl8188fu-patched
#   sudo ./install.sh
#
set -e

echo "=============================================="
echo " RTL8188FU/FTV Patched Driver Installer"
echo "=============================================="

if [ "$EUID" -ne 0 ]; then
    echo "Please run as root (sudo ./install.sh)"
    exit 1
fi

REAL_USER="${SUDO_USER:-$USER}"
KERNEL_VER=$(uname -r)
echo "[*] Detected kernel: $KERNEL_VER"

# ----------------------------------------------------------------------
# 1. Install build dependencies
# ----------------------------------------------------------------------
echo "[*] Installing build dependencies..."
apt update -o Acquire::ForceIPv4=true
apt install -y build-essential "linux-headers-$KERNEL_VER" dkms git bc -o Acquire::ForceIPv4=true || \
    apt install -y build-essential linux-headers-amd64 dkms git bc -o Acquire::ForceIPv4=true

if [ ! -d "/lib/modules/$KERNEL_VER/build" ]; then
    echo "[!] ERROR: /lib/modules/$KERNEL_VER/build not found."
    echo "    Your installed kernel headers don't match the running kernel."
    echo "    Try: apt install linux-headers-\$(uname -r), then reboot, then re-run this script."
    exit 1
fi

# ----------------------------------------------------------------------
# 2. Fetch source (skip if already present, e.g. running from the repo)
# ----------------------------------------------------------------------
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/driver"

if [ ! -d "$SRC_DIR" ]; then
    echo "[!] ERROR: driver/ source folder not found next to this script."
    exit 1
fi

cd "$SRC_DIR"
echo "[*] Building in $SRC_DIR"

# ----------------------------------------------------------------------
# 3. Apply patches (idempotent — safe to re-run)
# ----------------------------------------------------------------------
echo "[*] Applying compatibility patches..."

# --- Fix 1: missing include path for hal/phydm ---
if ! grep -q 'hal/phydm$' Makefile 2>/dev/null; then
    sed -i '/ccflags-y += -I\$(src)\/hal\/btc/a ccflags-y += -I$(src)/hal/phydm' Makefile
fi

# --- Fix 2: old timer API ---
sed -i 's/del_timer_sync(/timer_delete_sync(/g; s/del_timer(/timer_delete(/g' include/osdep_service_linux.h
sed -i 's/from_timer(ptimer, in_timer, timer)/timer_container_of(ptimer, in_timer, timer)/' include/osdep_service_linux.h

# --- Fix 3: stray MODULE_IMPORT_NS line ---
sed -i '/MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)/d' os_dep/linux/os_intfs.c

# --- Fix 4: hmac_sha256 name collision with kernel crypto/sha2.h ---
sed -i 's/\bhmac_sha256\b/rtw_hmac_sha256/g' core/crypto/sha256.h core/crypto/sha256.c core/crypto/sha256-prf.c

# --- Fix 5: cfg80211_ops signature mismatches ---
python3 "$(dirname "${BASH_SOURCE[0]}")/patch_cfg80211.py" os_dep/linux/ioctl_cfg80211.c

# --- Fix 6: asm/unaligned.h -> linux/unaligned.h ---
grep -rl "asm/unaligned.h" . 2>/dev/null | xargs -r sed -i 's|#include <asm/unaligned.h>|#include <linux/unaligned.h>|'

echo "[*] Patches applied."

# ----------------------------------------------------------------------
# 4. Build
# ----------------------------------------------------------------------
echo "[*] Building module (this can take several minutes)..."
make clean >/dev/null 2>&1 || true
make

if [ ! -f "8188fu.ko" ]; then
    echo "[!] ERROR: build failed, 8188fu.ko not produced. Check the log above."
    exit 1
fi

echo "[*] Build succeeded: 8188fu.ko"

# ----------------------------------------------------------------------
# 5. Blacklist the stock rtl8xxxu driver
# ----------------------------------------------------------------------
echo "[*] Blacklisting stock rtl8xxxu driver..."
echo "blacklist rtl8xxxu" > /etc/modprobe.d/blacklist-rtl8xxxu.conf
rmmod rtl8xxxu 2>/dev/null || true

# ----------------------------------------------------------------------
# 6. Install module + autoload on boot
# ----------------------------------------------------------------------
echo "[*] Installing module..."
make install
depmod -a

if ! grep -qx "8188fu" /etc/modules 2>/dev/null; then
    echo "8188fu" >> /etc/modules
fi

echo "[*] Loading module now..."
rmmod 8188fu 2>/dev/null || true
insmod 8188fu.ko 2>/dev/null || modprobe 8188fu

echo "=============================================="
echo " Done! Verify with:"
echo "   lsmod | grep 8188fu"
echo "   iwconfig"
echo ""
echo " If wlan0 doesn't show up, unplug/replug the"
echo " adapter (or Disconnect/Connect it in your VM)"
echo " so the USB device is re-probed."
echo "=============================================="
