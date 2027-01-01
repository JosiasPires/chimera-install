# chimera-install

An interactive, single-file installer for a **lean Chimera Linux** system built
around a **pure Wayland** desktop (charawc / neuswc / neuwld), with optional full
disk encryption, a Booster initramfs, four different boot paths, zram swap,
`bash` as the login shell, `iwd` for wireless and `foot` as the terminal.

It is meant to be fetched and run from the Chimera live ISO (base image), not
from another distribution:

```sh
# inside the Chimera live environment, as root
fetch -qo chimera-install.sh \
  https://raw.githubusercontent.com/JosiasPires/chimera-install/main/chimera-install.sh
sh chimera-install.sh
```

The live image ships `fetch` (chimerautils); it has neither `curl` nor `wget`.
Prebuilt `apk` packages (the Wayland stack and luciole) come from this project's
own overlay, `https://josiaspires.github.io/chimera-install/apk/extra/x86_64`.

The script never touches anything outside the disk you select, and it refuses
to run unless it finds `chimera-bootstrap` (i.e. it thinks it is on a Chimera
live medium).

```
==> Preflight checks
    live media detected
    booted in UEFI mode
    network is up and the Chimera repository is reachable
==> ...
```

---

## 1. What you get

| Area | Default | Alternatives |
| --- | --- | --- |
| Firmware | auto-detected | `uefi`, `bios` |
| Bootloader | `efistub` (UKI, no bootloader) | `uki` (UKI + systemd-boot menu), `systemd-boot`, `grub` |
| Secure Boot | off | `sbctl` signing of the UKI (`uki`, `efistub`; the systemd-boot path is not offered it) |
| Root filesystem | `ext4` | — |
| Encryption | LUKS2, argon2id, root only | off |
| `/boot` | inside root | separate ext4 (GRUB + LUKS), or the ESP itself (systemd-boot / UKI) |
| Initramfs | `booster`, from this project's `.apk` (source build only if the overlay lacks it) | `initramfs-tools` (Chimera default, always available) |
| Kernel | `linux-stable` | `linux-lts` |
| Shell | `bash` | any shell present in the target |
| Network | `iwd` + `dhcpcd` | `networkmanager`, `none` |
| Swap | none | zram only (`ram/N`, zstd, swappiness 100) — there is no disk swap partition |
| Terminal | `foot` | — |
| CPU microcode | detected (AMD/Intel) and loaded early | — |
| Desktop | charawc stack, prebuilt packages on request | built in CI from the cports templates in this repository |

