# luciole -- native Wayland file manager (Noctalia)
#
# C++23, direct Wayland + OpenGL ES, no Qt and no GTK. It still uses GIO (glib)
# and gdk-pixbuf, and needs gvfs at runtime for the trash and remote backends.
#
# Toolchain: musl is a non-issue (upstream verifies libstdc++ 15.2 on
# Alpine/musl; the getdents64 breakage of #279 was fixed upstream by moving to
# syscall(SYS_getdents64)). libc++, however, has no std::move_only_function --
# it is commented out in <version> -- and Chimera ships no libstdc++ at all, so
# prepare() adds a small compatibility header, the same way the project would
# have to for any libc++ port.
pkgname = "luciole"
pkgver = "0.1.0_git20261201"
pkgrel = 1
build_style = "meson"
# upstream defaults to werror=true; a different compiler than they test with is
# not a reason to refuse to build the package
configure_args = ["-Dwerror=false", "-Dtests=disabled", "-Dbenchmarks=false"]
hostmakedepends = [
    "meson",
    "ninja",
    "pkgconf",
    "wayland-devel",  # wayland-scanner
]
makedepends = [
    "acl-devel",
    "cairo-devel",
    "curl-devel",
    "fontconfig-devel",
    "freetype-devel",
    "gdk-pixbuf-devel",
    "glib-devel",
    "harfbuzz-devel",
    "libarchive-devel",
    "libepoxy-devel",
    "libjxl-devel",
    "libpng-devel",
    "librsvg-devel",
    "libwebp-devel",
    "libxkbcommon-devel",
    "libxml2-devel",
    "mesa-devel",
    "nlohmann-json",
    "pango-devel",
    "stb",
    "tomlplusplus-devel",
    "wayland-devel",
    "wayland-protocols",
    "xz-devel",
]
depends = [
    "gdk-pixbuf",
    "glib",
    "gvfs",
    "libarchive",
    "libepoxy",
    "libjxl",
    "librsvg",
    "libwebp",
    "pango",
    "tomlplusplus",
    "wayland",
    "xz",
]
pkgdesc = "Native Wayland file manager"
license = "MIT"
url = "https://github.com/noctalia-dev/luciole"
_commit = "beb2c5449492bc6df0f36bccae3a3d4a2aa8312e"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "fd74eb0a89f8b20b09375e555c36b7ad3a81142c7aa17cd4dec81a119e546e69"


def prepare(self):
    # Chimera's stb package installs the headers flat in /usr/include
    # (stb_image_resize2.h); upstream expects the checkout layout with an stb/
    # prefix. Flatten every reference instead of shipping a private copy, and
    # swap the two C++23 facilities libc++ lacks for the compat types in files/.
    _stb = "stb/stb_image_resize2.h"
    for _p in self.cwd.rglob("*"):
        if _p.suffix in (".cpp", ".h", ".hpp", ".cc"):
            _t = _p.read_text()
            _n = _t.replace("stb/stb_image", "stb_image").replace(
                "std::move_only_function", "luciole_compat::move_only_function"
            )
            # std::atomic<std::shared_ptr<X>> loses one level of template
            # nesting, so its closing angle bracket goes too. No regex: cbuild
            # only allows imports from cbuild.util in templates.
            _atomic = "std::atomic<std::shared_ptr<"
            while _atomic in _n:
                _head = _n.index(_atomic)
                _body = _head + len(_atomic)
                _end = _n.index(">>", _body)
                _inner = _n[_body:_end]
                _n = (
                    _n[:_head]
                    + "luciole_compat::atomic_shared_ptr<"
                    + _inner
                    + ">"
                    + _n[_end + 2 :]
                )
            # only the std:: swaps need the compat header; the stb rewrite also
            # hits lib/, whose targets do not carry -I<project root>
            if "luciole_compat::" in _n and "compat/libcxx_compat.h" not in _n:
                _n = '#include "compat/libcxx_compat.h"\n' + _n
            if _n != _t:
                _p.write_text(_n)
        elif _p.name == "meson.build":
            _t = _p.read_text()
            if _stb in _t:
                _p.write_text(_t.replace(_stb, "stb_image_resize2.h"))

    _dst = self.cwd / "compat" / "libcxx_compat.h"
    _dst.parent.mkdir(exist_ok=True)
    _dst.write_text(
        (self.template_path / "files" / "libcxx_compat.h").read_text()
    )
