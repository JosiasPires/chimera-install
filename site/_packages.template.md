# Packages

The compositor stack is not in Chimera's repositories, so it is published here as
a small apk repository, built from the templates in [`cports/`](https://github.com/JosiasPires/chimera-install/tree/main/cports)
by CI on every change.

The directory itself is browsable: open
[`/apk/extra/x86_64/`](https://josiaspires.github.io/chimera-install/apk/extra/x86_64/)
to see every package with its size and download one directly.

## Using the repository

```sh
# the key first: without it apk refuses the repository as untrusted
doas sh -c 'mkdir -p /usr/lib/apk/keys &&
    curl -fsSL https://josiaspires.github.io/chimera-install/apk/keys/ci.rsa.pub \
        -o /usr/lib/apk/keys/ci.rsa.pub'
# drop a file in repositories.d instead of overwriting /etc/apk/repositories:
# that file holds Chimera's own main and user repositories. No "v3" and no
# /x86_64 at the end: apk appends the architecture itself, and this repository
# publishes the v2 index (APKINDEX.tar.gz) -- a "v3" line would ask for
# Packages.adb. This is the line the installer writes.
doas sh -c 'echo "https://josiaspires.github.io/chimera-install/apk/extra" \
    > /etc/apk/repositories.d/03-chimera-install.list'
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

### neuwld and the GPUs

There is **one** `neuwld`, and it works on every GPU. Its first backend is
`gbm`, which asks Mesa for a renderer instead of naming a driver: on a virtual
machine it gets `virgl`, on AMD `radeonsi`, on Intel `iris` — the same package,
no variant to pick.

```
wld: EGL 1.5, GL renderer: virgl (AMD Radeon Graphics (radeonsi, renoir, ACO, ...))
wld: selected DRM backend gbm
```

If `gbm` cannot get a context, `neuwld` falls back to the `intel` and `nouveau`
backend names, and only then to the *dumb* DRM driver — which still draws, in
software, so a machine without working EGL is slow instead of dead.

The backend can be forced for debugging with `WLD_DRM_DRIVER=<name>`
(the names are `gbm`, `intel`, `nouveau`, `dumb`) or one can be removed with
`WLD_DRM_NO_<NAME>` — there is no GPU question in the installer, because there
is one package for every GPU. A name that is not in that list, `amdgpu` for
instance, matches nothing and leaves only the software `dumb` driver.

### luciole and libc++

`luciole` is the odd one out: it is a C++23 application that needs two library
facilities libc++ does not implement — `std::move_only_function` and
`std::atomic<std::shared_ptr<T>>` (both feature macros are commented out in
`<version>`). Chimera ships no libstdc++ at all: the `gcc` package carries only
the compiler, so there is nothing to fall back to. `cports/extra/luciole/files/libcxx_compat.h`
provides both types and `prepare()` rewrites the references.

musl is not the problem: upstream verifies libstdc++ 15.2 on Alpine/musl, and the
`getdents64` failure in their issue #279 was fixed by moving to
`syscall(SYS_getdents64)`. The package builds with clang and links no libstdc++.

## Building a package yourself

The installer only installs. To change something (a patch, a different build
option) you build it on a Chimera system, as a regular user:

```sh
git clone https://github.com/chimera-linux/cports ~/cports
cp -r cports/extra/* ~/cports/extra/ && cp -r cports/main/* ~/cports/main/
printf '\n[build]\ncategories = main extra\n' >> ~/cports/etc/config.ini
cd ~/cports && ./cbuild keygen && ./cbuild bootstrap
./cbuild pkg extra/charawc
doas apk add --allow-untrusted ~/cports/packages/extra/x86_64/charawc-*.apk
```

`cbuild` refuses to run as root and needs bubblewrap, which is why this cannot
happen from inside the installer.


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

### Local patch: child views (menus) above the windows

Our `neuswc` package carries one patch the fork does not have yet. A child view
— a menu, a tooltip, a subsurface carrying content — used to be stacked
relative to its parent, so a window repainting over that spot buried it: an
application's context menu appeared *under* the neighbouring window, or only in
the gap between two windows. The patch shows such a view and lifts it to the
overlay layer, the same one the bar uses; it stays below the lock layer, so a
lock screen still covers a menu. Without it, menus from GTK4 and Gecko clients
are unusable.
