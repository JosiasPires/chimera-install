# neuwld -- wld fork by paddle1407, the one charawc/neuswc are built on.
#
# Driver order is gbm, intel, nouveau, dumb: gbm goes first because it is the
# only one that asks Mesa for a real EGL/GBM context, which is what gives
# hardware acceleration on AMD, Intel and NVIDIA alike. The intel/nouveau
# backends stay as fallbacks for systems with no usable EGL stack, and dumb is
# the software path. So on an AMD (or Intel, or NVIDIA) machine there is nothing
# to choose at install time -- the library picks the first backend that can
# actually drive the device, and WLD_DRM_DRIVER / WLD_DRM_NO_<NAME> at runtime
# override that when a display misbehaves.
#
# Driver selection at build time is -Ddrivers= (plural, a list); the build wants
# gbm explicitly, and c23 (older compilers spell it c2x).
pkgname = "neuwld"
pkgver = "0.1_git20261231"
pkgrel = 1
build_style = "meson"
configure_args = ["-Ddrm=enabled", "-Ddrivers=auto,gbm", "-Dc_std=c23,c2x"]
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
pkgdesc = "Wayland DRM/EGL abstraction library for charaWC"
license = "MIT"
#
# paddle1407 took the upstream repositories down (GitHub 404, Dec 2026); the
# tarballs are vendored in vendor/<pkg>-<pkgver>/ and published at the URL
# below. This version is the JosiasPires fork (1bfe1ca): adds a 2D amdgpu
# backend (SDMA 4.x fills/copies, linear dma-buf import/export, shadow
# composition, async sync_file fences) beside gbm, which stays first in the
# driver order; WLD_DRM_DRIVER=amdgpu selects it.
url = "https://josiaspires.github.io/chimera-install/apk/sources"
source = f"{url}/neuwld-1bfe1ca45d4d9db8558cb76f6d927a64fd9cc8ef.tar.gz"
sha256 = "7f267e940c496aed89660af79c16b99ba1dd371fcf6d9da29ece18182c123caa"


def post_install(self):
    self.install_license("COPYING")


@split("devel")
def _(self):
    # libwld.so lives in the main package (unversioned SONAME): the headers and
    # .pc files alone would install without the library
    self.depends += [self.with_pkgver("neuwld")]
    return self.default_devel()
