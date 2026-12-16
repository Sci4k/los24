#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROM_DIR="${1:?Usage: build.sh <rom_dir>}"
PRECHECK_TARGETS="${PRECHECK_TARGETS:-}"
DEVICE_CODENAME="${DEVICE_CODENAME:-karatep_mainline}"
BUILD_TARGET="${BUILD_TARGET:-bacon}"
BUILD_TYPE="${BUILD_TYPE:-userdebug}"
WITH_DEXPREOPT_FLAG="${WITH_DEXPREOPT_FLAG:-false}"

cd "$ROM_DIR"

if [[ ! -f .build-manifest-snapshot.xml ]]; then
    echo "==> Capturing pinned manifest snapshot before pruning .repo..."
    if [[ -f .repo/repo/repo ]]; then
        python3 .repo/repo/repo manifest -o .build-manifest-snapshot.xml -r
    else
        repo manifest -o .build-manifest-snapshot.xml -r
    fi
fi

if [[ -d .repo/projects || -d .repo/project-objects || -d .repo/manifests ]]; then
    rm -rf .repo
    mkdir -p .repo/repo
    cat > .repo/repo/repo << 'PY'
#!/usr/bin/env python3
from pathlib import Path
print((Path(__file__).resolve().parents[2] / ".build-manifest-snapshot.xml").read_text(), end="")
PY
    chmod +x .repo/repo/repo
fi

bash "${SCRIPT_DIR}/prune_tree.sh" "$ROM_DIR"

export BUILD_USERNAME="${BUILD_USERNAME:-mohamed4k-1}"
export BUILD_HOSTNAME="github-actions"
RAW_USE_CCACHE="${USE_CCACHE:-auto}"
if [[ "$RAW_USE_CCACHE" == "auto" ]]; then
    if [[ " ${BUILD_TARGET} ${PRECHECK_TARGETS} " == *" systemimage"* ]] || [[ " ${BUILD_TARGET} ${PRECHECK_TARGETS} " == *" bacon"* ]]; then
        export USE_CCACHE=0
    else
        export USE_CCACHE=1
    fi
elif [[ "$RAW_USE_CCACHE" == "true" ]] || [[ "$RAW_USE_CCACHE" == "1" ]]; then
    export USE_CCACHE=1
else
    export USE_CCACHE=0
fi
export CCACHE_EXEC="${CCACHE_EXEC:-$(command -v ccache || true)}"
export CCACHE_DIR="${CCACHE_DIR:-/home/runner/.ccache}"
export CCACHE_COMPILERCHECK=content
export CCACHE_SLOPPINESS=time_macros,include_file_mtime,file_macro
export CCACHE_NOHASHDIR=1
export CLANG_DEFAULT_DEBUG_LEVEL=debug_level_0
export SKIP_ABI_CHECKS=true

if [[ "$USE_CCACHE" == "1" ]] && [[ -n "$CCACHE_EXEC" ]]; then
    mkdir -p "$CCACHE_DIR"
    "$CCACHE_EXEC" -M "${CCACHE_MAXSIZE:-3.0G}" >/dev/null
    "$CCACHE_EXEC" -o compression=true -o compression_level=6 >/dev/null
    "$CCACHE_EXEC" -s || true
else
    echo "==> ccache disabled (USE_CCACHE=${USE_CCACHE}) to reserve /dev/root disk headroom."
fi

if [[ "$WITH_DEXPREOPT_FLAG" == "false" ]]; then
    export WITH_DEXPREOPT=false
fi

NPROC="$(nproc --all)"
if [[ -z "${JOBS:-}" ]]; then
    if [[ "$NPROC" -gt 2 ]]; then
        JOBS="$((NPROC - 1))"
    else
        JOBS="${NPROC}"
    fi
