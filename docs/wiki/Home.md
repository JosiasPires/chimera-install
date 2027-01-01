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
own overlay: <https://josiaspires.github.io/chimera-install/apk/extra/x86_64>.

The script never touches anything outside the disk you select, and it refuses
to run unless it finds `chimera-bootstrap` (i.e. it thinks it is on a Chimera
live medium).

## Documentation map

| Page | What is covered |
| --- | --- |
| [Installation](Installation) | What you get, requirements, interactive walkthrough |
| [Answer files](Answer-files) | Non-interactive installs, examples, every answer key and flag |
| [Disk and encryption](Disk-and-encryption) | Partition layouts, GPT, LUKS2 full-disk encryption |
| [Boot and initramfs](Boot-and-initramfs) | GRUB, systemd-boot, EFISTUB/UKI, Secure Boot, Booster, kernel upgrades |
| [Desktop (charawc)](Desktop) | `config.lua`, wallust, charabar, tiling, session, lock, screenshots, clipboard, file manager/portal |
| [System and services](System-and-services) | zram, network, shell, terminal, services, logging, memory |
| [Verification](Verification) | Tested paths and the render-node requirement |
| [Troubleshooting](Troubleshooting) | Known errors and fixes |
| [FAQ](FAQ) | Common tasks: wallpaper, keyboard layout, audio switch, logging, updates |
| [Repository and packages](Repository-and-packages) | Layout, finding packages, site, CI build, signing |
| [Credits](Credits) | Upstream projects and license |

The published documentation site is <https://josiaspires.github.io/chimera-install/>.