Everything is asked interactively with `dialog` menus, and every answer can be
pre-seeded from a file (see [§4](#4-non-interactive-answer-files)).

---

## 2. Requirements

* A Chimera **live ISO** booted on the target machine (`base` image is enough,
  the desktop images work too).
  * Grab one from <https://chimera-linux.org/downloads/>.
* Network connectivity from the live system — this is a **network
  installation**, `chimera-bootstrap` downloads the base system from
  `repo.chimera-linux.org`.
  * Wired: nothing to do, `dhcpcd`/NetworkManager in the live image picks it up.
  * Wireless: the live image has NetworkManager. Use `nmtui`, or
    `apk add iwd && iwctl`.
* Root privileges (the live image logs in as `root` / `chimera`).
* A disk of at least 4 GiB (`-c` warns below 8 GiB; the ESP takes 1 GiB for the
  efistub/uki/systemd-boot layouts and 512 MiB for GRUB).

The installer prints an environment check you can run without touching disks:

```sh
sh chimera-install.sh -c
```

---

## 3. Interactive walkthrough

`sh chimera-install.sh` asks, in this order:

**Storage and boot**

1. **Target disk** — every block device ≥ 4 GiB that is not the live medium.
   *The disk is erased completely.*
2. **Firmware** — `uefi` or `bios` (only asked when the live session was booted
   in BIOS mode and you may want UEFI anyway).
3. **Boot path** — `efistub` (EFI stub + UKI, no bootloader, the default),
   `uki` (UKI plus a systemd-boot menu), `systemd-boot`, or `grub`.
   The two UKI paths then offer Secure Boot signing and, if enabled, whether to
   enroll **Microsoft's certificates** too (default: yes — without them, option
   ROMs, GPU firmware and shim-based chains stop loading).
4. **zram** (on by default, size as a fraction of RAM). There is no disk swap
   partition: this installer does not create one.
5. **Full-disk encryption** (optional): LUKS2 on the root partition; the
   passphrase is asked twice (`FDE=yes` + `FDE_PASS` in an answer file).

**System**

6. **Kernel** (`linux-stable` / `linux-lts`), **initramfs**
   (`booster` / `initramfs-tools`), **hostname**, **timezone**, **keymap**,
   **locale**.
7. **root password**, then an optional unprivileged user (name, password,
   supplementary groups; `wheel,video,input,render,audio,network` by default).
8. **Network stack** — `iwd`+`dhcpcd`, NetworkManager, or nothing; with
   NetworkManager you also pick the wifi backend (`iwd` / `wpa_supplicant`).

**Desktop (only when the Wayland stack is enabled)**

9. **Wayland stack** itself (one `neuwld` package covers every GPU; there is no
   DRM backend question).
10. **Shell** — bash + ble.sh + starship, each optional; fastfetch (Glenda);
    file manager, one of **thunar** (GTK3, `gvfs`) or **luciole** (native
    Wayland, GLES — it also becomes the portal file picker, see "File manager
    and file picker" below); whether to download a default wallpaper.
11. **Extra tools**, each one can be refused: rofi and its emoji mode, the
    notification daemon (`mako` or none), SpaceMono Nerd Font, browser
    (`librewolf` on `super+f`, or none), power-profiles-daemon, a forced screen
    mode (`SCREEN_MODE`). The bar is `charabar`, which the compositor starts
    with the values from its own config, so it is not a separate question.
12. **Desktop extras** — wlr-randr, the **screen lock** (`swaylock` on
    `super+l`), **screenshots** (`grim` + `slurp`), clipboard history (`cliphist` on
`super+v`) and xdg-desktop-portal
    with its GTK backend.

**Services**

13. **sshd**, **syslog-ng** (`SYSLOG=yes` writes `/var/log/messages`; off by
    default), wireguard-tools + openresolv (off by default) and the default
    **editor**. Nothing here is a packaging question: the desktop comes from
    `.apk` packages.

A summary is shown before anything is written; `Abort` exits without touching
the disk.

---

## 4. Non-interactive answer files

Every question can be answered from a file, which makes re-installs and testing
reproducible:

```sh
sh chimera-install.sh -y -a answers.txt
```

Three ready-made files live in [`examples/`](examples/):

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
SCREENSHOT PREBUILT_REPO PREBUILT_KEY PREBUILT_KEY_SHA256 SSHD SYSLOG NM_WIFI EDITOR
EDITOR_BIN APK_CACHE_DEV APK_CACHE_FORMAT KERNEL_EXTRA SCREEN_MODE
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

Other flags: `-l FILE` (log path), `-t DIR` (target mountpoint), `-c` (check
only), `-h`.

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

---

## 5. Disk layout

GPT in every case. The 1 MiB BIOS-boot partition only exists in the GRUB
layout, where BIOS/GPT needs it; with EFISTUB, UKI or systemd-boot the ESP is
partition 1 (firmware only falls back to removable-media boot on a disk whose ESP
is easy to find, and a BIOS-boot stub in front of it stopped OVMF from trying the
disk at all).

### GRUB (`BOOTLOADER=grub`)

```
p1  1 MiB    BIOS boot
p2  512 MiB  ESP (FAT32)            -> /boot/efi
p3  1 GiB    ext4 (only when FDE)   -> /boot
p4  [swap]   Linux swap           (optional)
pN  rest     ext4 root (or LUKS2 → ext4)
```

With FDE and GRUB, `/boot` **must** live outside the container. Otherwise
`grub-install` aborts with:

```
attempt to install to encrypted disk without cryptodisk enabled.
Set `GRUB_ENABLE_CRYPTODISK=y'
```

and, if you do enable it, GRUB asks for the passphrase *and then* the initramfs
asks again. Keeping `/boot` on a plain ext4 partition gives exactly one prompt,
handled by Booster.

### systemd-boot / UKI / EFISTUB (`BOOTLOADER=systemd-boot|uki|efistub`)

```
p1  512 MiB  ESP (FAT32)            -> /boot
pN  rest     ext4 root (or LUKS2 → ext4)
```

The ESP itself is `/boot`, as systemd-boot expects (kernel, initramfs/UKI and
loader entries all live there, so nothing has to be decrypted by the
bootloader).

Whichever the layout, `ESP_SIZE` can be overridden (`512M`, `1G`, ...).

---

## 6. Boot paths in detail

### 6.1 GRUB

* UEFI: `grub-install --target=x86_64-efi --efi-directory=/boot/efi`.
  Without EFI variables (see §10) it adds `--no-nvram --removable` and drops a
  copy at `EFI/BOOT/BOOTX64.EFI` so the firmware still finds it.
* BIOS: `grub-install --target=i386-pc`.
* `/etc/default/grub` gets `console serial` + `serial --unit=0 --speed=115200`
  when `GRUB_SERIAL=yes` is set in the answer file (there is no wizard question for it: a machine with a screen never needs a serial console, and a headless one is scripted anyway).
* With Booster, a dedicated `/etc/grub.d/40_custom` entry is generated, because
  GRUB cannot find the image by name on its own (`booster-<kver>.img`):

```
menuentry "Chimera Linux (linux-stable, booster)" {
    search --no-floppy --fs-uuid --set=root <uuid of /boot, or of / when /boot is inside root>
    linux /boot/vmlinuz-<kver> root=UUID=<root fs uuid> rw loglevel=4
    initrd /boot/booster-<kver>.img
}
```

### 6.2 systemd-boot

* `bootctl --esp-path=/boot install` (plus `--no-variables` when the live
  session has no EFI variables).
* `/boot/loader/loader.conf` with `default 00-booster-<kver>` (or the first
  `chimera-*.conf` entry when `BOOT_FALLBACK=no`), `timeout 3`, `console-mode max`
  and `editor no`.
* `gen-systemd-boot` writes the entries for the initramfs-tools image; the
  installer adds exactly one of its own, `/boot/loader/entries/00-booster-<kver>.conf`,
  so the Booster image is the default without touching the generated ones.

### 6.3 EFI stub + UKI (`BOOTLOADER=efistub`)

* `ukify build --linux /usr/lib/modules/<kver>/boot/vmlinuz-<kver>
  --initrd /boot/booster-<kver>.img --cmdline "…" --uname <kver>
  --output /boot/EFI/Linux/chimera.efi` (package `systemd-boot-ukify`). The
  kernel is read from the module tree inside the encrypted root.
* **Two fixed names**, `chimera.efi` and `chimera-rescue.efi`: a kernel upgrade
  replaces the image in place, so the NVRAM entry never has to change. The
  previous image is kept as `chimera.efi.prev`.
* **No `bootctl`**: nothing is installed on the ESP to hold a menu. `efibootmgr`
  creates the entries themselves (`Chimera Linux`, `Chimera Linux rescue`; the
  loop creates the rescue entry first and the primary one after it so that the
  primary lands at the top of `BootOrder`), and the same signed image is copied
  to `EFI/BOOT/BOOTX64.EFI` for the removable-media path.
* `/boot/vmlinuz-<kver>` is deleted once the signed image exists — see §"I don't
  want the raw kernel on the ESP" below.

### 6.4 UKI plus a systemd-boot menu (`BOOTLOADER=uki`)

Same `ukify` command, different output: `/boot/EFI/Linux/00-booster-<kver>.efi`
(and `chimera-fallback-<kver>.efi` when `BOOT_FALLBACK=yes`; without a fallback
the single image is `chimera-<kver>.efi`). Here `bootctl
--esp-path=/boot install` runs, so the firmware has a menu that discovers
`EFI/Linux/*.efi` by itself, and the installer sets it as the default entry.
A new kernel means a new file name, which `gen-systemd-boot`/`bootctl` pick up
without help.

In both paths the initramfs is embedded in the UKI and the kernel command line is
baked in — the `.efi` file is self-contained, which is also what makes it
signable.

### 6.5 Secure Boot (`SECUREBOOT=yes`)

`sbctl` (available in the Chimera repositories, 0.18) is installed and:

1. `sbctl create-keys` (once),
2. `sbctl enroll-keys --microsoft` **or** `sbctl enroll-keys` (your choice,
   asked in the wizard: with or without Microsoft's certificates) **if the
   firmware is in setup mode**, otherwise the installer prints the exact command
   for you to run later,
3. `sbctl sign -s` on the UKI and on `systemd-bootx64.efi` + `BOOTX64.EFI`,
4. `sbctl list-files` so you can see what is enrolled.

Caveats that matter:

* Enrolling your own keys **bricks boot until you sign everything**, including
  option ROMs on some GPUs, so keep Microsoft's keys (`--microsoft`) unless you
  really know you do not need them.
* In a VM (OVMF) you have to clear the variables / enable setup mode first;
  with libvirt this means recreating the NVRAM file.
* Signing is only as useful as the kernel you sign: with a UKI the kernel,
  initramfs and cmdline are covered; `/boot` on the ESP is not.

---

## 7. Initramfs: Booster

Booster is not packaged in Chimera upstream, but this project publishes it in
the prebuilt `.apk` overlay, so a normal install just installs the package. The
commands below are the fallback `build_booster()` runs when the overlay has no
booster, with the repository's Go toolchain:

```sh
cd generator && CGO_ENABLED=0 go build -o booster-bin       # -> /usr/bin/booster
cd init      && CGO_ENABLED=0 go build -o init-bin          # -> /usr/lib/booster/init
```

`/etc/booster.yaml` gets:

```yaml
compression: zstd
# neither ext4 nor the disk driver are discovered reliably from a chroot whose
# /proc belongs to the live system -- name them explicitly
modules_force_load: ext4,virtio_pci,virtio_blk,nvme,ahci,sd_mod,usb_storage
vconsole: true               # keymap before the LUKS prompt
```

`vconsole: true` makes booster read `/etc/vconsole.conf` (`KEYMAP=`) **and**
`/etc/locale.conf` (`LANG=`) and bundle the keymap/font data, which is what
gives you the right keyboard at the LUKS prompt. The installer therefore writes
both files from the answers (Chimera itself only uses
`/etc/default/keyboard` + console-setup).

Four non-obvious things this installer handles, all found by testing:

1. **`--kernel-cmdline` does not exist** in booster 0.13. The init reads the
   real kernel command line at boot, supplied by the bootloader; the generator
   only needs `--kernel-version`.
2. **`vconsole: true` requires `/etc/vconsole.conf`** — the installer writes it
   from the chosen keymap (`KEYMAP=br-abnt2`), which is what makes the LUKS
   passphrase prompt use the right keyboard.
3. **Chimera's kernel package ships the module tree twice**
   (`/usr/lib/modules/<ver>/kernel/…` and `<ver>/apk-dist/kernel/…`). Booster
   indexes every `*.ko*` it finds and the duplicate names break its
   `modules.dep` resolution:

   ```
   modules.dep: unable to resolve module name for kernel/arch/x86/events/amd/power.ko.zst
   ```

   The installer moves `apk-dist` out of the tree while the image is built and
   restores it immediately afterwards.
4. **The disk driver has to be in `modules_force_load`, not just `ext4`.** When
   booster cannot see the root device it does not fail: `mount_timeout` defaults
   to *wait for ever*, so the boot is completely silent — no panic, no serial
   line, idle CPU, and a correctly signed UKI. That looked exactly like a Secure
   Boot problem and cost three installs. With a LUKS root the crypttab path
   loads the storage modules on the way, which is why only unencrypted installs
   hung. `booster.log=debug,console` on the kernel command line is the switch
   that shows it (it stops right after `loading keymap file /console/keymap` and
   `dmesg` never mentions `vda`).

### Kernel upgrades

Booster's documentation recommends driving UKIs through `kernel-install(8)` with
`layout=uki`, `initrd_generator=booster` and `uki_generator=ukify` — but Chimera
ships **no `kernel-install`** (there is no `/usr/lib/kernel/install.d`), and apk
v3 has no commit hooks, so nothing would regenerate the image or the UKI after a
kernel upgrade. The kernel package's own hook only refreshes the
initramfs-tools image.

That is why the installer writes `/usr/local/sbin/chimera-kernel-refresh` and
hooks it into `/etc/kernel.d/60-uki`: Chimera's `base-kernel` trigger runs every
executable in that directory after it installs a kernel, which is the same place
`initramfs-tools` hooks itself in. There is no dinit service for this.

* it exits immediately when `/boot` already has an image/UKI for the installed
  kernel version;
* otherwise it rebuilds `/boot/booster-<kver>.img` (moving `apk-dist` aside) and
  then either rebuilds the UKI with `ukify` (same cmdline, `--microcode` when a
  microcode image is present) or rewrites the systemd-boot entry / GRUB custom
  entry to point at the new kernel.

You can also run it by hand after `apk upgrade`:

```sh
chimera-kernel-refresh          # only if needed
chimera-kernel-refresh --force  # always
```

Because booster has no initramfs-tools hooks, **CPU microcode** cannot ride
along inside its image. The installer installs Chimera's `ucode-amd-full` /
`ucode-intel-full` (chosen from `/proc/cpuinfo`) and chains that cpio image in
front of the initramfs in every boot path — `initrd /amd-ucode.img
/boot/booster-<kver>.img` for GRUB, an extra `initrd` line for systemd-boot, and
`--microcode` (or `--initrd /boot/amd-ucode.img:/boot/booster-<kver>.img`) for
`ukify`. With
`INITRAMFS=initramfs-tools` the regular `ucode-*-initramfs-tools` hooks do it
the Chimera way instead.

The resulting image is ~12 MiB uncompressed-ish (zstd) and contains
`dm_crypt.ko`, `ext4`, the keymap and the LUKS unlock code — no `cryptsetup`
binary is needed for the unlock itself because Booster implements LUKS natively.

`INITRAMFS=initramfs-tools` is the fallback: it uses Chimera's own
`update-initramfs`, adds `cryptsetup-scripts-initramfs-tools`, and sets
`KEYMAP=y` in `/etc/initramfs-tools/initramfs.conf` so the encrypted-root
prompt also honours your keyboard.

---

## 8. Full disk encryption

* `cryptsetup luksFormat --type luks2 --cipher aes-xts-plain64 --key-size 512
  --hash sha512 --pbkdf argon2id` on the root partition only.
* `/etc/crypttab`:
  `cryptroot UUID=<luks uuid> none luks,discard,x-initrd.attach`.
  The `x-initrd.attach` option is **required** for booster: only entries marked
  with it are bundled into the generated initramfs (booster's manpage states
  this explicitly). `discard` enables TRIM on SSDs.
* The kernel command line is `root=/dev/mapper/cryptroot` — booster's documented
  pairing for a crypttab-based unlock ("Entry for root with `x-initrd.attach` in
  the options and `root=/dev/mapper/<name>` in cmdline"). Booster creates the
  mapper, then mounts the ext4 filesystem inside it.
  * Alternatives booster also supports, if you ever rewrite this by hand:
    `rd.luks.name=<luks-uuid>=cryptroot root=/dev/mapper/cryptroot` with no
    crypttab at all, or `root=<the LUKS container device>` for the auto-named
    `/dev/mapper/root` case, or a GPT root partition GUID for zero-parameter
    autodiscovery.
* With GRUB, `/boot` is a separate plain partition (§5) — one prompt per boot.
* With systemd-boot/UKI, the ESP holds kernel + initramfs, still one prompt.
* The keymap used for the prompt is the one you picked (`vconsole.conf` for
  Booster, `KEYMAP=y` + console-setup for initramfs-tools).

---

## 9. zram, network, shell, terminal

### zram

`dinit-chimera` has first-class zram support (`zram-device` service plus the
`/etc/dinit-zram.d` snippets). The installer writes
`/etc/dinit-zram.d/zram0.conf`:

```
[zram0]
size = 1536M
algorithm = zstd
```

The value is **already resolved** at install time from `MemTotal / ZRAM_FRAC`,
because the packaged dinit-chimera (0.99.25) passes it straight to
`/sys/block/zram0/disksize` and rejects the arithmetic form `(/ ram 4)` that
newer releases document ("Invalid argument"). It then enables
`zram-device@zram0` — the instance name is part of the service name — and adds
the swap entry that actually activates it:

```
/dev/zram0 none swap defaults,pri=100 0 0
```

(The helper creates the device and runs `mkswap`; the generic swap unit in
`/etc/fstab` is what calls `swapon`.)

zram is the only swap. `vm.swappiness=100` is written to `/etc/sysctl.d`, because
compressed RAM swap wants to be used eagerly (it is cheaper than evicting page
cache). There is no disk swap partition, in any configuration.

### Network

* `iwd` + `dhcpcd` (default): both enabled; join a network with `iwctl`
  (`device list`, `station wlan0 scan`, `station wlan0 connect <SSID>`).
  Do **not** enable `iwd` next to NetworkManager.
* `networkmanager`: `networkmanager-dinit` default links, `nmtui`/`nmcli`.
* Repositories: the installer adds the `user` repository
  (`/etc/apk/repositories.d/02-repo-user.list`) because `iwd` lives there, not
  in `main`.

### Shell and terminal

* `bash`, set as the login shell of the created user; `root` keeps
  `/bin/sh`. `mksh` is not installed and nothing in the installer depends on it.
* The installer itself is POSIX `sh` and runs under the live ISO's `/bin/sh`,
  which is **not** `bash` — no arrays, no `local`, no `${x:1}`, no `[[ ]]`.
* `opendoas` with Chimera's default `/etc/doas.conf` (`permit persist :wheel`).
* `foot` + `foot-terminfo`, exported as `TERMINAL` via
  `/etc/profile.d/10-terminal.sh`, and used by the charawc bindings.

---

## 10. Wayland stack (charawc)

`charawc` is a tiling compositor built on `neuswc`/`neuwld`, with its IPC built
in. Every piece is published as an `.apk` in this repository's `extra`
category, so a normal install compiles nothing:

| package | |
| --- | --- |
| `neuwld` | DRM/EGL layer. One build for every GPU: `gbm` (Mesa) is tried first, then the 2D `amdgpu` SDMA 4.x backend, then `intel`, `nouveau` and the software `dumb` backend |
| `neuswc` | compositor toolkit, with the protocols this desktop needs: output management, layer shell with exclusive zones, session lock, idle notification, pointer constraints, input methods, and `wp_viewporter`/`wp_viewport` |
| `charawc` | the compositor, plus `charabar` (the bar) and `charactl` (control client) |

Nothing else has to be built: no `neuipc`, no separate bar, no wallpaper
program, no screenshot helper with its own dependencies.

### 10.1 One Lua file

`~/.config/charawc/config.lua`, and it **returns** one table:

```lua
return {
    mod = "logo",

    appearance = {
        wallpaper = { path = "/usr/share/backgrounds/bacher-erloest.png", mode = "fill" },
        titlebar = { enabled = false },  -- no compositor titlebars
    },

    bar = {
        enabled = true,
        position = "top",
        height = 30,
        font = "SpaceMono Nerd Font Propo 10",
        background = os.getenv("WALLUST_BAR_BACKGROUND") or "#282828",
        foreground = os.getenv("WALLUST_BAR_FOREGROUND") or "#D4BE98",
        modules = { left = { "clock" }, center = { "workspaces" }, right = { "network", "volume" } },
    },

    tiling = { enabled = true, layout = "master", gaps = { inner = 6, outer = 6 } },

    overview = { scope = "monitor", include_minimized = true, labels = true },

    bindings = {
        { key = "mod+t", spawn = { "foot" } },
        { key = "mod+a", spawn = { "rofi", "-show", "drun" } },
        { key = "mod+v", spawn = { "sh", "-c", "~/.local/bin/clipboard" } },
        { key = "mod+Tab", action = "overview" },
        { key = "mod+q", action = "close" },
    },
}
```

Two things about this file are worth knowing before editing it:

* **unknown settings are an error**, and **one unknown action rejects the whole
  file** — the session then starts on the built-in defaults, which look exactly
  like a working compositor with no bar and no wallpaper. Moving a window in the
  tiling is `tile_move_left`, not `move_left`; there is no `move_left`.
* because of the above, the installer validates the file with
  `charawc -C -c config.lua` and reports what the compositor said. It reads the
  output, not the exit status: `charawc -C` exits 0 while printing that it gave
  up on the file.

Reload a change with `super+shift+r`. A file that fails to parse is reported and
the running configuration is kept, so a bad edit cannot end the session.

### 10.2 Palette: wallust feeds foot, luciole, rofi, mako, charabar and swaylock

`wallust` (our `.apk`) reads the wallpaper and derives a 16-colour palette. The
session launcher runs it **before** charaWC starts, then sources
`~/.config/charawc/wallust.env`; the generated `config.lua` reads the bar/ring
colours from the environment (`WALLUST_BAR_*`, `WALLUST_RING_*`) with gruvbox
fallbacks, so charabar follows the wallpaper too. It writes the targets below,
all in `~/.config/wallust/wallust.toml` (each one only when the reader was
installed):

| target | why |
| --- | --- |
| `~/.config/foot/colors.ini` | `foot.ini` includes it, so only the colours change and the rest of the terminal config survives. foot 1.28 wants `[colors-dark]`/`[colors-light]` (it rejects the old `[colors]`) and `RRGGBB` without `#`, which is why the template uses the `strip` filter |
| `~/.config/luciole/colors.toml` | luciole's palette file: 28 Material roles in snake_case (`surface`, `on_surface`, `primary`, ...). luciole **watches** this file and swaps the palette live |
| `~/.config/rofi/colors.rasi` | the palette (`theme.rasi` does `@import "colors"`) **and** `inputbar { background-image: url(…) }`, pointing at the wallpaper wallust just read — so the photo behind the search box is the current wallpaper, not a bundled one |
| `~/.config/mako/colors` | the notification colours; `mako/config` pulls it in with `include=` |
| `~/.config/charawc/wallust.env` | `WALLUST_BAR_BACKGROUND/FOREGROUND/ACCENT/MUTED` and `WALLUST_RING_FOCUSED/UNFOCUSED` for `config.lua`; sourced by `start-charawc.sh` before the compositor |
| `~/.config/swaylock/config` | wallpaper `image=` (fill), palette colours, SpaceMono font and the centred indicator; written when `LOCKER=swaylock` |

`colors.toml` is not `settings.toml`: the latter holds the user's overrides, the
former is only the palette. The templates live in
`~/.config/wallust/templates/` (edit them), and the session launcher runs
`wallust run <wallpaper>` on every login, so a new wallpaper is a new palette —
and a new photo behind rofi's search box — without touching anything else. The
installer also runs it once, after rofi and mako have written their configs.

### 10.3 The wallpaper, the bar and the tiling

**The compositor draws the wallpaper itself**, through `libspng` — **PNG only**.
The installer downloads a PNG (`/usr/share/backgrounds/bacher-erloest.png`) and
only writes `appearance.wallpaper` when the file it has can load; otherwise the
desktop is the solid `background` colour. There is no wallpaper program to
configure and none to forget.

**The bar is `charabar`**, a separate process the compositor starts, restarts
and stops with the values it validated from the `bar` section. The generated
configuration follows the waybar look closely: clock on the left (`%H:%M,
%d/%m/%Y`), workspaces centred, network and volume on the right, height 30,
padding 10, spacing 4, SpaceMono Nerd Font 10, and wallust's palette. The
published `charabar` has no tray, temperature or battery module yet, and its
workspaces are numbered rather than the river runes, so those parts are
approximations. `exclusive = true` keeps windows out of the bar's strip. The
`super+v` clipboard history uses `cliphist` with a rofi custom mode
(`~/.local/bin/clipboard` + `~/.local/bin/cliphist-menu`) that decodes images to
previews and copies the original bytes back.

**Tiling is per workspace** and off by default upstream; this installer turns it
on with the `master` layout, gaps `inner = 6, outer = 6` and `master.ratio = 50`
like the river/rivertile setup (`-view-padding 6 -outer-padding 6`, `main-ratio
0.5`); focused/unfocused rings are `#D4BE98` / `#7F725B` from wallust.

**There are no compositor-drawn titlebars**: the generated config sets
`appearance.titlebar = { enabled = false }`, so every window (focused or not)
and the overview show none. `super+Tab` opens the overview; the text strip
under each card is the overview footer **label** (`overview.labels = true`),
not a titlebar. The labels are cached in a backend buffer and copied per frame,
with invalidation on title, size, scale/font and selection changes. Partial-width
fills copy blocks from a 256x256 solid tile kept in a 16-entry LRU cache (4 MiB),
which takes the 6-window overview from 30 fps to ~52 fps while 1 and 2 windows stay
at 60 fps; `wp_viewporter` is implemented in `neuswc`, so `mpv --vo=gpu` and
`mpv --vo=wlshm` work without a preload, and `--vo=gpu --hwdec=vaapi` decodes
H.264 1080p on the GPU (VA-API active, ~8.5% mpv CPU against ~43% with
`--hwdec=no`). The remaining limits are in `site/packages.md`.

### 10.4 Session, lock and screenshots

`~/start-charawc.sh` runs `swc-launch charawc` on the tty, starts a session
D-Bus daemon (the notification daemon and the portals need one, and the
compositor's own session entry is not used here) and waits for the compositor.
Programs that should come up with the session go in `exec_once` inside
`~/.config/charawc/config.lua`: the compositor starts them itself, keeps them
across a reload and stops them when it exits — the launcher owns nothing but the
compositor, and there is no `autostart.sh`.

`swc-launch` is setuid root, so the user needs no `video`/`render`/`input`
groups for this part. `super+l` locks with `swaylock` — Chimera does not package
`hyprlock`, and both speak `ext-session-lock-v1`, which neuswc (`libswc`)
implements. The generated `~/.config/swaylock/config` uses the wallpaper as
`image`, `scaling=fill`, the wallust palette, SpaceMono Nerd Font 24 and a
centred thin indicator; upstream swaylock has no clock/date or background blur,
so those hyprlock features are not reproduced. `super+p` grabs an area with
`grim` + `slurp`, `Print` grabs the whole output; `super+BackSpace` opens the
rofi power menu (`~/.local/bin/powermenu`).

Audio, brightness and media keys (`XF86AudioRaiseVolume/LowerVolume/Mute`,
`XF86MonBrightnessUp/Down`, `XF86AudioPlay/Prev/Next/Media`) use `pamixer`,
`brightnessctl` and `playerctl`; volume keys signal charabar with `SIGUSR1`.

**Keyboard layout:** `neuswc`/charaWC build the keymap with libxkbcommon from
`XKB_DEFAULT_LAYOUT`/`XKB_DEFAULT_VARIANT` (the libinput seat passes NULL rule
names, so libxkbcommon reads those environment variables). The installer asks
for an XKB layout and variant (answer keys `XKBLAYOUT`/`XKBVARIANT`), writes
them to `/etc/default/keyboard` and exports them in `~/start-charawc.sh`; when
left empty they are derived from the console `KEYMAP` (`br-abnt2` → `br abnt2`,
`us` → `us`, `us-intl` → `us intl`, `uk` → `gb`, etc.). Console keymap and XKB
layout are separate namespaces, so `KEYMAP` and `XKBLAYOUT`/`XKBVARIANT` can
differ; the example answers use console `br-abnt2` with Wayland `us colemak`,
matching the river setup.

The compositor's log is `~/.config/charawc/log/charawc.log`, deliberately
outside the runtime directory: a desktop that comes up blank is exactly the case
where the log has to survive a reboot.

### 10.5 The packages

There is one path: the `.apk` packages this project's CI builds from the
templates in `cports/` and publishes next to this documentation. The installer
installs them by name, so `apk` owns them — they upgrade and uninstall like any
other package, and no compiler is involved on the target machine.

Building them yourself is a separate, developer errand: `cports/README.md` has
the commands. For the desktop stack the installer clones and compiles nothing —
that path is all `.apk`. The exceptions are the optional `ble.sh` (cloned and
`gmake install`ed for the bash shell) and the booster fallback described in §7,
which only runs when the overlay has no booster package.

---

## 11. Services, logging and memory

**Logging is opt-in.** `syslog-ng` ships with `base-full` but is left disabled;
`SYSLOG=yes` enables it and daemons write to `/var/log/messages`. Off is the
default because nothing here needs a log daemon, but note the cost of that
choice: anything that logs through `/dev/log` (swc-launch, for one) loses its
messages, which is exactly how a compositor failure went unexplained for a whole
session. `SYSLOG=yes` is the switch when debugging.

**chrony** stays disabled (`dinitctl enable chrony` to change that); the clock is
not worth 7 MB of RSS on a machine that syncs at boot anyway.

**Audio keeps the distribution default.** pipewire, wireplumber and
pipewire-pulse autostart at login. `~/bin/audio on|off|status` is only a switch
for when you want them gone.

**No automount daemon.** `devmon` on Chimera is *not* an automounter: it is
`/usr/lib/dinit.d/early/helpers/devmon`, the device monitor behind
`early-devmon` that dinit uses for device dependencies, and masking it breaks
services that wait on devices. thunar mounts removable media through gvfs on
click, or you mount by hand.

**The seat is always elogind + turnstiled.** `swc-launch` can open the DRM
without a seat manager, but everything that expects a session — audio,
notifications, screenshots, gvfs mounting — degrades quietly without one.

### The console

tty1 gets an agetty with autologin (only when `FDE=yes`: without disk encryption
autologin would give anyone at the keyboard a logged-in desktop), and the shell
there starts the compositor.
There is no userspace console replacement in the image: `kmscon` is not packaged
in Chimera (absent from `main` and `user`, and there is no template in `cports`),
so the console is the kernel's own fbcon.

### File manager and file picker (`FILEMANAGER`)

`FILEMANAGER` takes `none`, `thunar` or `luciole`:

* **thunar** — GTK3, pulls `gvfs` for the trash and for remote/mount points.
  Nothing else is installed.
* **luciole** — native Wayland (GLES, no GTK), from this project's own apk
  repository. It also ships an **xdg-desktop-portal backend**, so the same
  choice makes it the file dialog of every portal-aware application. The
  installer then adds `xdg-desktop-portal` plus `xdg-desktop-portal-gtk` (the
  catch-all backend) and writes:

  ```ini
  # ~/.config/xdg-desktop-portal/portals.conf
  [preferred]
  default=gtk
  org.freedesktop.impl.portal.FileChooser=luciole;gtk
  ```

  Without `portals.conf` the portal has no configuration at all (`gtk.portal`
  and `luciole.portal` both claim `FileChooser`, and nothing says which wins).
  The `gtk` fallback keeps working if luciole is removed later, and stays in
  charge of the other interfaces: the packaged `gtk.portal` provides
  `AppChooser`, `Print`, `Notification`, `Inhibit`, `Access`, `Account`,
  `Email`, `DynamicLauncher`, `Lockdown` and `Settings`.
  `xdg-desktop-portal` is D-Bus activated — no dinit unit to enable.

Measured on the same headless sway (pixman compositor, llvmpipe for GL,
identical warm cache), three runs each, PSS summed over the process tree:

| | startup (first window) | PSS |
| --- | --- | --- |
| thunar 4.20 | 365 / 369 ms | 53.5 / 55.4 MiB |
| luciole 0.1.0 (the stack now ships 1.3.0) | 345 / 347 ms | 222 / 226 MiB |

Cold first start: 821 ms (thunar) against 898 ms (luciole). Luciole is slightly
faster to first window and much heavier in RAM **in this measurement**, and the
breakdown says why: 69.2 MiB in `libLLVM.so` and 14.1 MiB in `libgallium` are
the **software rasterizer** (llvmpipe) it needs on a machine with no GPU. Thunar
renders with cairo and never loads them. On real hardware the driver is not
loaded per process in the same way, so treat 226 MiB as an upper bound, not as
the number you will see on a laptop — the harness has no GPU to measure the
other side.

### What actually costs memory

Measured, to keep expectations honest: stopping the audio stack, gvfs, syslog-ng
and chrony moved `MemAvailable` from 5487 to 5500 MB — **13 MB**, not the ~70 MB
their RSS suggests, because RSS counts every shared page once per process. The
idle breakdown of a 6 GiB VM is:

```
AnonPages    32 MB   the processes themselves (charawc is under 20 MB of RSS)
Slab         63 MB   kernel objects, 48 MB unreclaimable
Cached      157 MB   page cache, reclaimable
VmallocUsed  32 MB   per-subsystem allocations
modules      16 MB   in 128 loaded modules
```

The userspace floor of this stack is roughly 30 MB; the rest is the kernel. That
is why a custom kernel is the lever for RAM, and why the service diet only buys
a handful of megabytes.

---

## 12. What the install keeps

`base-full` plus a small package set on top, no firmware bundle unless the
hardware needs it, and `systemd-boot-ukify` only when a UKI is actually built.
Nothing is trimmed from `/var/cache/apk`, `apk-dist`, locales or fonts: it would
not change what runs.

---
### The repository key

The overlay at `josiaspires.github.io/chimera-install/apk` is signed. The index
carries a `.SIGN.RSA.<name>` block and the public key is published next to a
`NAME` file that says which name `apk` has to find in `/etc/apk/keys`; the
installer reads `NAME`, downloads that key and saves it under that name.

Without `APK_SIGN_KEY` in the repository secrets, CI generates a fresh key on
every run, so the published name changes each deploy and a system that already
trusts the old key stops verifying. Set the secret (PEM private key) to keep
`ci.rsa`/`ci.rsa.pub` stable.

### Build time in CI

One package dominates: measured on a full run, `luciole` takes about eight
minutes of the ten the `apks` job spends building, while `booster`, `neuwld`,
`neuswc`, `charawc` and `wallust` together take a little over one.

Measured: a full run takes about 13 minutes; a run where no package changed
takes **1.6 minutes**.

So the job does not rebuild what did not change. It publishes
`/apk/build-manifest.txt` listing, for every package, the `sha256` of its
`template.py` plus its `patches/` and the `.apk` that came out of it, together
with the `cports` ref. The next run downloads a package back from the published
repository instead of compiling it when that hash still matches; when the
`cports` ref moves, everything is rebuilt. To force a full rebuild, run the
workflow by hand with `rebuild_all` checked.

Only `cports/sources` is cached: the downloaded tarballs survive between runs.
The `bldroot` — a chroot with every makedepend installed through `apk` — is
deliberately **not** cached: it is ~820 MB, and tar aborts on `/etc/shadow`
(0000 permissions), so it is rebuilt on every run.


## 13. Verification status

Tested in QEMU/KVM (6 GiB RAM, 12 vCPU, virtio disk, OVMF):

| Path | Status |
| --- | --- |
| Live ISO boot, network, `apk update` from live | verified |
| LUKS2 + ext4 + `chimera-bootstrap` (network install) | verified |
| Package installation from both repositories (`main` + `user`) | verified |
| Booster (from the published `.apk`; source build exercised as fallback) and image generated (12 MiB, `dm_crypt`) | verified |
| Separate `/boot` layout for GRUB + FDE | verified |
| GRUB UEFI/BIOS install | verified up to the `efivars` caveat (see Troubleshooting) |
| systemd-boot / UKI install | verified: firmware -> systemd-boot (removable path) -> UKI -> booster -> dinit -> login prompt on ttyS0 |
| LUKS unlock with the chosen keymap | verified (br-abnt2, passphrase accepted) |
| zram | verified: `zram-device@zram0` comes up on boot with the drop-in in `/etc/dinit-zram.d/` |
| root login over the serial console | verified: the installer writes `agetty-serial` when the cmdline has `ttyS0` |
| two-phase install (`TWO_PHASE=yes`) | verified end to end: phase 1, reboot, `~/finish-chimera-setup.sh` (2m09s), reboot into the booster UKI |
| Secure Boot, end to end | verified on the installed machine: `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`, both UKIs in the `sbctl` database, `sbctl verify` clean (no ✗), and `BdsDxe: starting Boot0005 "Chimera Linux" … \EFI\Linux\chimera.efi` → `Enter passphrase` → `Unlocking...` |
| charawc stack | verified on an installed system (968 packages, `virtual-1` 1280x800 on virgl): `charawc 0.1_git20261014`, `neuswc` and `neuwld` from `/apk/extra`, the bar showing workspaces/`foot`/clock/network, `foot` tiled in master with 10 px gaps and clear of the bar, and the PNG wallpaper drawn by the compositor |
| `charawc -C` on the generated config | verified: accepts the file; and the installer now reports what it prints, because the exit status is 0 even when the compositor falls back to its defaults |
| `charawc` on a machine with no DRM device | refuses to start; the installer warns when there is no `/dev/dri/card*` before the session is offered |
| `LOCKER=swaylock` | verified as a package (`swaylock 1.8.6`, bound to `super+l`); wallust regenerated its config; it needs `ext-session-lock-v1`, which neuswc (`libswc`) implements, and has not been locked through end to end |
| `SCREENSHOT=grim` | verified as packages (`grim`, `slurp`); the two scripts under `~/.local/bin` are written and bound to `super+p` and `Print` |
| the package repository | verified end to end: CI builds every template in `cports/extra` (`booster`, `neuwld`, `neuswc`, `charawc`, `wallust`, `luciole`) and publishes a signed index at `/apk/extra/x86_64`; an install pulls `neuwld neuswc charawc` from it (plus `luciole` and `wallust` when selected) and records them in the apk database. `mako`, `rofi`, `grim`, `slurp` and `swaylock` come from Chimera's own repositories |
| `SYSLOG=yes` | verified: `dinitctl status syslog-ng` = STARTED, messages land in `/var/log/messages` |
| kernel pruning | verified with a real kernel: `apk add linux-lts` builds the booster image and rebuilds both UKIs, `apk del linux-lts` logs `Pruning obsolete kernel`, deletes that kernel's booster image, config and initrd, and rebuilds the UKIs back to the running kernel |
| no raw kernel on the ESP | verified: `/boot/vmlinuz-<kver>` is removed after signing (the UKI embeds it), so `sbctl verify` is clean and the ESP holds no duplicated kernel bytes |
| tty1 autologin | verified: `boot.d/agetty` is enabled, so `autologin` actually starts a session (before, the unit was written but never linked in and the machine had no getty at all) |
| `FILEMANAGER=luciole` | verified on an installed system, under the previous compositor: luciole 0.1.0 (the stack now ships 1.3.0) runs on musl (`[wayland] connected compositor=yes`, EGL 1.5, 185 MiB RSS), registers `org.freedesktop.FileManager1`, and `org.freedesktop.portal.FileChooser` answers `version 4` with `portals.conf` preferring luciole. The stack now ships 1.3.0, whose runtime check is pending |
| `PREBUILT_REPO` custom overlay | verified with a local repository served over HTTP: `apk` appends `/<arch>` to the URL and the installer strips a trailing `/x86_64` (or `/aarch64`) itself, so both forms work; both a v2 (gzip) and a v3 (ADB) index are accepted |
| full two-phase + Secure Boot cycle, unattended | verified end to end with `tools/qemu-test.py --sb --phase2`: phase 1 (11 min) enrols the keys and signs the temporary UKI, phase 2 builds booster (12.2 MB image), regenerates the UKI (25 MB, previous kept as `.prev`) and signs it, and the next boot goes `Boot0004 -> \EFI\Linux\chimera.efi` with booster unlocking LUKS — no initramfs-tools lines at all |
| notifications | mako (Wayland-native, layer-shell) |
| palette | wallust reads the wallpaper and writes foot's colours, luciole's `colors.toml`, rofi's `colors.rasi` (palette + the wallpaper photo behind the search box) and mako's colours; all follow a new wallpaper |

Known blockers and their workarounds are exactly the ones listed in
[Troubleshooting](#14-troubleshooting).

---


### The render node requirement

`neuswc` **requires a render node** (`/dev/dri/renderD128`) before it creates a
context — there is no fallback at that layer:

```
[swc:../libswc/drm.c:299] ERROR: Could not determine render node path
[swc:../libswc/swc.c:192] ERROR: Could not initialize video backend
```

The package also carries a 2D `amdgpu` backend (SDMA 4.x, linear dma-buf,
shadow scanout, async sync_file fences) in the driver order **`gbm`, `amdgpu`,
`intel`, `nouveau`, `dumb`**: `gbm` is tried first, `amdgpu` is the second
fallback and can be forced with `WLD_DRM_DRIVER=amdgpu` or
`CHARAWC_DRIVER=amdgpu ~/start-charawc.sh`; the installer asks which of
`gbm`, `amdgpu` or `dumb` to use when the charaWC stack is selected (answer
key `CHARAWC_DRIVER=`) and writes that default into `~/start-charawc.sh`, which
still accepts a per-session `CHARAWC_DRIVER=` override. On Renoir/gfx90c the backend runs
`blend_region` and `blend_scaled` as GFX9 compute shaders by default for areas
of at least 128x128 pixels; `WLD_AMDGPU_COMPUTE=0` disables the compute path
and other GPUs never use it. Partial-width fills copy blocks from a 256x256
solid tile kept in a 16-entry LRU cache (4 MiB; `WLD_AMDGPU_SOLID_TILE=128|256|512`
selects the tile edge for measurement); with that the overview runs at ~52 fps
with 6 cards and 60 fps with 1 or 2, with pixel-identical screenshots. `neuswc`
implements `wp_viewporter`/`wp_viewport`, so mpv's `--vo=gpu` and `--vo=wlshm`
work without a preload, and `--vo=gpu --hwdec=vaapi` keeps hardware decoding
active for H.264 1080p (0 dropped frames; ~8.5% mpv CPU vs ~43% with
`--hwdec=no`). `--vo=dmabuf-wayland` still needs tiled dma-buf modifiers while
the backend advertises only `DRM_FORMAT_MOD_LINEAR`. The other limitations
(SDMA 4.x only, linear only, CPU blend elsewhere/text, ~16 MB RSS at 1080p) are
listed in `site/packages.md`.

`charawc` itself now goes through `neuwld`'s gbm backend, which asks Mesa for
the renderer instead of a fixed driver name — on a VM with virtio-gpu that is
`virgl`, and it selects it by itself (`wld: EGL 1.5, GL renderer: virgl`,
`selected DRM backend gbm`). The dumb fallback still exists inside
`neuwld`/`wld` (`wld_drm_create_context: Falling back to dumb DRM driver`) for
hardware with no working EGL. In QEMU, a render node comes from:

```xml
<video>
  <model type='virtio' heads='1' primary='yes'>
    <acceleration accel3d='yes'/>
  </model>
</video>
```

with `virglrenderer` on the host (the device cannot be hotplugged: `Device
'virtio-gpu-pci' does not support hotplugging`), or GPU passthrough.

## 14. Troubleshooting

**`grub-install: error: attempt to install to encrypted disk without cryptodisk enabled`**
Your `/boot` is inside the LUKS container. The installer avoids that by
creating a separate `/boot` when GRUB + FDE; if you are reproducing it by hand,
either do the same or set `GRUB_ENABLE_CRYPTODISK=y` (two prompts per boot).

**`EFI variables are not supported on this system`**
The live environment was booted in BIOS mode but you asked for a UEFI
bootloader. There is no NVRAM to write to, so the installer passes
`--no-nvram --removable` (GRUB) or `--no-variables` (bootctl) and installs to
the removable fallback path. Boot the installed system in UEFI mode and
`efibootmgr` will show the entry after the first boot.

**`modules.dep: unable to resolve module name for …`**
Booster tripped over `<modules>/apk-dist`. Move it outside the modules tree
while building, as the installer does.

**`sfdisk: This disk is currently in use`**
Something still holds the disk: unmount the target, `swapoff` its partitions
and `cryptsetup close` any mapping on it. The installer does all of that
automatically, and retries with `--force`.

**`apk add` cannot find iwd**
It lives in the `user` repository. Make sure
`/etc/apk/repositories.d/02-repo-user.list` exists with
`v3 ${CHIMERA_REPO_URL}/${CHIMERA_REPO_RELEASE}/user`.

**The disk is too small for the layout**
systemd-boot/UKI reserve a 1 GiB ESP by default; override with
`ESP_SIZE=512M` at your own risk (a kernel + initramfs + a UKI copy needs a few
hundred MiB).

**BIOS installs use GPT here, the handbook prefers MBR**
The installer always writes GPT (one code path for both firmwares) and, for
BIOS, adds the 1 MiB `BIOS boot` partition GRUB needs (`21686148-6449-6E6F-
744E-656564454649`). Chimera's partitioning page documents that combination as
"may or may not work" and recommends MBR (`dos`) for BIOS-only machines —
UEFI is the better answer in any case, and NVMe disks cannot boot legacy BIOS
at all.

**I don't want the 64 MiB initrd fallback**
Answer `BOOT_FALLBACK=no` and the installer does not keep `initrd.img-<kver>`
(the rescue UKI is what needs it); removing it afterwards means deleting the
rescue entry too if you used systemd-boot.

**I don't want the raw kernel on the ESP**
Nothing to do: with EFISTUB/UKI the installer deletes `/boot/vmlinuz-<kver>`
after signing and the refresh hook deletes it again on every kernel update. It
is a duplicate of the kernel inside the UKI, and on an unencrypted partition it
is kernel bytes in the clear — besides making `sbctl verify` report
`✗ /boot/vmlinuz-<kver> is not signed` forever.

---

## 15. Repository layout

> Pendências, backlog e decisões abertas: **[docs/TODO.md](docs/TODO.md)**

```
chimera-install.sh          the installer (one file, POSIX sh)
cports/extra/               cports templates for the packages Chimera lacks
cports/main/                the category template that publishes them
site/                       the VitePress documentation (published by CI)
tools/                      qemu-test.py, gen-packages.py, apk-index.py, check.sh
examples/                   answer files
extras/scripts/             shell helpers installed into ~/.local/bin (powermenu, rofi-emoji)
docs/                       design notes and the verification log
.github/workflows/pages.yml builds the site and the .apk repository
```

---

## 16. Finding a package

The index at <https://pkgs.chimera-linux.org/packages> matches names **exactly**
unless you use a wildcard, and it can search by what a package *provides*:

| Query | Finds |
| --- | --- |
| `name=*base*` | any package with "base" in the name |
| `name=cmd:chpasswd` | the package that installs that executable (`shadow`) |
| `name=so:libupower-glib.so.3` | whoever provides the library |
| `name=pc:libudev` | whoever provides the pkg-config file (`udev-devel`) |

That is how to answer "does this tool exist in Chimera?" without guessing a
package name:

```
cmd:chpasswd  -> shadow              cmd:mkfs.vfat -> dosfstools
cmd:sfdisk    -> util-linux-fdisk    cmd:bootctl   -> systemd-boot
cmd:mkswap    -> util-linux-mkfs     cmd:ukify     -> systemd-boot-ukify
cmd:openssl   -> openssl3            cmd:fetch     -> chimerautils-extra
pc:libudev    -> udev-devel  (udev-libs has the .so, not the .pc)
pc:freetype2  -> freetype-devel
```

Lessons that cost a rebuild each time they are forgotten:

* `udev-libs` is not enough to build against — `libudev.pc` ships in
  `udev-devel`.
* the package is `opendoas`, not `doas`.
* `main` is the base system and `user` is everything else (`iwd`, `rofi`,
  `thunar`, `librewolf`; `sway`, `foot` and `mako`, confusingly, are in `main`).
  The installer enables both, and it has to: half the desktop comes from `user`.
* on a live system, `apk search -x <name>` is exact and `apk search <term>` is
  not.

## 17. The site and the package repository

`site/` is a [VitePress](https://vitepress.dev) site: `site/*.md` are the pages,
`site/.vitepress/config.mts` the navigation and `site/.vitepress/theme/gruvbox.css`
the theme. Both colour schemes are **gruvbox-material** (medium), with the
palette taken from sainnhe/gruvbox-material — dark `bg #282828` / `fg #d4be98`,
light `bg #fbf1c7` / `fg #654735`, accents red `#ea6962`, green `#a9b665`, yellow
`#d8a657`, blue `#7daea3`, magenta `#d3869b`, cyan `#89b482` (and their light
counterparts).

```sh
npm install        # once
make site          # tools/gen-packages.py + npm run build -> build/site
npm run dev        # local preview with hot reload
```

The package table on the Packages page is generated by `tools/gen-packages.py`
from `cports/*/*/template.py` (in practice `cports/extra/*/template.py`), so
the published versions cannot drift from what CI builds.

`.github/workflows/pages.yml` builds two things on every push to `main` that
touches its paths (`site/`, `cports/`, `tools/`, `docs/`, `vendor/`,
`package.json`, `package-lock.json`, `Makefile`, the workflow itself) and
deploys both to Pages:

| Path | What |
| --- | --- |
| `/` | the VitePress site (base path `/<repository>/`, taken from the event) |
| `/apk/extra/x86_64/` | the `.apk` packages plus a real `APKINDEX.tar.gz`; the directory has a generated `index.html`, so it opens in a browser and each package can be downloaded by clicking it |

Enable it once in the repository settings: **Settings → Pages → Source: GitHub
Actions**. Then point the installer at your own repository:

```sh
PREBUILT_REPO=https://USER.github.io/REPO/apk/extra/x86_64
```

With a valid index the installer adds the packages by name (`apk add neuwld
neuswc charawc`), so `apk` records them and can upgrade them. The previous
overlay published an `APKINDEX.tar.gz` that was not even a gzip stream, which is
why the old path had to list files through the GitHub API and install them by
URL; that fallback is still there for repositories without a usable index.

The repository index is signed in CI (`APK_SIGN_KEY` → `ci.rsa`, published at
`/apk/keys/`). The installer pins the sha256 of that public key in
`PREBUILT_KEY_SHA256`: it fetches the key and checks the hash **before wiping
the disk**, aborts on a mismatch, and installs the verified key into the target
before the first `apk add`, so packages verify as `signed repository`. There is
no `--allow-untrusted` fallback: a key that cannot be fetched or does not match
stops the install while the disk is still intact. Pointing at another repository
means setting `PREBUILT_REPO`, `PREBUILT_KEY` and `PREBUILT_KEY_SHA256` together.

## 18. Credits

* [Chimera Linux](https://chimera-linux.org) — distribution, `chimera-bootstrap`,
  `dinit-chimera`, `console-setup`, docs.
* [booster](https://github.com/anatol/booster) — initramfs generator.
* paddle1407's charawc — the compositor, its bar (`charabar`) and control client
  (`charactl`), plus the neuswc / neuwld it is built on (a `swc`/`wld` fork, with
  the wayland protocols this desktop needs). The original repositories were
  deleted in December 2026; this project keeps restored mirrors at
  [JosiasPires/charawc](https://github.com/JosiasPires/charawc) (and `neuswc`,
  `neuwld`), built from a fork that preserved the history, and vendors the
  pinned source tarballs under `vendor/`.
* binkd's [bswc](https://codeberg.org/binkd/bswc) and
  [neuipc](https://codeberg.org/binkd/neuipc) — the stack this one replaced;
  the reasoning is in `docs/REVIEW.md`.
* shrub900's neuwld / neuswc — the forks `bswc` was built on, which
  paddle1407's tree descends from.
* The old [wayland.fyi guide](https://thadathino.nekoweb.org/guides/waylandfyi_guide)
  for the build ordering and the musl quirks (`-Wno-implicit-function-declaration`,
  the gl function renames) — treated as hints, not as gospel.

License: BSD-2-Clause (see `LICENSE`).