fi
export SOONG_NINJA="${SOONG_NINJA:-ninja}"
export NINJA_HIGHMEM_NUM_JOBS="${NINJA_HIGHMEM_NUM_JOBS:-1}"
export _JAVA_OPTIONS="${_JAVA_OPTIONS:--Xmx2g}"
export GOGC="${GOGC:-40}"
export GOMEMLIMIT="${GOMEMLIMIT:-24GiB}"
export GOMAXPROCS="${GOMAXPROCS:-2}"
echo "==> Building with -j${JOBS} (nproc=${NPROC}), SOONG_NINJA=${SOONG_NINJA}, NINJA_HIGHMEM_NUM_JOBS=${NINJA_HIGHMEM_NUM_JOBS}, _JAVA_OPTIONS=${_JAVA_OPTIONS}, GOGC=${GOGC}, GOMEMLIMIT=${GOMEMLIMIT}, GOMAXPROCS=${GOMAXPROCS}"
free -h || true

set +u
source build/envsetup.sh
source vendor/lineage/vars/aosp_target_release
lunch "lineage_${DEVICE_CODENAME}-${aosp_target_release}-${BUILD_TYPE}"

protect_runner_worker() {
    local pid
    for pid in $(pgrep -f 'Runner\.(Worker|Listener)' 2>/dev/null || true); do
        sudo renice -n -10 -p "$pid" >/dev/null 2>&1 || true
        sudo ionice -c 2 -n 0 -p "$pid" >/dev/null 2>&1 || true
        printf '%s\n' -900 | sudo tee "/proc/${pid}/oom_score_adj" >/dev/null 2>&1 || true
    done
}

run_mka() {
    protect_runner_worker
    (
        while true; do
            sleep 45
            echo "[heartbeat $(date -u +%H:%M:%SZ)] $(free -h | awk '/Mem:|Swap:/{printf "%s %s/%s ", $1,$3,$2}')| DiskAvail $(df -BG --output=avail . | tail -1 | tr -d ' ')"
        done
    ) &
    local hb_pid=$!
    trap "kill ${hb_pid} 2>/dev/null || true" RETURN
    local rc=0
    if {
        renice -n "${BUILD_NICE:-15}" -p "$BASHPID" >/dev/null 2>&1 || true
        ionice -c "${BUILD_IONICE_CLASS:-3}" -p "$BASHPID" >/dev/null 2>&1 || true
        mka -j"${JOBS}" "$@"
    } 2>&1 | python3 -u "${SCRIPT_DIR}/filter_mka_log.py"; then
        rc=0
    else
        rc=$?
    fi
    kill "${hb_pid}" 2>/dev/null || true
    wait "${hb_pid}" 2>/dev/null || true
    return "${rc}"
}

report_disk_summary() {
    local rc=$?
    echo "==> End-of-build disk summary (exit=${rc}):"
    df -h . || true
    if [[ -d out ]]; then
        du -h --max-depth=2 out 2>/dev/null | sort -hr | head -n 15 || true
    fi
    return "${rc}"
}
trap report_disk_summary EXIT

if [[ -f /swapfile_soong ]]; then
    echo "==> Generating Soong/Kati Ninja files before reclaiming /swapfile_soong..."
    run_mka --skip-ninja
    sudo swapoff /swapfile_soong
    sudo rm -f /swapfile_soong
    echo "==> Reclaimed /swapfile_soong (maximizing disk headroom for Ninja/packaging):"
    export GOGC=25
    export GOMEMLIMIT=10GiB
    export GOMAXPROCS=2
    free -h || true
    df -h .
fi

if [[ -n "$PRECHECK_TARGETS" ]]; then
    echo "==> Building precheck targets first: ${PRECHECK_TARGETS} with -j${JOBS}"
    run_mka ${PRECHECK_TARGETS}
fi

echo "==> Building target: ${BUILD_TARGET} with -j${JOBS}"
run_mka ${BUILD_TARGET}

if [[ " ${BUILD_TARGET} " == *" vendorimage"* ]]; then
    echo "==> Verifying vendor VINTF manifest via checkvintf..."
    run_mka checkvintf
    "${ANDROID_HOST_OUT}/bin/checkvintf" --check-one \
        --dirmap "/vendor:${ANDROID_PRODUCT_OUT}/vendor" \
        --property ro.boot.product.vendor.sku=
fi

if [[ "$USE_CCACHE" == "1" ]] && [[ -n "$CCACHE_EXEC" ]]; then
    echo "==> Final ccache stats:"
    "$CCACHE_EXEC" -s || true
fi
