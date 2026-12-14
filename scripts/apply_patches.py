#!/usr/bin/env python3
"""Apply LineageOS 24.0 Soong ABI-check bypass and memory limit patches for CI runners."""

from pathlib import Path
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
    """Bound Go heap growth and worker threads in soong_build for 16 GiB CI runners."""
    soong_go = root / "build/soong/ui/build/soong.go"
    old_env = '\t\t\tninjaEnv.Set("TOP", os.Getenv("TOP"))'
    new_env = (
        '\t\t\tninjaEnv.Set("TOP", os.Getenv("TOP"))\n'
        '\t\t\tninjaEnv.Set("GOGC", "25")\n'
        '\t\t\tninjaEnv.Set("GOMEMLIMIT", "12GiB")\n'
        '\t\t\tninjaEnv.Set("GOMAXPROCS", "2")'
    )
    replace_optional(soong_go, old_env, new_env, 'ninjaEnv.Set("GOGC"')


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    patch_soong_abi(root)
    patch_soong_memory(root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
