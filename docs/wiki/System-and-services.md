# System, network and services

## zram, network, shell, terminal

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
* `foot` + `foot-terminfo` (the package also ships `footclient`). The charawc
  session starts `foot --server` in `exec_once`, binds `super+t` to `footclient`
  and exports `TERMINAL=footclient` in `~/start-charawc.sh`; plain logins get
  `TERMINAL=foot` from `/etc/profile.d/10-terminal.sh`.


## Services, logging and memory

**Logging is enabled by default and recommended.** `syslog-ng` ships with
`base-full` and is enabled on every install, so daemons (including swc-launch
and the compositor launcher) write to `/var/log/messages`; without it anything
that logs through `/dev/log` loses its messages, which is exactly how a
compositor failure went unexplained for a whole session. Answer `SYSLOG=no` (or
`doas dinitctl disable syslog-ng`) to turn it off.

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
