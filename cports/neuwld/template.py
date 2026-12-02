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
configure_args = ["-Ddrivers=auto"]
hostmakedepends = ["meson", "pkgconf"]
makedepends = [
    "libdrm-devel",
    "linux-headers",
    "mesa-devel",
    "pixman-devel",
    "wayland-devel",
    "wayland-protocols",
]
pkgdesc = "Wayland DRM/EGL abstraction library (swc dependency)"
license = "MIT"
url = "https://git.sr.ht/~shrub900/neuwld"
_commit = "b619fb04867597ffe97498308d4910f6e5b1d2ae"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "669c05516c9ea73f1864a9a3f2d405258ec0df504eed50f52776ae666e5e1f42"


def post_install(self):
    self.install_license("LICENCE")
