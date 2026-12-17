#!/usr/bin/env python3
"""Apply LineageOS 24.0 CI patches for Soong limits, debug-info stripping, and WebView arches."""

from pathlib import Path
import os
import sys


def replace_optional(path: Path, old: str, new: str, marker: str) -> None:
    if not path.is_file():
        print(f"[skip] {path}: file not found")
        return
    text = path.read_text(encoding="utf-8")
    if marker in text:
        print(f"[skip] {path}: already patched")
        return
    if old not in text:
        print(f"[skip] {path}: expected snippet not found, leaving untouched")
        return
    path.write_text(text.replace(old, new, 1), encoding="utf-8")
    print(f"[ok]   {path}: patched")


def patch_soong_abi(root: Path) -> None:
    """Allow SKIP_ABI_CHECKS=true to disable NDK ABI stg dumps on CI runners."""
    ndk_lib_go = root / "build/soong/cc/ndk_library.go"
    old_ndk = 'func (this *stubDecorator) canDumpAbi(ctx ModuleContext) bool {\n\tif runtime.GOOS == "darwin" {'
    new_ndk = (
        "func (this *stubDecorator) canDumpAbi(ctx ModuleContext) bool {\n"
        '\tif ctx.Config().IsEnvTrue("SKIP_ABI_CHECKS") {\n'
        "\t\treturn false\n"
        "\t}\n"
        '\tif runtime.GOOS == "darwin" {'
    )
    replace_optional(ndk_lib_go, old_ndk, new_ndk, 'IsEnvTrue("SKIP_ABI_CHECKS")')


def patch_soong_memory(root: Path) -> None:
    """Bound Go heap growth and worker threads in soong_build for hosted CI runners."""
    soong_go = root / "build/soong/ui/build/soong.go"
    old_env = '\t\t\tninjaEnv.Set("TOP", os.Getenv("TOP"))'
    new_env = (
        '\t\t\tninjaEnv.Set("TOP", os.Getenv("TOP"))\n'
        '\t\t\tninjaEnv.Set("GOGC", os.Getenv("GOGC"))\n'
        '\t\t\tninjaEnv.Set("GOMEMLIMIT", os.Getenv("GOMEMLIMIT"))\n'
        '\t\t\tninjaEnv.Set("GOMAXPROCS", "2")'
    )
    replace_optional(soong_go, old_env, new_env, 'ninjaEnv.Set("GOGC"')


def patch_debug_bloat(root: Path) -> None:
    """Strip DWARF debug info bloat from ART and Rust to keep out/ within 146 GiB CI runners."""
    art_bp = root / "art/build/Android.bp"
    old_art = '        "-fno-rtti",\n        "-ggdb3",'
    new_art = '        "-fno-rtti",\n        "-g0",'
    replace_optional(art_bp, old_art, new_art, new_art)

    rust_go = root / "build/soong/rust/config/global.go"
    old_rust_dbg = '\t\t"-C debuginfo=2",'
    new_rust_dbg = '\t\t"-C debuginfo=0",'
    replace_optional(rust_go, old_rust_dbg, new_rust_dbg, new_rust_dbg)

    old_rust_prof = (
        '\t\t"-C panic=abort",\n'
        "\t\t// Generate additional debug info for AutoFDO\n"
        '\t\t"-Z debug-info-for-profiling",'
    )
    new_rust_prof = (
        '\t\t"-C panic=abort",\n'
        "\t\t// Profiling debug info disabled for CI disk space"
    )
    replace_optional(
        rust_go,
        old_rust_prof,
        new_rust_prof,
        "// Profiling debug info disabled for CI disk space",
    )


def patch_webview_arches(root: Path) -> None:
    """Drop removed x86/x86_64 WebView prebuilts from external/chromium-webview Android.bp."""
    webview_bp = root / "external/chromium-webview/patches/os_pickup.bp"
    old_wv = (
        "        arm64: {\n"
        '            apk: "prebuilt/arm64/webview.apk",\n'
        "        },\n"
        "        x86: {\n"
        '            apk: "prebuilt/x86/webview.apk",\n'
        "        },\n"
        "        x86_64: {\n"
        '            apk: "prebuilt/x86_64/webview.apk",\n'
        "        },\n"
        "    },"
    )
    new_wv = (
        "        arm64: {\n"
        '            apk: "prebuilt/arm64/webview.apk",\n'
        "        },\n"
        "    },"
    )
    replace_optional(webview_bp, old_wv, new_wv, new_wv)


def patch_mesa_freedreno_fallback(root: Path) -> None:
    """Only allow wrapdb fallbacks in freedreno when freedreno tools are requested.

    libarchive -> libxml-2.0 wrap fallbacks download and build subprojects/libxml2's
    xmllint against Android's stripped libxml2.vendor.so (via aosp_cross c_link_args),
    causing missing HTML/debug symbol errors even though freedreno tools are disabled.
    """
    freedreno_meson = root / "external/mesa/src/freedreno/meson.build"
    old_deps = (
        "dep_libarchive = dependency('libarchive', allow_fallback: true, required: false, disabler : true)\n"
        "dep_libxml2 = dependency('libxml-2.0', allow_fallback: true, required: false)"
    )
    new_deps = (
        "dep_libarchive = dependency('libarchive', allow_fallback: with_tools.contains('freedreno'), required: false, disabler : true)\n"
        "dep_libxml2 = dependency('libxml-2.0', allow_fallback: with_tools.contains('freedreno'), required: false)"
    )
    replace_optional(freedreno_meson, old_deps, new_deps, "allow_fallback: with_tools.contains('freedreno')")


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    patch_soong_abi(root)
    if os.environ.get("SKIP_SOONG_MEMORY_PATCH", "") not in ("1", "true", "yes"):
        patch_soong_memory(root)
    else:
        print("[skip] SKIP_SOONG_MEMORY_PATCH set: keeping default Soong Go memory/CPU limits")
    patch_debug_bloat(root)
    patch_webview_arches(root)
    patch_mesa_freedreno_fallback(root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
