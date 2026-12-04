# The Wayland stack

The desktop is optional and deliberately small. `DESKTOP=yes` installs:

| Piece | What it does | Where it comes from |
| --- | --- | --- |
| `charawc` | tiling compositor, one Lua config file | GitHub, built in CI and published as `.apk` |
| `charabar` | the bar; the compositor starts, restarts and stops it | inside the `charawc` package |
| `charactl` | drives the running session from a shell | inside the `charawc` package |
| `neuswc` | compositor toolkit, with the protocols the desktop needs (output management, layer shell with exclusive zones, session lock, idle, pointer constraints, input methods) | GitHub, published as `.apk` |
| `neuwld` | DRM/EGL layer; gbm through Mesa, so AMD, Intel and NVIDIA all accelerate with the same package | GitHub, published as `.apk` |
| `foot` | terminal | Chimera `main` |
| `rofi` | launcher | Chimera `main` |
| `mako` | notifications | Chimera `main` |
| `thunar` (or `luciole`) | file manager | Chimera `main` / this overlay |
| `grim` + `slurp` | screenshots, area and full | Chimera `main` |
| `swaylock` | session lock | Chimera `main` |

The bar, the wallpaper and the layout are not separate programs any more: the
compositor draws the wallpaper itself and starts `charabar` with the values it
validated from `~/.config/charawc/config.lua`.

Key bindings: `super+Return` terminal, `super+e` file manager, `super+d` or
`super+a` launcher, `super+q` close, `super+f` maximize, `super+shift+f`
fullscreen, `super+h/j/k/l` focus, `super+shift+h/j/k/l` move a tiled window,
`super+ctrl+h/j/k/l` resize, `super+p` area screenshot, `Print` full screenshot,
`super+Escape` lock, `super+shift+r` reload the config without ending the
session.

## Three ways to get the packages

- **`DESKTOP_SOURCE=prebuilt`** — installs `.apk` packages built in CI. Nothing
  is compiled, so it works when sr.ht is unreachable and takes seconds. This is
  what a normal install should use; see [Packages](/packages).
- **cports templates** — build the packages yourself, either on Chimera with
  `cbuild` or with the `cports-build` helper the installer can leave behind.
  This is what the CI does, from the same templates.
- **cports templates** — the installer can leave `/usr/local/src/chimera-cports`
  and a `cports-build` wrapper so you can build and patch individual packages
  yourself after the first boot. Nothing is compiled at install time. See
  [Packages](/packages#building-from-the-templates).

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

Two details worth knowing: `--seats` does not exist in kmscon v10 (the flag is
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
