# Packages

The compositor stack is not in Chimera's repositories, so it is published here as
a small apk repository, built from the templates in [`cports/`](https://github.com/)
by CI on every change.

## Using the repository

```sh
echo "https://USER.github.io/chimera-install/apk/user/x86_64" |
    doas tee /etc/apk/repositories
doas apk update
doas apk add bswc neuswc neuwld neuipc mojito wawa
```

If the repository is published unsigned, apk needs to be told to trust it:

```sh
doas apk add --allow-untrusted bswc neuswc neuwld neuipc
```

The installer does exactly this for you when you pick `DESKTOP_SOURCE=prebuilt`.
To use a different repository, set one variable — in the answer file or by
editing the top of the script:

```sh
PREBUILT_REPO="https://USER.github.io/chimera-install/apk/user/x86_64"
PREBUILT_KEY="https://USER.github.io/chimera-install/apk/keys/ci.rsa.pub"
```

A valid `APKINDEX.tar.gz` is what makes `apk` know these packages: they show up
in `apk info`, and `apk upgrade` can update them. If the index is missing or
broken, the installer falls back to installing the `.apk` files by URL, which
works but leaves them untracked.

## What is in it

| Package | Version | What it is |
| --- | --- | --- |
| `bswc` | `0.1_git20260520` | Simple dynamic tiling wayland compositor |
| `hst` | `0.1_git20260805` | Wayland-native terminal emulator |
| `mojito` | `0.1_git20260830` | Featherweight lemonbar-compatible bar for Wayland |
| `neuipc` | `0.1_git20260423` | Lightweight unix IPC library for wayland compositors |
| `neuswc` | `0.1_git20261002` | Wayland compositor toolkit (swc fork) |
| `neuwld` | `0.1_git20260813` | Wayland DRM/EGL abstraction library (swc dependency) |
| `pfetch` | `0.6.0` | Minimalist system info script |
| `wallust` | `3.4.0` | Colour scheme generator for terminals and window managers |
| `wawa` | `0.1_git20261004` | Simplest wallpaper utility for Wayland |

## Building from the templates

Answer yes to the cports templates question (or set `CPORTS_TEMPLATES=yes`) and
the target gets `/usr/local/src/chimera-cports`, the `cports-build` wrapper and
`base-cbuild-host` (python, apk-tools, git, bubblewrap). After the first boot,
as your user — `cbuild` refuses to run as root:

```sh
cports-build bswc
doas apk add --allow-untrusted ~/.cache/cports/packages/bswc-*.apk
```

Nothing is compiled during the install; this is a ready-to-use packaging setup
for later, for when you want to patch something and rebuild it.

You can also work in the official tree instead:

```sh
git clone https://github.com/chimera-linux/cports ~/cports
cp -r cports/neuipc cports/bswc ~/cports/user/
cd ~/cports && ./cbuild user/neuipc && ./cbuild user/bswc
```

## How the packages are published

`.github/workflows/pages.yml` builds them on `ubuntu-latest`:

1. install a static `apk` binary, `bubblewrap` and `ruff` (cbuild's linter);
2. allow unprivileged user namespaces, which the runner blocks by default;
3. check out `chimera-linux/cports`, overlay our templates into `user/`;
4. `./cbuild bootstrap`, then `./cbuild pkg user/...` for each package;
5. `apk index` to produce a real `APKINDEX.tar.gz` — the previous repository had
   a file with that name that was not even gzip, which is why `apk update`
   refused it;
6. deploy the packages and this site together to GitHub Pages.

Versions follow Chimera's convention: `<upstream version>_git<YYYYMMDD>` for git
snapshots (the date of the pinned commit), plain versions for releases.
