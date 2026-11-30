# neuwld -- wld fork used by neuswc/bswc
#
# This template builds the *amdgpu* branch (Mesa/GBM based DRM backend), which
# is what an AMD machine needs. For Intel or NVIDIA use the `main` branch and
# change `configure_args` / `_commit` accordingly:
#
#   main branch: 712fa71be579f3796b3cd500de87c736a8617dd7
#   sha256:      6821c577f5f3274ed7462247fedcc7e8653758223d9cb95525b2b42d1474fa03
#   configure_args = ["-Ddriver=intel"]   or  ["-Ddriver=nouveau"]

pkgname = "neuwld"
pkgver = "0.0.1"
pkgrel = 0
build_style = "meson"
configure_args = ["-Ddriver=amdgpu"]
hostmakedepends = ["meson", "pkgconf"]
makedepends = [
    "libdrm-devel",
    "linux-headers",
    "mesa-devel",
    "pixman-devel",
    "wayland-devel",
    "wayland-protocols",
]
pkgdesc = "Wayland DRM/EGL abstraction library (swc dependency, amdgpu fork)"
license = "MIT"
url = "https://git.sr.ht/~shrub900/neuwld"
_commit = "b619fb04867597ffe97498308d4910f6e5b1d2ae"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "669c05516c9ea73f1864a9a3f2d405258ec0df504eed50f52776ae666e5e1f42"


def post_install(self):
    self.install_license("LICENCE")
