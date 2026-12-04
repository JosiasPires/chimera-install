# The `extra` category: this project's own repository, separate from Chimera's
# `user` so the two cannot be confused -- both in the published URL
# (/apk/extra/x86_64) and in cbuild's own category list.
#
# cbuild refuses to build anything whose repository is not in its `categories`
# list, and register_cats() looks for exactly this template to validate the name,
# so it has to exist even though nobody installs it.
pkgname = "chimera-repo-extra"
pkgver = "0.3"
pkgrel = 0
build_style = "meta"
depends = ["chimera-repo-main"]
pkgdesc = "chimera-install extra repository"
license = "custom:meta"
url = "https://josiaspires.github.io/chimera-install/"


def install(self):
    self.install_file(
        self.files_path / "extra.list",
        "usr/lib/apk/repositories.d",
        name="10-repo-extra.list",
    )
