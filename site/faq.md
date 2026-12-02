# Notes and FAQ

## Why no bootloader?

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

## Why is the UKI signed with sbctl instead of ukify?

`ukify` signs by calling `sbsign`, and Chimera packages neither `sbsigntools`
nor `sbsign`. Any `--secureboot-*` argument makes it fail with

```
ValueError: sbsign, required for signing, is not installed
```

So the image is built unsigned and signed afterwards with `sbctl`, which does its
own PE signing. The same happens in the kernel hook: a kernel update that
produced an unsigned UKI would brick the boot on a Secure Boot machine.

## Why booster and not initramfs-tools?

booster is a single Go binary that builds a 12 MB image with only the modules the
machine needs (it reads `/etc/booster.yaml`), against 65 MB for initramfs-tools.
It also handles LUKS2 with argon2id natively. The cost is a build during install
(and one more reboot if you use `TWO_PHASE=yes`), and the fact that it is newer
than the Debian tooling everyone knows.

## Why elogind if the compositor does not need it?

`swc-launch` is setuid and opens the DRM and input devices itself, so a session
manager is not required to draw pixels — a `SEAT=none` mode existed here and was
removed. What that mode silently broke: `/run/user/<uid>`, the session bus,
polkit, audio through pipewire, notifications, and gvfs mounting in thunar. The
16 MB it saved were not worth a desktop that half-works.

## Why 517 MB idle and not 100 MB?

Because the number usually quoted is measured **on the console with no
compositor**. Here, the userspace floor is around 30 MB and the rest is the
kernel: Slab 63 MB, VmallocUsed 32 MB, 16 MB of modules. Stopping audio, gvfs,
syslog-ng and chrony moves `MemAvailable` by 13 MB, not the ~70 MB their RSS
suggests — RSS counts shared pages once per process. A custom kernel is the lever
for memory, not a service diet.

## Disk size is not a goal

`LEAN`, `LIGHT` and a `minimal` profile existed and were removed: they trimmed
`/var/cache/apk`, locales, fonts and `apk-dist`, none of which changes what runs.
What is kept is the shape of the install — `base-full` plus a small package set.

## What actually cost time

- **`apk` refuses the entire transaction** if one package name does not exist
  (`pam-devel` does not; it is `linux-pam-devel`), and that happens minutes after
  the disk was wiped. The installer now checks every name against the index
  before touching the disk.
- **Chimera has no `/etc/pam.d`** — PAM services live in `/usr/lib/pam.d`.
  Writing to the FHS path fails silently, and the lock screen simply never
  authenticates.
- **`sbctl` only signs `*.efi`** — the temporary `.chimera.efi.new` was ignored,
  leaving the old image in place while the script reported success.
- **`apk-dist` duplicates modules** during `booster build`, which fails with
  `key snd_usb_audio maps to multiple values`. It has to be moved aside first.
- **`swc` needs a render node**, and a VM with a `vga`/bochs device only has
  `card0`. This was mistaken for a kmscon conflict for a while.
- **A truncated substitution** (`INITRAMFS_TYPE="booste"`) once made the kernel
  hook fall through to the wrong branch and report success while the UKI kept the
  old initrd. The installer now greps every substituted value and aborts if one
  does not match.

## Can I use it on a machine that already boots another distro?

Not with this installer: it erases the target disk. For a dual-boot setup you
would install the UKI into an existing ESP and add the firmware entry yourself
(`efibootmgr`), which is out of scope here.

## Do I need xdg-desktop-portal? Which backends?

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

What does **not** work here is screen sharing (`ScreenCast`) and `Screenshot`:
those need `xdg-desktop-portal-wlr`, which talks `wlr-screencopy`, and neuswc
does not implement it — that is also why `grim` fails and `swcsnap` is the
screenshot tool of this stack.

To see what an installation actually has:

```sh
grep -h '^Interfaces=' /usr/share/xdg-desktop-portal/portals/*.portal
```

and to see whether the running portal answers for an interface, ask it through
D-Bus (`busctl --user introspect org.freedesktop.portal.Desktop
/org/freedesktop/portal/desktop`). The practical symptom of a missing backend is
an application whose picker, print dialog or screen-share button does nothing at
all — no error, no window.

