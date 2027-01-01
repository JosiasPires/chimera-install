# Troubleshooting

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

## Notes and FAQ

### Why no bootloader?

With EFISTUB the firmware loads one file from the ESP and the kernel unlocks the
root itself, so **nothing that decides what boots sits outside the encrypted
container**. A GRUB or systemd-boot setup needs an unencrypted `/boot` with
kernel and initramfs in the clear, and a bootloader that pins a config file.
Direct UKI boot also skips a whole program in the boot path — 8.5 s to a login
prompt, passphrase included.

The trade-off is real: no menu, no falling back to an older kernel at boot time,
and the firmware entry has to be correct. `BOOT_FALLBACK=yes` keeps a second
initramfs-tools based image and a rescue UKI for that reason, and `uki` /
`systemd-boot` / `grub` remain available if you want the menu.

### Why is the UKI signed with sbctl instead of ukify?

`ukify` signs by calling `sbsign`, and Chimera packages neither `sbsigntools`
nor `sbsign`. Any `--secureboot-*` argument makes it fail with

```
ValueError: sbsign, required for signing, is not installed
```

So the image is built unsigned and signed afterwards with `sbctl`, which does its
own PE signing. The same happens in the kernel hook: a kernel update that
produced an unsigned UKI would brick the boot on a Secure Boot machine.

### Why booster and not initramfs-tools?

booster is a single Go binary that builds a 12 MB image with only the modules the
machine needs (it reads `/etc/booster.yaml`), against 65 MB for initramfs-tools.
It also handles LUKS2 with argon2id natively. The cost is one more package to
install — it comes from this project's `.apk`, and is compiled from source only
when the overlay does not carry it, or in the second stage of `TWO_PHASE=yes` —
and the fact that it is newer than the Debian tooling everyone knows.

### Why elogind if the compositor does not need it?

`swc-launch` is setuid and opens the DRM and input devices itself, so a session
manager is not needed to draw pixels. It is needed for everything around them:
`/run/user/<uid>`, the session bus, polkit, pipewire audio, notifications and
gvfs mounting. Without elogind those exist only while the compositor happens to
create them, and an application that asks for them gets nothing.

### Can I use it on a machine that already boots another distro?

Not with this installer: it erases the target disk. For a dual-boot setup you
would install the UKI into an existing ESP and add the firmware entry yourself
(`efibootmgr`), which is out of scope here.

### Do I need xdg-desktop-portal? Which backends?

Only if something asks for it. On this stack the reason is the **file dialog**:
applications that use the `org.freedesktop.portal.FileChooser` interface get a
dialog from whichever backend the portal picks, and Luciole ships one
(`/usr/share/xdg-desktop-portal/portals/luciole.portal`, D-Bus name
`org.freedesktop.impl.portal.desktop.luciole`).

The pieces are independent:

- **`xdg-desktop-portal`** — the daemon. D-Bus activated, no service to enable.
  Without it, nothing routes the request.
- **a backend with `FileChooser`** — `luciole` (this project) or
  `xdg-desktop-portal-gtk`.
- **`~/.config/xdg-desktop-portal/portals.conf`** — the choice. Both backends
  claim `FileChooser`, and with no configuration file the portal has no
  preference at all.

```ini
[preferred]
default=gtk
org.freedesktop.impl.portal.FileChooser=luciole;gtk
```

`xdg-desktop-portal-gtk` is worth installing even when Luciole is the picker: it
is the catch-all for everything else, and its `.portal` file declares
`AppChooser`, `Print`, `Notification`, `Inhibit`, `Access`, `Account`, `Email`,
`DynamicLauncher`, `Lockdown` and `Settings`. `Settings` is what lets a browser
follow the colour scheme; without a backend, an app that asks for it silently
falls back to its own defaults.

`wlr-screencopy` **is** implemented by neuswc (`zwlr_screencopy_manager_v1` is
exported by `libswc.so`), which is what makes `grim` work: `super+p` selects an
area with `slurp` and `Print` grabs the whole output. Screen *sharing* through
the portal is a separate question — it needs `xdg-desktop-portal-wlr` as the
`ScreenCast` backend, which this project does not install.

The installer writes the two scripts under `~/.local/bin` and binds them; the
compositor side is what was checked, not a screenshot taken on a live session.

To see what an installation actually has:

```sh
grep -h '^Interfaces=' /usr/share/xdg-desktop-portal/portals/*.portal
```

and to see whether the running portal answers for an interface, ask it through
D-Bus (`busctl --user introspect org.freedesktop.portal.Desktop
/org/freedesktop/portal/desktop`). The practical symptom of a missing backend is
an application whose picker, print dialog or screen-share button does nothing at
all — no error, no window.
