# FAQ

## How do I change the wallpaper (or add one I skipped in the wizard)?

The compositor draws the wallpaper itself from `~/.config/charawc/config.lua`.
If you answered **no** to "Download a default wallpaper?", the generated
configuration has no `wallpaper` block and the desktop uses a solid background.
Add one inside `appearance`:

```lua
appearance = {
    -- ... the rest of your appearance settings ...

    wallpaper = {
        path = "~/Pictures/wallpaper.png",
        mode = "fill", -- fill | fit | center
        background = os.getenv("WALLUST_BAR_BACKGROUND") or "#282828",
    },
},
```

To change an existing wallpaper, edit `path`. To use a solid colour without an
image, keep `wallpaper = { background = "#282828" }` and remove `path`.

* The file must be a **PNG** (up to 64 MiB): charawc decodes it with `libspng`
  and ignores JPEG/WebP files without failing the whole config. Convert with
  `magick photo.jpg photo.png` or `ffmpeg -i photo.jpg photo.png` if needed.
* Validate and reload with:

  ```sh
  charawc -C -c ~/.config/charawc/config.lua
  ```

  then press `super+shift+r`. An invalid config is refused and the running
  config stays active; check `~/.config/charawc/log/charawc.log` for errors.
* Regenerate the palette from the new image:

  ```sh
  wallust run ~/Pictures/wallpaper.png
  ```

  This updates foot (`~/.config/foot/colors.ini`), rofi
  (`~/.config/rofi/colors.rasi`), mako (`~/.config/mako/colors`), luciole
  (`~/.config/luciole/colors.toml`, watched live) and swaylock
  (`~/.config/swaylock/config`), as well as
  `~/.config/charawc/wallust.env`.
* `~/start-charawc.sh` does **not** run `wallust` at login; the installer runs
  it once, and the palette stays fixed until you run `wallust run <image>`
  yourself. Built-in themes such as `Gruvbox-Material-Dark` work with
  `wallust theme Gruvbox-Material-Dark`. `wallust run <image>`/`wallust theme`
  only regenerate the palettes; the rofi input-bar background and the swaylock
  background are chosen at launch by `~/.local/bin/rofi` and
  `~/.local/bin/swaylock` from `~/.config/charawc/config.lua`:
  `appearance.wallpaper.path` if that file exists, otherwise
  `appearance.wallpaper.background` as a solid colour, otherwise no extra
  background (rofi stays transparent over its wallust background; swaylock
  uses its wallust `color=`). Accents use `color3` (warm gold in
  Gruvbox-Material-Dark) for primary/ring/active and `color1` (coral) for
  luciole's secondary (not the teal `color4`).
* The bar and ring colours are read from the environment when charawc starts;
  after changing the palette, log out and back in (or restart the session) for
  `charabar` and the rings to pick up the new colours. foot, rofi, mako, luciole
  and swaylock pick them up sooner (luciole watches its file live; for foot send
  `SIGUSR1` or restart it).

## How do I change the keyboard layout?

There are two independent layouts:

* **Console/TTY:** `KEYMAP` in the answer file (for example `br-abnt2`),
  written to `/etc/default/keyboard` and `/etc/vconsole.conf` (Booster reads
  the latter for the LUKS prompt).
* **Wayland/charawc:** `XKBLAYOUT` and `XKBVARIANT` in the answer file. When
  left empty they are derived from the console `KEYMAP` (`br-abnt2` →
  `br abnt2`, `us-intl` → `us intl`, `uk` → `gb`). They are written to
  `/etc/default/keyboard` and exported as `XKB_DEFAULT_LAYOUT` /
  `XKB_DEFAULT_VARIANT` in `~/start-charawc.sh`.

charawc has **no runtime layout switch** (there is no `setxkbmap` or group
toggle): the neuswc seat builds one libxkbcommon keymap at startup. To change
the Wayland layout:

* Permanently: edit `~/start-charawc.sh`; it exports
  `XKB_DEFAULT_LAYOUT=${XKB_DEFAULT_LAYOUT:-us}` and
  `XKB_DEFAULT_VARIANT=${XKB_DEFAULT_VARIANT:-colemak}` with the installed
  defaults at the end, so change those values (or reinstall with another
  answer file).
* For one session (for example to play a game in qwerty): stop the session and
  start it with overrides:

  ```sh
  XKB_DEFAULT_LAYOUT=us XKB_DEFAULT_VARIANT=basic ~/start-charawc.sh
  ```

  `basic` is the plain qwerty variant of `us`. Passing an empty
  `XKB_DEFAULT_VARIANT=` does not override an installed variant because the
  launcher uses `${XKB_DEFAULT_VARIANT:-colemak}`; use `basic` explicitly.
  Start `~/start-charawc.sh` without the overrides to return to the installed
  layout.
* The console layout (`KEYMAP`) does not change when you only override the
  Wayland variables, and vice versa.
