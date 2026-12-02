# The Wayland stack

The desktop is optional and deliberately small. `DESKTOP=yes` installs:

| Piece | What it does | Where it comes from |
| --- | --- | --- |
| `bswc` | dynamic tiling compositor (swc fork) | codeberg, prebuilt apk or git |
| `neuswc` / `neuwld` / `neuipc` | the compositor toolkit and its DRM/EGL layer | git.sr.ht, same sources |
| `foot` | terminal, with `footclient` for `super+t` | Chimera `main` |
| `mojito` | bar; reads its content on stdin from `bar.sh` | built from source |
| `wawa` | wallpaper | codeberg |
| `rofi` | launcher (`super+a`), `super+v` for `:run` | Chimera `main` |
| `mako` | notifications (dunst is X11-only here and does not start) | Chimera `main` |
| `thunar` | file manager, mounts removable media through gvfs | Chimera `main` |

Key bindings: `super+t` terminal, `super+e` file manager, `super+a` launcher,
`super+f` browser, `super+p` area screenshot, `super+Print` full screenshot,
`super+l` lock.

## Three ways to get the packages

- **`DESKTOP_SOURCE=prebuilt`** — installs `.apk` packages built in CI. Nothing
  is compiled, so it works when sr.ht is unreachable and takes seconds. This is
  what a normal install should use; see [Packages](packages.html).
- **`DESKTOP_SOURCE=git`** — clones and builds during the install. The binaries
  land in `/usr/bin` as plain files, so `apk` does not know about them: no
  version tracking, no upgrades, no removal.
- **cports templates** — the installer can leave `/usr/local/src/chimera-cports`
  and a `cports-build` wrapper so you can build and patch individual packages
  yourself after the first boot. Nothing is compiled at install time. See
  [Packages](packages.html#building-from-the-templates).

`DESKTOP_SOURCE=cports` as an install-time option does not exist: `cbuild`
refuses to run as root, so it could never work from inside the installer.

## Display and the render node

`swc` requires a DRM **render node** (`/dev/dri/renderD128`); there is no
fallback at that layer. Without one the compositor exits with

```
ERROR: Could not determine render node path
ERROR: Could not initialize video backend
```

On real hardware that means a GPU with a DRM driver that exposes a render node.
In QEMU use `<model type='virtio'/>` with virglrenderer on the host, or GPU
passthrough — a plain `vga`/bochs device only provides `card0`.

## Console: kmscon

`KMSCON=yes` puts [kmscon](https://github.com/kmscon/kmscon) on tty1 as the
console (real fonts, scrollback) and disables the tty1 autologin.

It coexists with the compositor rather than fighting it: `swc-launch` picks a
free VT, switches to it and takes the DRM by itself, so `bswc` starts and draws
while kmscon keeps tty1. `~/start-gui.sh` runs `kmscon-launch-gui`, which sends
kmscon an escape asking it to release the GPU first — that matters for
compositors that grab the *current* VT (sway through libseat), less so here.

Two details that cost time: `--seats` does not exist in kmscon v10 (the flag is
`--libseat`, and passing it explicitly fails with *not connected to seat
manager*, so no flags are used), and `tty0` is an alias for the current VT, not
a VT of its own.

## Screen lock

`SCREENLOCK=yes` builds [physlock](https://github.com/muennich/physlock) and
binds `super+l`. physlock does not draw on Wayland at all: it switches to a VT
and asks for the password through PAM, which is exactly the property you want
from a lock screen — a client cannot paint over it.

The build needs three things that are easy to get wrong on Chimera: `pam-devel`
does not exist (it is `linux-pam-devel`), the Makefile links `-lsystemd` by
default (use `HAVE_SYSTEMD=0 HAVE_ELOGIND=1`, since elogind provides the same
sd-login API), and PAM service files live in `/usr/lib/pam.d`, not `/etc/pam.d`.
