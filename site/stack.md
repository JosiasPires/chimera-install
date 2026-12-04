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

## How the packages get there

There is one path: `DESKTOP=yes` installs the `.apk` packages this project's CI
builds from `cports/` and publishes next to this site. Nothing is compiled on
the target machine, and nothing is cloned from a forge during the install —
which also means the install works while sr.ht or Codeberg are down.

If you want to change a package (a patch to the compositor, a different bar
build), build it yourself on a Chimera system with `cbuild`; `cports/README.md`
has the commands. That is a developer errand, not an installer option.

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
free VT, switches to it and takes the DRM by itself, so `charawc` starts and draws
while kmscon keeps tty1. `~/start-gui.sh` runs `kmscon-launch-gui`, which sends
kmscon an escape asking it to release the GPU first — that matters for
compositors that grab the *current* VT (sway through libseat), less so here.

Two details worth knowing: `--seats` does not exist in kmscon v10 (the flag is
`--libseat`, and passing it explicitly fails with *not connected to seat
manager*, so no flags are used), and `tty0` is an alias for the current VT, not
a VT of its own.

## Screen lock

`LOCKER=swaylock` installs [swaylock](https://github.com/swaywm/swaylock) and
binds `super+Escape`. It locks through `ext-session-lock`, which `charawc`
implements: the compositor itself puts the lock surface on top and stops
forwarding input, so a client cannot paint over it.

`hyprlock` is the lock screen people usually pair with these, and Chimera does
not package it — it belongs to Hyprland and drags hyprlang/hyprutils with it.
The protocol is the same one, so swaylock is the one that fits without a second
toolchain.
