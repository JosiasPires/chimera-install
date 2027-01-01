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
pkgver = "1.3.0"
pkgrel = 0
build_style = "meson"
# 1.3.0 already defaults werror=false for packagers; keep it explicit so a
# warning from a different compiler/toolchain does not become a build failure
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
_commit = "36ce1a3913c47397f4da41cc68fe0b720d3ade15"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "9002677721b2b3e52ac9fde7bfe6a267b135c6c98cba0c07cebf800421e2f56d"


def prepare(self):
    # Chimera's stb package installs the headers flat in /usr/include
    # (stb_image_resize2.h, stb_image_write.h); upstream expects the checkout
    # layout with an stb/ prefix. Flatten every reference instead of shipping a
    # private copy, and swap the two C++23 facilities libc++ lacks for the
    # compat types in files/.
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
            # v1.3.0 also checks stb/stb_image_write.h in lib/meson.build
            _t = _p.read_text()
            _n = _t.replace("stb/stb_image", "stb_image")
            if _n != _t:
                _p.write_text(_n)

    # libc++ answers errc::not_supported (ENOTSUP, 95) from
    # std::filesystem::equivalent() when either path does not exist, where
    # libstdc++ answers no_such_file_or_directory; the standard calls that case
    # an error but does not fix which error_code. The settings writer only
    # tolerates ENOENT, so on a libc++ build the first save dies with
    # "settings.toml: cannot inspect base configuration: Not supported".
    # config.toml and settings.toml are two different names in one directory,
    # so an inconclusive answer is not a reason to refuse the write.
    _settings = self.cwd / "src" / "config" / "settings.cpp"
    _src = _settings.read_text()
    _from = (
        "        if (aliasError && aliasError != std::errc::no_such_file_or_directory) {\n"
        '          return std::unexpected(std::format("cannot inspect base configuration: {}", aliasError.message()));\n'
        "        }"
    )
    _to = (
        "        // libc++ on musl answers ENOTSUP here; the two paths are different\n"
        "        // file names in the same directory, so carry on rather than refuse\n"
        "        if (aliasError && aliasError != std::errc::no_such_file_or_directory) {\n"
        "          aliasError.clear();\n"
        "        }"
    )
    if _from in _src:
        _settings.write_text(_src.replace(_from, _to, 1))
    else:
        self.error(
            "settings.cpp: the equivalent() guard moved, the patch needs updating"
        )

    _dst = self.cwd / "compat" / "libcxx_compat.h"
    _dst.parent.mkdir(exist_ok=True)
    _dst.write_text(
        (self.template_path / "files" / "libcxx_compat.h").read_text()
    )
