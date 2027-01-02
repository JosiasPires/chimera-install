# neuwld -- wld fork by paddle1407, the one charawc/neuswc are built on.
#
# Driver order is gbm, amdgpu, intel, nouveau, dumb: gbm goes first because it
# asks Mesa for a real EGL/GBM context, which gives hardware acceleration on
# AMD, Intel and NVIDIA alike. The 2D amdgpu SDMA 4.x backend is second (and on
# GFX9 Renoir/gfx90c blends with compute shaders by default, WLD_AMDGPU_COMPUTE=0
# disables it); the intel/nouveau backends stay as fallbacks for systems with
# no usable EGL stack, and dumb is the software path. So there is nothing to
# choose at install time -- the library picks the first backend that drives the
# device, and WLD_DRM_DRIVER / WLD_DRM_NO_<NAME> override that at runtime.
#
# Driver selection at build time is -Ddrivers= (plural, a list); the build wants
# gbm explicitly, and c23 (older compilers spell it c2x).
pkgname = "neuwld"
pkgver = "0.1_git20261231"
pkgrel = 4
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
# below. This version is the JosiasPires fork (f092a0e on sdma-backend, merge of
# diag/amdgpu-compute-fallback): adds a 2D amdgpu backend (SDMA 4.x
# fills/copies, linear dma-buf import/export, shadow composition, async
# sync_file fences) beside gbm, which stays first in the driver order;
# WLD_DRM_DRIVER=amdgpu selects it. On GFX9 Renoir/gfx90c the backend also runs
# blend_region/blend_scaled as compute shaders by default (>=128x128 pixels);
# WLD_AMDGPU_COMPUTE=0 disables that. The r4 diagnostics log the GPU queries and
# each compute_setup exit and, with WLD_AMDGPU_STATS=1, break the blend/scaled
# fallbacks down by reason (no retry or behavior change).
# Partial-width fills copy blocks from a solid tile (256x256 default) kept
# in a 16-entry LRU cache (4 MiB), with WLD_AMDGPU_SOLID_TILE=128|256|512
# selectable for measurement.
url = "https://josiaspires.github.io/chimera-install/apk/sources"
source = f"{url}/neuwld-f092a0ecb1d9b9062c01e676967e6798f5139240.tar.gz"
sha256 = "0338b45d0ea33549fc13f5408973a63871f2e70660907d14a6ab24988864595d"


def post_install(self):
    self.install_license("COPYING")


@split("devel")
def _(self):
    # libwld.so lives in the main package (unversioned SONAME): the headers and
    # .pc files alone would install without the library
    self.depends += [self.with_pkgver("neuwld")]
    return self.default_devel()