* A variant that does not exist for the layout makes libxkbcommon reject the
  whole keymap (for example `us(us)`); the installer validates against
  xkeyboard-config and falls back to the plain layout, and the generated
  launcher also unsets an invalid variant instead of dying in the seat.

## What is `~/bin/audio` and how do I turn audio off?

The installer writes `~/bin/audio` (not `/bin/audio`). Audio keeps the
distribution default: `pipewire`, `wireplumber` and `pipewire-pulse` start at
login. The script is only a session switch:

```sh
~/bin/audio status   # show the audio processes and /dev/snd
~/bin/audio off      # stop pipewire-pulse, wireplumber and pipewire
~/bin/audio on       # start them again if they are not running
```

`off` lasts for the current session; the services start again at the next
login. `on` writes the process logs to `/tmp/pipewire.log`,
`/tmp/wireplumber.log` and `/tmp/pipewire-pulse.log`.

## Which keys control volume, brightness and media?

The generated charawc config binds the media keys to:

* `wpctl` — `XF86AudioRaiseVolume`, `XF86AudioLowerVolume`, `XF86AudioMute`.
  It comes with wireplumber (`wpctl set-volume @DEFAULT_SINK@ 5%+`,
  `wpctl set-volume @DEFAULT_SINK@ 5%-`, `wpctl set-mute @DEFAULT_SINK@
  toggle`); there is no `pamixer` package in Chimera. Each volume binding also
  signals `charabar` with `SIGUSR1` so the bar updates.
* `brightnessctl` — `XF86MonBrightnessUp`, `XF86MonBrightnessDown`; these
  also signal `charabar` with `SIGUSR1` so the brightness reading refreshes.
* `playerctl` — `XF86AudioPlay`, `XF86AudioPrev`, `XF86AudioNext`.

The wizard also asks about `pipemixer`, a terminal PipeWire volume mixer
(answer key `PIPEMIXER=yes`, the default). Run `pipemixer` inside foot for a
pavucontrol-like TUI. Install `brightnessctl`/`playerctl` if you want those
keys (`doas apk add brightnessctl playerctl`); the bindings are already
written.

## What do the bar modules show?

* `network`: `W<n>` on wifi, where `<n>` is the link quality (0–100) from
  `/proc/net/wireless`; `E` on ethernet; `---` when offline. It follows the
  default-route interface, not just the first interface that is up.
* `volume`: `V<percent>` (or `Muted`).
* `battery`: `<percent>%` plus `↑` while charging or `↓` while discharging.
* `brightness`: `B<percent>` from `/sys/class/backlight`.
* The focused workspace is marked with an accent underline.

The touchpad has tap-to-click and natural (inverse) scrolling enabled by
default. To turn either off for a session, export
`CHARAWC_TOUCHPAD_TAP_TO_CLICK=0` or `CHARAWC_TOUCHPAD_NATURAL_SCROLL=0`
before `~/start-charawc.sh` (or add it to that script).

## How do I lock the screen?

`super+l` locks through `swaylock` (`LOCKER=swaylock` in the answer file). The
configuration in `~/.config/swaylock/config` carries the wallust palette, and
the `~/.local/bin/swaylock` wrapper passes the wallpaper (or solid background)
from `charawc`'s `config.lua`. Unlock with your user password. If
`swaylock` is not installed, select `LOCKER=swaylock` or install it manually;
the binding is present in the generated `config.lua`.

## How do I take screenshots?

* `super+p` — select an area with `slurp` and capture it with `grim`.
* `Print` — capture the whole output with `grim`.

Both are small scripts in `~/.local/bin` (written when `SCREENSHOT=grim`).
They save the PNG under `~/Pictures/screenshots/` and also copy it to the
clipboard with `wl-copy --type image/png`.

## How do I use Bluetooth?

Answer `BLUETOOTH=yes` (or put it in the answer file). The installer installs
`bluez` + `bluetui` (bluez pulls `bluez-dinit` and `pipewire-bluetooth`) and
enables `bluetoothd`. In the session, run:

```sh
bluetui
```

It scans, pairs and connects devices over the BlueZ D-Bus API. If Bluetooth was
skipped during install, run `doas apk add bluez bluetui` and enable the service
with `doas dinitctl enable bluetoothd`.

## How do I set DNS (for example Cloudflare), and what happens to DNS with a VPN?

The default stack uses **openresolv**: `/usr/bin/resolvconf` is a symlink to
`resolvconf-openresolv`, and `/etc/resolv.conf` is a symlink to
`../run/resolvconf/resolv.conf`. With `iwd` + `dhcpcd`, the DHCP and IPv6 RA
name servers are published by `/usr/lib/dhcpcd-hooks/20-resolv.conf`; do
**not** edit `/etc/resolv.conf` directly because it is regenerated.

To prepend Cloudflare (keeping the DHCP servers as fallback), add to
`/etc/resolvconf.conf`:

