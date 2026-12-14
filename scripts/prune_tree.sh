#!/usr/bin/env bash
set -euo pipefail

ROM_DIR="${1:?Usage: prune_tree.sh <rom_dir>}"
cd "$ROM_DIR"

echo "==> Pruning unused directories and superseded toolchains..."
rm -rf prebuilts/clang/host/darwin-x86 \
       prebuilts/gcc/darwin-x86 prebuilts/gdb/darwin-x86 prebuilts/python/darwin-x86 \
       prebuilts/rust-toolchain/darwin \
       prebuilts/android-emulator/darwin-x86_64 \
       prebuilts/android-emulator/linux-x86_64 \
       prebuilts/abi-dumps/vndk/*/ \
       device/google/cuttlefish_prebuilts/kernel \
       pdk

rm -rf hardware/qcom-caf/msm8953 hardware/qcom-caf/msm8996 hardware/qcom-caf/msm8998 \
       hardware/qcom-caf/sdm660 hardware/qcom-caf/sdm845 hardware/qcom-caf/sm8150 \
       hardware/qcom-caf/sm8250 hardware/qcom-caf/sm8350 hardware/qcom-caf/sm8450 \
       hardware/qcom-caf/sm8450-6.6 hardware/qcom-caf/sm8550 hardware/qcom-caf/sm8650 \
       hardware/qcom-caf/sm8750 hardware/qcom-caf/sm8850

if [[ -f vendor/lineage/tools/get_clang_version.py ]]; then
    ACTIVE_CLANG="$(python3 vendor/lineage/tools/get_clang_version.py 2>/dev/null || true)"
    BINDGEN_CLANG=""
    if [[ -f build/soong/rust/bindgen.go ]]; then
        BINDGEN_CLANG="$(sed -nE 's/^[[:space:]]*bindgenClangVersion[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' build/soong/rust/bindgen.go 2>/dev/null | head -n1 || true)"
    fi
    if [[ -n "$ACTIVE_CLANG" ]] && [[ -d "prebuilts/clang/host/linux-x86/$ACTIVE_CLANG" ]]; then
        echo "==> Pruning unused host Clang toolchains (keeping ${ACTIVE_CLANG}, ${BINDGEN_CLANG:-none}, clang-stable, libncurses.so.5)..."
        for d in prebuilts/clang/host/linux-x86/clang-*; do
            [[ -d "$d" ]] || continue
            base="$(basename "$d")"
            case "$base" in
                "$ACTIVE_CLANG"|"${BINDGEN_CLANG:-__none__}"|clang-stable) ;;
                clang-3289846)
                    find "$d" -mindepth 1 -maxdepth 1 ! -name lib64 -exec rm -rf {} +
                    if [[ -d "$d/lib64" ]]; then
                        find "$d/lib64" -mindepth 1 ! -name libncurses.so.5 -exec rm -rf {} +
                    fi
                    ;;
                clang-r547379|clang-r563880c|clang-r584948b)
                    # Preserve empty directories referenced by trusty_dirgroup_prebuilts_clang_host_linux-x86
                    find "$d" -mindepth 1 -delete
                    ;;
                *)
                    rm -rf "$d"
                    ;;
            esac
        done
    fi
fi

if [[ -f build/soong/rust/config/global.go ]]; then
    ACTIVE_RUST="$(sed -nE 's/^[[:space:]]*RustDefaultVersion[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' build/soong/rust/config/global.go 2>/dev/null | head -n1 || true)"
    if [[ -n "$ACTIVE_RUST" ]]; then
        for tc_root in prebuilts/rust-toolchain/linux-x86 prebuilts/rust-toolchain/linux-musl-x86; do
            [[ -d "$tc_root/$ACTIVE_RUST" ]] || continue
            echo "==> Pruning unused Rust toolchains in ${tc_root} (keeping ${ACTIVE_RUST})..."
            for vd in "$tc_root"/1.*; do
                [[ -d "$vd" ]] || continue
                if [[ "$(basename "$vd")" != "$ACTIVE_RUST" ]]; then
                    rm -rf "$vd"
                fi
            done
        done
    fi
fi

echo "==> Top workspace directories after pruning:"
du -h --max-depth=2 . 2>/dev/null | sort -hr | head -n 15 || true
df -h .
