# Desktop (charawc stack)

## Wayland stack (charawc)

`charawc` is a tiling compositor built on `neuswc`/`neuwld`, with its IPC built
in. Every piece is published as an `.apk` in this repository's `extra`
category, so a normal install compiles nothing:

| package | |
| --- | --- |
| `neuwld` | DRM/EGL layer. One build for every GPU: `gbm` (Mesa) is tried first, then the 2D `amdgpu` SDMA 4.x backend, then `intel`, `nouveau` and the software `dumb` backend |
| `neuswc` | compositor toolkit, with the protocols this desktop needs: output management, layer shell with exclusive zones, session lock, idle notification, pointer constraints, input methods, `wp_viewporter`/`wp_viewport`, and `ext_data_control_v1` (clipboard history) |
| `charawc` | the compositor, plus `charabar` (the bar) and `charactl` (control client) |

Nothing else has to be built: no `neuipc`, no separate bar, no wallpaper
program, no screenshot helper with its own dependencies.

### One Lua file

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
        modules = { left = { "clock" }, center = { "workspaces" }, right = { "battery", "network", "volume", "brightness" } },
    },

    tiling = { enabled = true, layout = "master", gaps = { inner = 6, outer = 6 } },

    overview = { scope = "monitor", include_minimized = true, labels = true },

    bindings = {
        { key = "mod+t", spawn = { "footclient" } },
        { key = "mod+a", spawn = { "sh", "-c", "~/.local/bin/rofi -show drun" } },
        { key = "mod+v", spawn = { "sh", "-c", "~/.local/bin/clipboard" } },
        { key = "mod+Tab", action = "overview" },
        { key = "mod+q", action = "close" },
    },

    -- started once by the compositor; stopped when the session ends
    exec_once = {
        { "foot", "--server" },                      -- terminal server
        { "mako" },                                  -- if NOTIFIER=mako
        { "wl-paste", "--type", "text", "--watch", "cliphist", "store" },  -- if CLIPHIST=yes
        { "wl-paste", "--type", "image", "--watch", "cliphist", "store" }, -- if CLIPHIST=yes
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

### Palette: wallust feeds foot, luciole, rofi, mako, charabar and swaylock

`wallust` (our `.apk`) reads an image and derives a 16-colour palette. The
installer runs it once against the default wallpaper and writes the targets
below, all in `~/.config/wallust/wallust.toml` (each one only when the reader
was installed); the session launcher does **not** run it again at login, so the
palette stays as generated until you run `wallust run <image>` yourself. The
launcher sources `~/.config/charawc/wallust.env`; the generated `config.lua`
reads the bar/ring colours from the environment (`WALLUST_BAR_*`,
`WALLUST_RING_*`) with gruvbox fallbacks, so charabar follows the palette too.

| target | why |
| --- | --- |
| `~/.config/foot/colors.ini` | `foot.ini` includes it, so only the colours change and the rest of the terminal config survives. foot 1.28 wants `[colors-dark]`/`[colors-light]` (it rejects the old `[colors]`) and `RRGGBB` without `#`, which is why the template uses the `strip` filter |
| `~/.config/luciole/colors.toml` | luciole's palette file: 28 Material roles in snake_case (`surface`, `on_surface`, `primary`, ...). luciole **watches** this file and swaps the palette live |
| `~/.config/rofi/colors.rasi` | the palettes (`theme.rasi` does `@import "colors"`). The rofi wrapper also writes `~/.config/rofi/wallpaper.rasi` (`@import "wallpaper"`): the current `appearance.wallpaper.path` from `config.lua` if the file exists, else the solid `appearance.wallpaper.background`, else an empty file so the input bar stays transparent over the normal wallust rofi background |
| `~/.config/mako/colors` | the notification colours; `mako/config` pulls it in with `include=` |
| `~/.config/charawc/wallust.env` | `WALLUST_BAR_BACKGROUND/FOREGROUND/ACCENT/MUTED` and `WALLUST_RING_FOCUSED/UNFOCUSED` for `config.lua`; sourced by `start-charawc.sh` before the compositor |
| `~/.config/swaylock/config` | palette colours, SpaceMono font and the centred indicator; the `~/.local/bin/swaylock` wrapper picks `appearance.wallpaper.path` (image) or `appearance.wallpaper.background` (solid) from `config.lua` at lock time |

`colors.toml` is not `settings.toml`: the latter holds the user's overrides, the
former is only the palette. The templates live in
`~/.config/wallust/templates/` (edit them). `wallust run <image>`/`wallust
theme` only regenerate the palettes; the rofi and swaylock backgrounds come
from `config.lua` through the `~/.local/bin/rofi` and `~/.local/bin/swaylock`
wrappers, so a theme or a missing wallpaper cannot blank them. Accents use
`color3` (warm gold) for luciole's primary, swaylock's ring and rofi's active
row, and `color1` (coral) for luciole's secondary (no teal `color4`).

### The wallpaper, the bar and the tiling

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
approximations. Workspaces shows only occupied workspaces plus the focused one
(with no open windows, only the focused workspace remains). `exclusive = true`
keeps windows out of the bar's strip. The
`super+v` clipboard history uses `cliphist` with a rofi custom mode
(`~/.local/bin/clipboard` + `~/.local/bin/cliphist-menu`) that decodes binary
images to previews, also shows local `file://…jpg` links copied by luciole as
thumbnails, and copies the original bytes/URI back.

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
`--hwdec=no`). The installer's `MPV=yes` option (default on desktop) installs
`mpv` and writes `~/.config/mpv/mpv.conf` with `vo=gpu` and `hwdec=vaapi`, so
bare `mpv file.mp4` already uses GPU output and VA-API. The remaining limits are in the [published package notes](https://josiaspires.github.io/chimera-install/packages.html).

### Session, lock and screenshots

`~/start-charawc.sh` runs `swc-launch charawc` on the tty, starts a session
D-Bus daemon (the notification daemon and the portals need one, and the
compositor's own session entry is not used here) and waits for the compositor.
Programs that should come up with the session go in `exec_once` inside
`~/.config/charawc/config.lua`: the compositor starts them itself, keeps them
across a reload and stops them when it exits — the launcher owns nothing but the
compositor, and there is no `autostart.sh`. The generated `exec_once` starts
`foot --server` (the terminal server), `mako` when notifications are enabled,
and the two `wl-paste --type text/image --watch cliphist store` watchers when
`CLIPHIST=yes`; `super+t` launches
`footclient`, which connects to that server instead of starting another foot
process. New terminals are therefore light clients, and closing the compositor
closes the server too.

`swc-launch` is setuid root, so the user needs no `video`/`render`/`input`
groups for this part. `super+l` locks with `swaylock` — Chimera does not package
`hyprlock`, and both speak `ext-session-lock-v1`, which neuswc (`libswc`)
implements. `~/.config/swaylock/config` carries `scaling=fill`, the wallust
palette, SpaceMono Nerd Font 24 and a centred thin indicator; the
`~/.local/bin/swaylock` wrapper passes the current `appearance.wallpaper.path`
or `appearance.wallpaper.background` from `config.lua` at lock time. Upstream
swaylock has no clock/date or background blur,
so those hyprlock features are not reproduced. `super+p` grabs an area with
`grim` + `slurp`, `Print` grabs the whole output (both also copy the PNG to the
clipboard); `super+BackSpace` opens the
rofi power menu (`~/.local/bin/powermenu`).

Audio, brightness and media keys (`XF86AudioRaiseVolume/LowerVolume/Mute`,
`XF86MonBrightnessUp/Down`, `XF86AudioPlay/Prev/Next/Media`) use `wpctl`
(from wireplumber; `pamixer` is not packaged in Chimera), `brightnessctl` and
`playerctl`; volume keys signal charabar with `SIGUSR1`. `pipemixer` (optional
TUI volume control, answer key `PIPEMIXER=yes`) is installed by default too.
**Bluetooth** is optional (`BLUETOOTH=yes`): the installer adds `bluez` +
`bluetui` (bluez pulls `bluez-dinit`, `bluez-libs` and `pipewire-bluetooth`),
enables `bluetoothd` and the system `dbus` service; run `bluetui` in `foot` to
scan, pair and connect devices.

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

### The packages

There is one path: the `.apk` packages this project's CI builds from the
templates in `cports/` and publishes next to this documentation. The installer
installs them by name, so `apk` owns them — they upgrade and uninstall like any
other package, and no compiler is involved on the target machine.

Building them yourself is a separate, developer errand: [`cports/README.md`](https://github.com/JosiasPires/chimera-install/blob/main/cports/README.md) has
the commands. For the desktop stack the installer clones and compiles nothing —
that path is all `.apk`. The exceptions are the optional `ble.sh` (cloned and
`gmake install`ed for the bash shell) and the booster fallback described in [Boot and initramfs](/boot-and-initramfs),
which only runs when the overlay has no booster package.


## File manager and file picker (`FILEMANAGER`)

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


### File manager memory: VM vs real hardware

The earlier table was measured in a **VM with headless sway/pixman and
llvmpipe** (software rasterizer), which inflated luciole's PSS: 222 / 226 MiB,
most of it inside `libLLVM.so` and `libgallium`. On real hardware the driver is
not loaded the same way.

On the host machine (Artix Linux, river, AMD Ryzen 7 5700U / AMD Radeon
(`radeonsi`), luciole **1.3.0** built from the upstream source tree), measured
with `/proc/<pid>/smaps_rollup` while idle with the Home folder open:

| | RSS | PSS | Private dirty | Shared clean |
| --- | --- | --- | --- | --- |
| luciole 1.3.0 (host, AMD GPU) | ~166 MiB | **~69 MiB** | ~49 MiB | ~114 MiB |

So the >200 MiB figure was a VM/llvmpipe measurement, not what luciole costs on
real hardware. The 1.3.0 `.apk` from the overlay is built for musl; this host
measurement used a glibc build with the same upstream source.

## Generated key bindings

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
screenshot, `super+shift+r` reload. Media/brightness keys use `wpctl`
(wireplumber; `pamixer` is not packaged), `brightnessctl` and `playerctl`.
`pipemixer` is the optional TUI volume mixer (`PIPEMIXER=yes`). The generated config sets
`appearance.titlebar.enabled = false`: no window, focused or not, gets a
compositor titlebar. The wallpaper palette is generated before charaWC starts
and exported to `config.lua` through `WALLUST_BAR_*`/`WALLUST_RING_*`.
