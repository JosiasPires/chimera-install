#!/bin/sh
#
# chimera-install -- interactive Chimera Linux installer
#
# A single-file installer for a lean Chimera Linux system aimed at a
# pure-Wayland desktop (charawc / neuswc / neuwld), with:
#
#   * GPT partitioning (UEFI or BIOS), ext4 root, optional swap, optional zram
#   * optional full disk encryption (LUKS2, argon2id) with the console keymap
#     loaded before the passphrase prompt
#   * Booster initramfs built from source (initramfs-tools as fallback)
#   * three boot paths: GRUB, systemd-boot, or EFI stub + UKI
#     (with optional Secure Boot signing through sbctl)
#   * mksh as login shell, iwd + dhcpcd (or NetworkManager) for the network
#   * foot as the terminal
#   * the charaWC stack as prebuilt packages (built in CI), or cports
#     packages through the cports templates shipped with this repository
#
# Runs from a Chimera live ISO (base image) as root:
#
#   curl -fsSLO https://example.invalid/chimera-install.sh
#   sh chimera-install.sh
#
# Written against the rolling Chimera repository (apk v3, dinit, musl).
# License: BSD-2-Clause

set -u

PROGNAME=${0##*/}
VERSION="0.2.0"

# ---------------------------------------------------------------------------
# defaults (all overridable from an answer file)
# ---------------------------------------------------------------------------
TARGET=/mnt/target
LOG=/tmp/chimera-install.log

DISK=""
FIRMWARE="auto"          # auto|uefi|bios
SWAP_SIZE="0"            # always 0: the only swap is zram (no disk partition)
ZRAM="yes"               # yes = compressed RAM swap via dinit-zram (the only swap)
ZRAM_FRAC="4"            # size = ram / ZRAM_FRAC
FDE="no"
FDE_PASS=""
ESP_SIZE=""              # default: 512M for grub, 1G for systemd-boot/UKI
KERNEL="linux-stable"    # linux-stable|linux-lts
INITRAMFS="booster"      # booster|initramfs-tools
BOOTLOADER="efistub"     # efistub|uki|systemd-boot|grub (efistub = no bootloader)
SECUREBOOT="no"          # no|yes (sign with sbctl; uki/systemd-boot only)
SBCTL_MS="yes"           # yes = also enroll Microsoft certs when enrolling keys
HOSTNAME_T="chimera"
TIMEZONE="UTC"
KEYMAP="us"
# Wayland/XKB layout exported to charaWC and other Wayland clients as
# XKB_DEFAULT_LAYOUT / XKB_DEFAULT_VARIANT (libxkbcommon).  Empty means derive
# it from the console KEYMAP; answer keys XKBLAYOUT/XKBVARIANT override it.
XKBLAYOUT=""
XKBVARIANT=""
LOCALE="C.UTF-8"
ROOT_PASS=""
USER_NAME=""
USER_PASS=""
USER_GROUPS="wheel,video,input,render,audio,network"
USER_SHELL="/bin/bash"
NETSTACK="iwd"           # iwd|networkmanager|none
GRUB_SERIAL="no"          # yes = console=ttyS0,115200 + a getty on the serial port
                          # (headless boxes and VMs driven by `virsh console`); answer-file only
DESKTOP="yes"
# charaWC DRM backend chosen for the installed session: gbm|amdgpu|dumb
CHARAWC_DRIVER="gbm"
EXTRA_PKGS=""
TERMINAL_EMU="foot"
# charawc draws the wallpaper with libspng, and libspng reads PNG. Wikimedia
# serves this painting as a JPEG, so a PNG rendered from it is published beside
# the packages: the install then downloads a file the compositor can actually
# load, instead of one it silently refuses.
WALLPAPER_URL="https://josiaspires.github.io/chimera-install/wallpapers/bacher-erloest.png"
# second wallpaper source: upload.wikimedia.org refuses some networks, and the
# two-phase test once came out with a black desktop because of it. It has to be
# a PNG too: charawc decodes with libspng, and the old URL here was a .jpg saved
# under a .png name -- a wallpaper that never loaded. This one is our own site.
WALLPAPER_URL_2="https://josiaspires.github.io/chimera-install/wallpapers/brejo.png"
# pinned: the font is a release asset, not an apk
SPACEMONO_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/SpaceMono.zip"
WALLPAPER_FILE="/usr/share/backgrounds/bacher-erloest.png"

YES=0
ANSWERS=""
# spare device to keep apk's downloaded packages between installs (see
# APK_CACHE_DEV in the answer file); empty = no cache, apk uses the target fs
APK_CACHE_DEV=""
# forced screen mode, written as video=<SCREEN_MODE> (CONNECTOR:WxH[@Hz])
SCREEN_MODE=""
# extra kernel parameters appended to the cmdline (answer-file only)
KERNEL_EXTRA=""
DKEEP=0                  # keep go/git after building booster
DROP_INITRAMFS_TOOLS="no" # yes = apk del initramfs-tools (booster replaces it)
BOOT_FALLBACK="yes"       # yes = keep an initramfs-tools entry as a rescue path
TWO_PHASE="no"            # yes = base now, booster+UKI by ~/finish-chimera-setup.sh
FASTFETCH="yes"           # yes = install fastfetch with the Glenda ASCII art
BLE="yes"                 # yes = install ble.sh (bash line editor)
STARSHIP="yes"            # yes = install starship prompt
FILEMANAGER="none"        # none|thunar|luciole
WALLPAPER="yes"           # no = do not download a wallpaper at all
AUTOLOGIN="yes"           # yes (with FDE) = log in on tty1 automatically
ROFI="yes"                # app menu (packaged)
NOTIFIER="mako"           # mako|none (Chimera main; Wayland-native, layer-shell)
SPACEMONO="yes"           # SpaceMono Nerd Font (release asset, not packaged)
ROFI_EMOJI="yes"          # rofi emoji picker (rofi script mode + wl-copy)
CLIPHIST="yes"            # cliphist + rofi picker on super+v (needs ROFI=yes)
BROWSER="none"            # none|librewolf (super+f)
PPD="yes"                 # power-profiles-daemon (power-saver/balanced/performance)
MPV="yes"                 # yes (desktop) = mpv + ~/.config/mpv/mpv.conf (vo=gpu, hwdec=vaapi)
PIPEMIXER="yes"           # yes = pipemixer TUI PipeWire volume control
BLUETOOTH="no"            # yes = bluez + bluetui (bluez pulls its dinit service and pipewire bluetooth)
STDCXX="yes"              # yes = libstdc++/libgcc runtime (Node/Electron/prebuilt apps); default/recommended
IMPALA="no"               # yes = impala TUI Wi-Fi manager (talks to iwd)
VIRT_MANAGER="no"         # yes = virt-manager + QEMU/KVM virtual machines
# charawc speaks wlr-output-management, so wlr-randr finally does something
WLR_RANDR="yes"           # wlr-randr (output mode/scale/rotation control)
SSHD="yes"                   # yes = enable sshd
SYSLOG="yes"                 # yes = enable syslog-ng (/var/log/messages); default/recommended
NM_WIFI="iwd"                # iwd|wpa_supplicant (backend do NetworkManager)
EDITOR_BIN="nano"            # default editor (nano|vi|hx)
# session-lock client for super+l. hyprlock is what was asked for, but
# Chimera does not package it; swaylock speaks ext-session-lock-v1, which
# neuswc (libswc) implements -- the compositor only has to be running.
LOCKER="swaylock"            # swaylock|none
SCREENSHOT="grim"            # grim|none (grim + slurp for area grabs)
PORTALS="yes"                # yes = xdg-desktop-portal + the gtk backend
WIREGUARD="no"               # yes = wireguard-tools + wg-quick + nftables + openresolv (VPN client)
EXTRAS_URL="https://raw.githubusercontent.com/JosiasPires/chimera-install/main/extras"
# prebuilt charaWC stack (built in CI, nothing compiled on the target). Defaults
# the chimera-suckless overlay; override to use your own repository.
PREBUILT_REPO="https://josiaspires.github.io/chimera-install/apk/extra/x86_64"
# Overridable from an answer file (PREBUILT_REPO=...) or by editing this line.
# If the repository publishes a valid APKINDEX.tar.gz, apk can add the packages
# by name and track them; otherwise the installer falls back to listing the
# directory through the GitHub API and installing the .apk files by URL.
PREBUILT_KEY=""              # optional explicit key URL; otherwise <repo>/keys/NAME decides
# sha256 of the repository public key file, pinned here on purpose: the key is
# fetched and hashed BEFORE the disk is wiped, and a mismatch aborts the
# install. There is no --allow-untrusted fallback. Override it in an answer file
# together with PREBUILT_REPO/PREBUILT_KEY when pointing at another repository.
PREBUILT_KEY_SHA256="a5f89e964e2a7bb7b9be5de57a1af3950c02b197710182b0b8af3df43d79ba7f"

# runtime facts filled in by preflight
UEFI_BOOT=0
BIOSBOOT_PART=""
BOOT_PART=""
ESP_PART=""
SWAP_PART=""
ROOT_PART=""
ROOT_DEV=""
ESP_IS_BOOT=0
CRYPT_NAME="cryptroot"
KVER=""
UCODE_IMG=""
HAVE_EFIVARS=0

# ---------------------------------------------------------------------------
# logging / ui primitives
# ---------------------------------------------------------------------------
