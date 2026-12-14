# LineageOS 24.0 Mainline for Lenovo K6 Note (`karatep_mainline`)

Bring-up manifest, helper scripts, and GitHub Actions CI workflows for **Lenovo K6 Note (`karatep` / `K53a48`)** targeting **LineageOS 24.0** with the mainline Linux kernel (`msm89x7/7.1.3`) and `lk2nd`.

## Source Repositories (`local_manifests/karatep_mainline.xml`)

| Path | Repository | Branch |
|------|------------|--------|
| `device/lenovo/karatep_mainline` | `mohamed4k-1/android_device_lenovo_karatep_mainline` | `lineage-24.0` |
| `external/lk2nd` | `mohamed4k-1/android_external_lk2nd` | `lineage-24.0` |
| `kernel/mainline/msm89x7-mainline` | `mohamed4k-1/linux` | `msm89x7/7.1.3` |
| `device/mainline/common`, `device/mainline/qcom-common`, HALs, `configs` | `me-cafebabe-aosp-mainline/*` | `lineage-24.0` (and upstream branches from `mainline-local_manifests`) |

## GitHub Actions Workflows

1. `build-lk2nd.yml` — builds standalone `lk2nd-msm8952.img` including `msm8937-lenovo-karatep.dtb`.
2. `build-kernel.yml` — standalone LLVM Linux kernel + DTB + module check (`msm8937-lenovo-karatep.dtb` and `panel-lenovo-karatep-*.ko`).
3. `build-lineage-24.0.yml` — full LineageOS 24.0 ROM/partition build (`bootimage`, `recoveryimage`, `vendorimage`, `systemimage`, `bacon`) tuned for `146 GiB` GitHub runners (pre-sync `<remove-project>` pruning + post-sync unused Clang/Rust/emulator pruning, `-g0` across C/C++/ART/Rust, `8G` zstd zram + `2G` base + `10G` temporary Soong swap, and `use_ccache: auto` disabling ccache on `systemimage`/`bacon`).
4. `package-twrp-zip.yml` — packages `boot.img`, `vendor.raw.gz` (`preload`), and `system.raw.gz` (`system`) into `lineageos-24.0-karatep_mainline.zip`.

## Notes

- Target partition layout is physical non-dynamic GPT (`system` 3.5 GiB, `preload` -> `/vendor` 400 MiB EROFS, `oem` -> `/metadata` 64 MiB).
- Add your base64-encoded `vendor/lineage-priv/keys/` `.tar.gz` as repository secret `SIGNING_KEYS_B64` to sign full ROM builds with private keys.
