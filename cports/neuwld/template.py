# neuwld -- wld fork used by neuswc/bswc
#
# Meson option is -Ddrivers= (plural), and it accepts a list or "auto":
# `meson setup build -Ddrivers=auto` is what works on every branch. Passing
# -Ddriver= (singular) is silently ignored and you get a backend-less build.
#
# Branches upstream:
#   main             -> intel + nouveau only (no AMD)
#   notjustamdgpu    -> main + amdgpu (the one to use on AMD)
#   amdgpu           -> unmaintained, needs source edits to build
#
# On AMD, switch url/_commit to the notjustamdgpu branch. The commit below is
# from `main`; bump it together with sha256 when you change branches.
pkgname = "neuwld"
pkgver = "0.1_git20260813"
pkgrel = 0
build_style = "meson"
hostmakedepends = ["meson", "pkgconf"]
makedepends = [
    "fontconfig-devel",
    "libdrm-devel",
    "linux-headers",
    "mesa-devel",
    "pixman-devel",
    "wayland-devel",
    "wayland-protocols",
]
pkgdesc = "Wayland DRM/EGL abstraction library"
license = "MIT"
url = "https://git.sr.ht/~shrub900/neuwld"
source = f"{url}/archive/554f827cadfdfcc276c709dbffa3b2b04c70cf7c.tar.gz"
sha256 = "b2bf77350f260cca046091d28f4a8af89cc495d1d983f3bbed8e2e39f5be86c1"


def post_install(self):
    self.install_license("COPYING")


@split("devel")
def _(self):
    return self.default_devel()
