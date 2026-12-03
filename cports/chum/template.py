# chum: seleção de área da tela para o bswc/neuswc (usado pelo super+p).
# Compila com o Makefile do upstream, que resolve tudo por pkg-config; o
# compilador precisa ser dito explicitamente porque o Chimera não tem `cc`.
pkgname = "chum"
pkgver = "0.1_git20260223"
pkgrel = 0
build_style = "makefile"
make_build_args = ["CC=clang"]
make_install_args = ["CC=clang"]
hostmakedepends = [
    "pkgconf",
]
makedepends = [
    "libdrm-devel",
    "libinput-devel",
    "libxcb-devel",
    "libxkbcommon-devel",
    "neuswc",
    "neuswc-devel",
    "neuwld",
    "neuwld-devel",
    "pixman-devel",
    "udev-devel",
    "wayland-devel",
    "xcb-util-wm-devel",
]
pkgdesc = "Screen area selection tool for the bswc stack"
license = "ISC"
url = "https://git.sr.ht/~dlm/chum"
source = f"{url}/archive/979c8bd048fa355382c286d0c01f92af526249f0.tar.gz"
sha256 = "74fc049845615b226a57c1670e175f7e293971201a1b5fe64724567f93670f92"
# sem suite de testes upstream
options = ["!check"]


def post_install(self):
    self.install_license("LICENSE")
