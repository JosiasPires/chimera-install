# Packages

The compositor stack is not in Chimera's repositories, so it is published here as
a small apk repository, built from the templates in [`cports/`](https://github.com/)
by CI on every change.

## Using the repository

```sh
echo "https://USER.github.io/chimera-install/apk/extra/x86_64" |
    doas tee /etc/apk/repositories
doas apk update
doas apk add neuwld neuswc charawc
```

The index is signed in CI and the public key is published at `/apk/keys/`. The
installer installs that key into the target before its first `apk add`, so the
packages verify; if the key cannot be fetched it says so and falls back to
`--allow-untrusted`.

The installer does all of this for you when you pick the prebuilt stack.
To use a different repository, set one variable — in the answer file or by
editing the top of the script:

```sh
PREBUILT_REPO="https://USER.github.io/chimera-install/apk/extra/x86_64"
PREBUILT_KEY="https://USER.github.io/chimera-install/apk/keys/ci.rsa.pub"
```

A valid `APKINDEX.tar.gz` is what makes `apk` know these packages: they show up
in `apk info`, and `apk upgrade` can update them. If the index is missing or
broken, the installer falls back to installing the `.apk` files by URL, which
works but leaves them untracked.

## What is in it

{{PACKAGES}}

### neuwld and the AMD backend

`neuwld` from the `main` branch implements the **intel** and **nouveau**
backends. On an AMD GPU there is no accelerated path: `neuwld` falls back to the
*dumb* DRM driver, so the compositor starts but draws in software. The
`notjustamdgpu` branch adds the amdgpu backend, and it is published as a second
package rather than replacing the first:

```sh
doas apk add neuwld-amd
```

`neuwld-amd` declares `provides = neuwld` (so `neuswc`, `neuipc`, `mojito`,
`chum`, `swiv` and `bswc` are satisfied) and `replaces = neuwld` (so it can take
its files). The installer selects it when the GPU reports vendor `0x1002`, or
when you answer `amdgpu` to the GPU driver question; `auto` reads
`/sys/class/drm/*/device/vendor`.

### luciole and libc++

`luciole` is the odd one out: it is a C++23 application that needs two library
facilities libc++ does not implement — `std::move_only_function` and
`std::atomic<std::shared_ptr<T>>` (both feature macros are commented out in
`<version>`). Chimera ships no libstdc++ at all: the `gcc` package carries only
the compiler, so there is nothing to fall back to. `cports/luciole/files/libcxx_compat.h`
provides both types and `prepare()` rewrites the references.

musl is not the problem: upstream verifies libstdc++ 15.2 on Alpine/musl, and the
`getdents64` failure in their issue #279 was fixed by moving to
`syscall(SYS_getdents64)`. The package builds with clang and links no libstdc++.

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
cp -r cports/extra/* ~/cports/extra/ && cp -r cports/main/* ~/cports/main/
printf '\n[build]\ncategories = main extra\n' >>~/cports/etc/config.ini
cd ~/cports && ./cbuild pkg extra/charawc
```

## How the packages are published

`.github/workflows/pages.yml` builds them on `ubuntu-24.04`:

1. install a static `apk` binary, `bubblewrap` and `ruff` (cbuild's linter);
2. allow unprivileged user namespaces, which the runner blocks by default;
3. check out `chimera-linux/cports`, overlay our templates into `extra/` and the
   category template into `main/`, and declare both in `etc/config.ini`
   (`categories = main extra`) — without that cbuild only builds `main`, and
   without Chimera's own `user` repository the dependencies that live there
   (`tomlplusplus`, for luciole) are reported as missing;
4. `./cbuild bootstrap`, then `./cbuild pkg extra/...` for each package;
5. `apk index` to produce a real `APKINDEX.tar.gz` — the previous repository had
   a file with that name that was not even gzip, which is why `apk update`
   refused it;
6. deploy the packages and this site together to GitHub Pages.

Versions follow Chimera's convention: `<upstream version>_git<YYYYMMDD>` for git
snapshots (the date of the pinned commit), plain versions for releases.
