# The Wayland stack

The desktop is optional and deliberately small. `DESKTOP=yes` installs:

| Piece | What it does | Where it comes from |
| --- | --- | --- |
| `charawc` | tiling compositor, one Lua config file | GitHub, built in CI and published as `.apk` |
| `charabar` | the bar; the compositor starts, restarts and stops it | inside the `charawc` package |
| `charactl` | drives the running session from a shell | inside the `charawc` package |
| `neuswc` | compositor toolkit; `libswc` implements the protocols the desktop needs: output management (wlr-output-management), layer shell with exclusive zones, session lock (ext-session-lock-v1), idle notify and idle inhibit, ext-workspace, foreign-toplevel, screencopy (wlr-screencopy), pointer constraints, input methods, xdg-decoration, cursor-shape, xdg-activation, `wp_viewporter`/`wp_viewport` | GitHub, published as `.apk` |
| `neuwld` | DRM/EGL layer; `gbm` (Mesa) first, then the 2D `amdgpu` SDMA 4.x backend, then `intel`, `nouveau` and software `dumb`; partial-width fills copy blocks from a 256x256 solid tile in a 16-entry LRU cache (4 MiB); one package for AMD, Intel and NVIDIA | GitHub, published as `.apk` |
| `foot` | terminal | Chimera `main` |
| `rofi` | launcher | Chimera `user` |
| `mako` | notifications | Chimera `main` |
| `thunar` (or `luciole`) | file manager | Chimera `user` / this overlay |
| `wallust` | palette from the wallpaper, into foot, luciole, rofi, mako, charabar (`charawc/wallust.env`) and swaylock | this overlay |
| `cliphist` + `wl-clipboard` | clipboard history, `super+v` rofi picker with image previews (`CLIPHIST=yes`, needs `ROFI=yes`) | Chimera `main` |
| `grim` + `slurp` | screenshots, area and full | Chimera `main` |
| `swaylock` | session lock | Chimera `main` |

The bar, the wallpaper and the layout are not separate programs any more: the
compositor draws the wallpaper itself and starts `charabar` with the values it
validated from `~/.config/charawc/config.lua`. The overview with 6 windows runs
at ~52 fps (60 fps with 1 or 2), and `mpv --vo=gpu --hwdec=vaapi` decodes H.264
1080p with VA-API active and no preload.

The generated config follows the river setup: gaps `inner = 6, outer = 6`,
`master.ratio = 50`, focused/unfocused rings `#D4BE98`/`#7F725B` from wallust,
and nine workspaces. Key bindings: `super+t` terminal, `super+e` file manager,
`super+a` launcher, `super+f` browser (or maximize when `BROWSER=none`),
`super+l` lock, `super+v` clipboard history (when `CLIPHIST=yes`),
`super+BackSpace` power menu, `super+q` close, `super+shift+q` quit,
`super+Return` promote/zoom, `super+w` toggle tiling, `alt+Return` fullscreen,
`super+shift+f` maximize, `super+Tab` overview (card footer labels, not
titlebars), `super+ctrl+Left/Right/Up/Down` focus previous/next/up/down,
`super+shift+h/l` master count +-1, `super+shift+Left/Right` master ratio
+-5, `super+alt+arrows` move a tiled window, `super+alt+shift+arrows` resize,
`super+shift+j/k` swap down/up, `super+shift+1..9` move the window to a
workspace, `super+ctrl+h/j/k/l` resize, `super+p` area screenshot, `Print` full
screenshot, `super+shift+r` reload. Media/brightness keys use `pamixer`,
`brightnessctl` and `playerctl`. The generated config sets
`appearance.titlebar.enabled = false`: no window, focused or not, gets a
compositor titlebar. The wallpaper palette is generated before charaWC starts
and exported to `config.lua` through `WALLUST_BAR_*`/`WALLUST_RING_*`.

Keyboard layout: `neuswc` creates the libxkbcommon keymap from the environment
(`XKB_DEFAULT_LAYOUT`/`XKB_DEFAULT_VARIANT`). The installer asks for an XKB
layout/variant (answer keys `XKBLAYOUT`/`XKBVARIANT`), writes them to
`/etc/default/keyboard` and exports them in `~/start-charawc.sh`; when left
empty they are derived from the console `KEYMAP` (`br-abnt2` -> `br abnt2`,
`us-intl` -> `us intl`, `uk` -> `gb`). Console and XKB namespaces can differ.

## How the packages get there

There is one path: `DESKTOP=yes` installs the `.apk` packages this project's CI
builds from `cports/` and publishes next to this site. The desktop stack is not
compiled on the target machine, and nothing of it is cloned from a forge during
the install — which also means the install works while sr.ht or Codeberg are
down. (Two things outside the stack are built during an install: the optional
`ble.sh` for bash is cloned and installed with `gmake`, and `TWO_PHASE=yes`
compiles booster on the target after the first boot.)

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

## Console on tty1

There is no userspace console replacement: Chimera does not package `kmscon`,
so the console on the other VTs is the kernel's own and `charawc` owns tty1
through `swc-launch`. Nothing to configure and no `KMSCON` key — an answers file
that still carries one gets a warning that the key is ignored.

## Screen lock

`LOCKER=swaylock` installs [swaylock](https://github.com/swaywm/swaylock) and
binds `super+l`. It locks through `ext-session-lock-v1`, which neuswc
(`libswc`) implements: the library puts the lock surface on top and stops
forwarding input, so a client cannot paint over it. The generated
`~/.config/swaylock/config` uses the wallpaper as `image` (`scaling=fill`), the
wallust palette, SpaceMono Nerd Font 24 and a centred thin indicator; upstream
swaylock has no clock/date or blur, so those hyprlock features cannot be
reproduced. Locking end to end was not tested on real hardware.

`hyprlock` is the lock screen people usually pair with these, and Chimera does
not package it — it belongs to Hyprland and drags hyprlang/hyprutils with it.
The protocol is the same one, so swaylock is the one that fits without a second
toolchain.
