# neuipc -- lightweight unix domain socket IPC layer used by bswc
#
# Plain C + meson, no dependencies beyond a C compiler and libc (musl here).
pkgname = "neuipc"
pkgver = "0.1_git20260423"
pkgrel = 0
build_style = "meson"
hostmakedepends = ["meson", "pkgconf"]
pkgdesc = "Lightweight unix IPC library for wayland compositors"
license = "ISC"
url = "https://codeberg.org/binkd/neuipc"
_commit = "d654f2fa0013237f1681fd1d8c6653a38c3cc753"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "8b9855cec09079b15b1cd293aba139f63d0b716e7980a422f2fefc5224215042"


def post_install(self):
    self.install_license("LICENSE")


@split("devel")
def _(self):
    return self.default_devel()
