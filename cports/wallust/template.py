# wallust -- generate colour schemes from an image (used by the bswc stack)
#
# Not packaged in Chimera, so it is built here. Two things were learned building
# it by hand on Chimera (musl, clang):
#
#   * cargo needs a linker it can find: `cc` does not exist, so CC and the musl
#     target linker both point at clang;
#   * a clean build takes ~6m30s with 12 cores, so it is worth caching.
#
# The runtime side is simple: `wallust run <image>` reads the picture and writes
# ~/.config/wallust/wallust.toml plus the files configured in its templates.

pkgname = "wallust"
pkgver = "3.4.0"
pkgrel = 0
build_style = "cargo"
hostmakedepends = ["cargo", "llvm-clang", "binutils", "pkgconf"]
depends = ["ca-certificates"]
pkgdesc = "Colour scheme generator for terminals and window managers"
license = "MIT"
url = "https://codeberg.org/explosion-mental/wallust"
_commit = "a09480bc85d27556381eabfb73f18baa2235c25f"
source = f"{url}/archive/{_commit}.tar.gz"
# cbuild cannot know this hash before the first build; run `cbuild` once and
# paste the value it prints for the fetched tarball.
sha256 = "0000000000000000000000000000000000000000000000000000000000000000"
env = {
    "CC": "clang",
    "CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER": "clang",
    "CARGO_NET_OFFLINE": "false",
}
options = ["!check"]

def post_install(self):
    self.install_license("LICENSE")
