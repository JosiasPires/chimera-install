# Answer files and CLI flags

## Non-interactive answer files

Every question can be answered from a file, which makes re-installs and testing
reproducible:

```sh
sh chimera-install.sh -y -a answers.txt
```

Three ready-made files live in [`examples/`](https://github.com/JosiasPires/chimera-install/tree/main/examples):

| File | What it installs |
| --- | --- |
| `answers-minimal.txt` | the smallest working system (no desktop, encrypted root) |
| `answers-desktop.txt` | EFISTUB + UKI + LUKS, charawc from the prebuilt overlay, thunar, swaylock, grim |
| `answers-luciole.txt` | the same desktop with **luciole** as file manager and portal file picker |

Format: `KEY=VALUE`, one per line, `#` for comments. Keys:

```
DISK FIRMWARE ZRAM ZRAM_FRAC FDE FDE_PASS ESP_SIZE KERNEL INITRAMFS
BOOTLOADER SECUREBOOT HOSTNAME_T TIMEZONE KEYMAP LOCALE NETSTACK
GRUB_SERIAL DESKTOP EXTRA_PKGS
USER_NAME USER_GROUPS SBCTL_MS WALLPAPER_URL USER_SHELL ROOT_PASS
USER_PASS DKEEP DROP_INITRAMFS_TOOLS BOOT_FALLBACK TWO_PHASE FASTFETCH
BLE STARSHIP FILEMANAGER WALLPAPER AUTOLOGIN ROFI NOTIFIER SPACEMONO
EXTRAS_URL PPD WLR_RANDR PORTALS WIREGUARD ROFI_EMOJI BROWSER LOCKER
SCREENSHOT PREBUILT_REPO PREBUILT_KEY PREBUILT_KEY_SHA256 SSHD SYSLOG PIPEMIXER MPV BLUETOOTH STDCXX IMPALA VIRT_MANAGER NM_WIFI EDITOR
EDITOR_BIN APK_CACHE_DEV APK_CACHE_FORMAT KERNEL_EXTRA SCREEN_MODE
XKBLAYOUT XKBVARIANT CLIPHIST
```

Example (`-y` skips only the final confirmation, nothing else):

```sh
DISK=/dev/nvme0n1
FIRMWARE=uefi
BOOTLOADER=uki
SECUREBOOT=no
ESP_SIZE=1G
FDE=yes
FDE_PASS=correct horse battery staple
ZRAM=yes
ZRAM_FRAC=4
KERNEL=linux-stable
INITRAMFS=booster
HOSTNAME_T=chimera
TIMEZONE=America/Sao_Paulo
KEYMAP=br-abnt2
LOCALE=pt_BR.UTF-8
ROOT_PASS=changeme
USER_NAME=user
USER_PASS=changeme
USER_SHELL=/bin/bash
NETSTACK=iwd
DESKTOP=yes
```

The script reads its answers from `/dev/tty`, so it can be piped into a shell
just as well as run from a file. Note that the live ISO has **`fetch`**, not
`curl`/`wget` (they are not in `base-full`):

```sh
fetch -qo /tmp/chimera-install.sh \
  https://raw.githubusercontent.com/JosiasPires/chimera-install/main/chimera-install.sh
sh /tmp/chimera-install.sh
```

On a system that has `curl`, `curl -fsSL <same URL> | sh` works too. Piping is
safe for the prompts because they read and write `/dev/tty`, not stdin.

### Keyboard layout and clipboard history

* `XKBLAYOUT` / `XKBVARIANT` set the Wayland XKB layout (for example `us` and
  `colemak`, or `br` and `abnt2`). They default to the console `KEYMAP` when
  empty (`br-abnt2` → `br abnt2`, `us-intl` → `us intl`, `uk` → `gb`). The
  installer writes them to `/etc/default/keyboard` and exports
  `XKB_DEFAULT_LAYOUT` / `XKB_DEFAULT_VARIANT` in `~/start-charawc.sh`.
* `CLIPHIST=yes` enables the `cliphist` clipboard history and the `super+v` rofi
  picker (needs `ROFI=yes` and `DESKTOP=yes`; installs `cliphist` and
  `wl-clipboard`). Text and image clipboard changes are watched separately;
  binary images and local `file://…jpg` links copied by luciole show thumbnails
  in the rofi picker (cliphist 0.7 list output is decoded by `cliphist-menu`).

## Notes on answer keys

Unknown keys are an error: a typo does not get silently ignored. Keys from the
previous stack (`MOJITO`, `WAWA`, `SWIV`, `CHUM`, `WALLUST`, `SCREENLOCK`,
`WAYLAND_IMPL`, `KMSCON`, `SWAP_SIZE`, `HST`, `NEAR`, `DESKTOP_SOURCE`,
`CPORTS`, `CPORTS_TEMPLATES`) and `DRM_DRIVER` (there is one `neuwld` for every
GPU now) are recognised and ignored with a warning, so an old file still
installs.

* `SYSLOG=yes` is the default: `syslog-ng` is enabled and daemon messages go
  to `/var/log/messages`. `SYSLOG=no` leaves it disabled (recommended to keep
  it on so compositor and launcher failures are visible).
* `BLUETOOTH=yes` installs `bluez` + `bluetui` and enables the `bluetoothd`
  dinit service (`bluez` pulls `bluez-dinit` and `pipewire-bluetooth` itself).
  Run `bluetui` in `foot` to scan/pair/connect devices.
* `PIPEMIXER=yes` (default) installs `pipemixer`, a TUI PipeWire volume
  control (run `pipemixer` inside a terminal). Volume media keys use `wpctl`
  from wireplumber, not `pamixer` (which Chimera does not package).
* `MPV=yes` (default on desktop) installs `mpv` and writes
  `~/.config/mpv/mpv.conf` with `vo=gpu` and `hwdec=vaapi`, so playback uses
  the GPU for output and VA-API hardware decoding on AMD/Intel GPUs. `MPV=no`
  omits both the package and the config; the option is only asked in desktop
  installs and ignored when `DESKTOP=no`.
* `WIREGUARD=yes` (default `no`) installs `wireguard-tools`,
  `wireguard-tools-wg-quick`, `nftables` and `openresolv`, so a config in
  `/etc/wireguard/<iface>.conf` works with `doas wg-quick up <iface>`; a `DNS =`
  line is applied through openresolv and restored on `wg-quick down`.
* `STDCXX=yes` (default/recommended) installs Chimera's `gcc-stdc++-libs`
  (`libstdc++.so.6`) and `libgcc-chimera` (`libgcc_s.so.1`). These are the
  runtime libraries needed by musl Node.js and Electron/prebuilt binaries such
  as Hermes Agent. They are Chimera packages, not copies from Alpine; set
  `STDCXX=no` to omit them.
* `IMPALA=yes` installs `impala`, a TUI Wi-Fi manager that talks to `iwd`
  (default `no`; select it together with `NETSTACK=iwd`).
* `VIRT_MANAGER=yes` installs `virt-manager`, `qemu`, `qemu-system-x86_64` and `libvirt`, enables the
  modular libvirt dinit services (`virtqemud`, `virtnetworkd`, `virtstoraged`,
  `virtnodedevd`, `virtlogd`, `virtlockd`) and adds the login user to the
  `libvirt` and `kvm` groups (default `no`).

Other flags: `-l FILE` (log), `-t DIR` (target mountpoint), `-c` (check only,
nothing is written), `-y` (skip the final confirmation), `-h`.