```sh
name_servers="1.1.1.1 1.0.0.1 2606:4700:4700::1111 2606:4700:4700::1001"
```

and apply it with `doas resolvconf -u`. `name_servers` prepends; use
`name_servers_append` to append instead. Check the result with
`cat /etc/resolv.conf` or `resolvconf -l`.

To use **only** Cloudflare instead of the DHCP-provided servers, add to
`/etc/dhcpcd.conf`:

```sh
static domain_name_servers=1.1.1.1 1.0.0.1 2606:4700:4700::1111 2606:4700:4700::1001
```

and restart dhcpcd (`doas dinitctl restart dhcpcd`, or
`doas dhcpcd -n wlp4s0` for one interface). With `NETSTACK=networkmanager`,
use `doas nmcli connection modify <name> ipv4.dns "1.1.1.1 1.0.0.1"
ipv4.ignore-auto-dns yes` (and the matching `ipv6.*` properties).

With **WireGuard** (`WIREGUARD=yes` installs `wireguard-tools`,
`wireguard-tools-wg-quick`, `nftables` and `openresolv`), a `DNS = ...` line in
`/etc/wireguard/<iface>.conf` makes `doas wg-quick up <iface>` call
`resolvconf -a … -m 0 -x`. The `-x` is exclusive: while the tunnel is up, only
the VPN's DNS servers are in `/etc/resolv.conf`; `doas wg-quick down <iface>`
restores the previous DNS. Without `DNS =` (or when using `wg` directly
instead of `wg-quick`), the system DNS is not changed and queries leave outside
the tunnel. The DNS server must also be covered by `AllowedIPs`: include the
DNS server's address or use `AllowedIPs = 0.0.0.0/0, ::/0`, otherwise DNS
queries still take the normal route. Verify with:

```sh
cat /etc/resolv.conf
resolvconf -l
wg show
ip route
```

## Where do logs go, and how do I disable syslog-ng?

`syslog-ng` is **enabled by default** and recommended, so compositor,
launcher and dinit messages land in `/var/log/messages`. Check it with:

```sh
dinitctl status syslog-ng
tail -n 50 /var/log/messages
```

To disable it, answer `SYSLOG=no` in the wizard/answer file, or on an installed
system:

```sh
doas dinitctl disable syslog-ng
doas dinitctl stop syslog-ng
```

To turn it back on: `doas dinitctl enable syslog-ng` (and `start` if it is not
running yet). The compositor's own log is always kept at
`~/.config/charawc/log/charawc.log`.

## How do I update packages and the kernel?

```sh
doas apk update
doas apk upgrade
```

Chimera's `base-kernel` trigger runs `/etc/kernel.d/60-uki`, which calls
`/usr/local/sbin/chimera-kernel-refresh`: it rebuilds the Booster initramfs and
the UKI (or the bootloader entry) for the new kernel automatically. If you want
to force a rebuild by hand:

```sh
doas chimera-kernel-refresh --force
```

Installing or removing a kernel (`doas apk add linux-lts`, `doas apk del
linux-lts`) also rebuilds the needed images and prunes the artifacts of removed
kernels.

## What starts with the charawc session?

`charawc` starts the entries in `exec_once` inside `~/.config/charawc/config.lua`:
`foot --server` (the terminal server, no window by default), `mako` when
notifications are enabled, and two watchers — `wl-paste --type text --watch
cliphist store` and `wl-paste --type image --watch cliphist store` — (using the
`ext_data_control_v1` protocol implemented by our neuswc) when `CLIPHIST=yes`
so text and copied images both enter the history. `charabar` is part of the compositor. `~/start-charawc.sh` only
sources the saved `~/.config/charawc/wallust.env`; it does not run wallust.
`super+t` runs `footclient`, which asks the running `foot --server`
for a new terminal window instead of starting another foot process.

## How do I start a program at login?

Put it in `exec_once` inside `~/.config/charawc/config.lua`:

```lua
exec_once = {
    { "mako" },
    { "some-program", "--flag" },
},
```

The compositor starts those programs itself, keeps them across a reload and
stops them when it exits. There is no `autostart.sh` and the launcher only owns
the compositor.

## Why no bootloader? Why sbctl instead of ukify? Why booster?

See the notes below; they answer the design questions that come up most often.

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

So the image is built unsigned and signed afterwards with `sbctl`, which does
its own PE signing. The same happens in the kernel hook: a kernel update that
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
dialog from whichever backend the portal picks, and luciole ships one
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

`xdg-desktop-portal-gtk` is worth installing even when luciole is the picker: it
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

To see what an installation actually has:

```sh
grep -h '^Interfaces=' /usr/share/xdg-desktop-portal/portals/*.portal
```

and to see whether the running portal answers for an interface, ask it through
D-Bus (`busctl --user introspect org.freedesktop.portal.Desktop
/org/freedesktop/portal/desktop`).
