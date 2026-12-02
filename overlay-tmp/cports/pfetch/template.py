# Build validado localmente via cbuild (x86_64).
pkgname = "pfetch"
pkgver = "0.6.0"
pkgrel = 0
build_style = "makefile"
hostmakedepends = []
pkgdesc = "Minimalist system info script"
license = "MIT"
url = "https://github.com/dylanaraps/pfetch"
source = f"{url}/archive/refs/tags/0.6.0.tar.gz"
sha256 = "d1f611e61c1f8ae55bd14f8f6054d06fcb9a2d973095367c1626842db66b3182"
# sem suite de testes upstream
options = ["!check"]


def post_install(self):
    self.install_license("LICENSE.md")
