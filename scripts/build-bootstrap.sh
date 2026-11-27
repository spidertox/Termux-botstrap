#!/usr/bin/env bash
# ==============================================================================
# Build Script: Intelli Termux Bootstrap Generator
# Supports:
#   - com.termux  (Option A: native Termux prefix with official APT compatibility
#                  + custom-compiled termux-api for com.intelli.api + x11-repo)
#   - com.intelli (Custom standalone prefix built from source via build-bootstraps.sh)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INJECT_SCRIPT="${SCRIPT_DIR}/inject-local-debs.sh"

PACKAGE_NAME="${PACKAGE_NAME:-com.termux}"
API_PACKAGE_NAME="${API_PACKAGE_NAME:-com.intelli.api}"
APP_NAME="${APP_NAME:-Intelli}"
TARGET_ARCH="${TARGET_ARCH:-aarch64}"
BOOTSTRAP_TYPE="${BOOTSTRAP_TYPE:-full}"
EXTRA_PACKAGES="${ADDITIONAL_PACKAGES:-git zsh}"
unset ADDITIONAL_PACKAGES
INCLUDE_TERMUX_API="${INCLUDE_TERMUX_API:-true}"
INCLUDE_X11_REPO="${INCLUDE_X11_REPO:-true}"
OUTPUT_DIR="${OUTPUT_DIR:-/home/builder/dist}"

TERMUX_PACKAGES_DIR="${TERMUX_PACKAGES_DIR:-/home/builder/termux-packages}"
LOCAL_DEBS_DIR="${LOCAL_DEBS_DIR:-/home/builder/intelli-local-debs}"

validate_config() {
    local pkg_regex='^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$'
    if [[ ! "${PACKAGE_NAME}" =~ ${pkg_regex} ]]; then
        echo "[!] Error: Invalid PACKAGE_NAME '${PACKAGE_NAME}'." >&2
        exit 1
    fi
    if [[ ! "${API_PACKAGE_NAME}" =~ ${pkg_regex} ]]; then
        echo "[!] Error: Invalid API_PACKAGE_NAME '${API_PACKAGE_NAME}'." >&2
        exit 1
    fi
    case "${TARGET_ARCH}" in
        aarch64|arm|i686|x86_64) ;;
        *)
            echo "[!] Error: Unsupported TARGET_ARCH '${TARGET_ARCH}'." >&2
            exit 1
            ;;
    esac
    case "${BOOTSTRAP_TYPE}" in
        full|minimal) ;;
        *)
            echo "[!] Error: Unsupported BOOTSTRAP_TYPE '${BOOTSTRAP_TYPE}' (expected full or minimal)." >&2
            exit 1
            ;;
    esac
}

prepare_termux_packages() {
    local parent_dir
    parent_dir="$(dirname "${TERMUX_PACKAGES_DIR}")"
    mkdir -p "${parent_dir}"
    # Leave any directory inside TERMUX_PACKAGES_DIR before removing/replacing it
    cd "${parent_dir}"

    if [ ! -d "${TERMUX_PACKAGES_DIR}/.git" ]; then
        echo "[*] Cloning upstream termux/termux-packages..."
        rm -rf "${TERMUX_PACKAGES_DIR}"
        git clone --depth=1 https://github.com/termux/termux-packages.git "${TERMUX_PACKAGES_DIR}"
    else
        echo "[*] Resetting existing termux-packages working tree..."
        git -C "${TERMUX_PACKAGES_DIR}" reset --hard HEAD
        git -C "${TERMUX_PACKAGES_DIR}" clean -fd
    fi
}

configure_termux_properties() {
    local props="${TERMUX_PACKAGES_DIR}/scripts/properties.sh"
    if [ ! -f "${props}" ]; then
        echo "[!] Error: ${props} not found." >&2
        exit 1
    fi

    echo "[*] Configuring properties.sh (APP=${APP_NAME}, PKG=${PACKAGE_NAME}, API_PKG=${API_PACKAGE_NAME})..."
    python3 - "${props}" "${APP_NAME}" "${PACKAGE_NAME}" "${API_PACKAGE_NAME}" <<'PYEOF'
import re, sys

props_path, app_name, pkg_name, api_pkg = sys.argv[1:5]
with open(props_path, "r", encoding="utf-8") as f:
    text = f.read()

replacements = [
    (r'^TERMUX__NAME=.*$', f'TERMUX__NAME="{app_name}"'),
    (r'^TERMUX_APP__PACKAGE_NAME=.*$', f'TERMUX_APP__PACKAGE_NAME="{pkg_name}"'),
    (r'^TERMUX_API_APP__PACKAGE_NAME=.*$', f'TERMUX_API_APP__PACKAGE_NAME="{api_pkg}"'),
]

for pattern, repl in replacements:
    text, count = re.subn(pattern, repl, text, count=1, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit(f"Failed updating pattern {pattern} (count={count})")

with open(props_path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF
}

patch_termux_api_recipe() {
    local build_sh="${TERMUX_PACKAGES_DIR}/packages/termux-api/build.sh"
    if [ ! -f "${build_sh}" ]; then
        echo "[!] Error: ${build_sh} not found." >&2
        exit 1
    fi

    if ! grep -q "termux_step_post_get_source" "${build_sh}"; then
        echo "[*] Patching packages/termux-api/build.sh for ${API_PACKAGE_NAME} and ${PACKAGE_NAME}..."
        cat >> "${build_sh}" <<'EOF'

termux_step_post_get_source() {
    local api_pkg="${TERMUX_API_APP__PACKAGE_NAME:-com.intelli.api}"
    local target_prefix="${TERMUX__PREFIX:-/data/data/com.termux/files/usr}"
    local f
    for f in termux-api.c scripts/termux-api-start.in scripts/termux-api-stop.in; do
        [ -f "$f" ] || continue
        sed -i "s|com\\.termux\\.api|${api_pkg}|g" "$f"
        sed -i "s|/data/data/com\\.termux/files/usr|${target_prefix}|g" "$f"
    done
}
EOF
    fi
}

build_add_list() {
    local skip_termux_api="${1:-false}"
    local -a pkgs=()
    local p

    if [ "${BOOTSTRAP_TYPE}" = "full" ]; then
        for p in ${EXTRA_PACKAGES}; do
            if [ "${skip_termux_api}" = "true" ] && [ "${p}" = "termux-api" ]; then
                continue
            fi
            [[ " ${pkgs[*]} " == *" ${p} "* ]] || pkgs+=("${p}")
        done
        if [ "${INCLUDE_X11_REPO}" = "true" ]; then
            [[ " ${pkgs[*]} " == *" x11-repo "* ]] || pkgs+=("x11-repo")
        fi
    fi

    if [ "${INCLUDE_TERMUX_API}" = "true" ]; then
        if [ "${skip_termux_api}" = "true" ]; then
            [[ " ${pkgs[*]} " == *" termux-am "* ]] || pkgs+=("termux-am")
        else
            [[ " ${pkgs[*]} " == *" termux-api "* ]] || pkgs+=("termux-api")
        fi
    fi

    local IFS=','
    printf '%s' "${pkgs[*]}"
}

hook_generate_bootstraps_local_debs() {
    local gen_sh="${TERMUX_PACKAGES_DIR}/scripts/generate-bootstraps.sh"
    python3 - "${gen_sh}" "${INJECT_SCRIPT}" <<'PYEOF'
import sys

gen_path, inject_path = sys.argv[1:3]
with open(gen_path, "r", encoding="utf-8") as f:
    text = f.read()

marker = '\t# Add termux bootstrap second stage files'
hook = (
    '\t# Inject custom Intelli local .deb packages (e.g. com.intelli.api termux-api)\n'
    f'\tif [ -x "{inject_path}" ]; then\n'
    f'\t\t"{inject_path}" "${{INTELLI_LOCAL_DEB_DIR:-}}" "${{BOOTSTRAP_ROOTFS}}" "${{TERMUX_PREFIX}}" "${{BOOTSTRAP_PKGDIR}}" "${{BOOTSTRAP_ANDROID10_COMPATIBLE}}"\n'
    '\tfi\n\n'
)

if inject_path not in text:
    if marker not in text:
        raise SystemExit(f"Marker not found in {gen_path}")
    text = text.replace(marker, hook + marker, 1)
    with open(gen_path, "w", encoding="utf-8") as f:
        f.write(text)
PYEOF
}

build_termux_apt_bootstrap() {
    echo "[*] Building native com.termux bootstrap via upstream APT + Intelli overrides..."
    rm -rf "${LOCAL_DEBS_DIR}" "${TERMUX_PACKAGES_DIR}/output"
    mkdir -p "${LOCAL_DEBS_DIR}" "${TERMUX_PACKAGES_DIR}/output"

    if [ "${INCLUDE_TERMUX_API}" = "true" ]; then
        echo "[*] Compiling termux-api for ${API_PACKAGE_NAME}..."
        (
            cd "${TERMUX_PACKAGES_DIR}"
            ./build-package.sh -I -C -a "${TARGET_ARCH}" termux-api
        )
        cp "${TERMUX_PACKAGES_DIR}/output"/termux-api_*_"${TARGET_ARCH}".deb "${LOCAL_DEBS_DIR}/"
        hook_generate_bootstraps_local_debs
    fi

    local add_csv
    add_csv="$(build_add_list true)"

    local -a cmd=("./scripts/generate-bootstraps.sh" "--architectures" "${TARGET_ARCH}")
    if [ -n "${add_csv}" ]; then
        cmd+=("--add" "${add_csv}")
    fi

    echo "[*] Running: ${cmd[*]}"
    (
        cd "${TERMUX_PACKAGES_DIR}"
        export INTELLI_LOCAL_DEB_DIR="${LOCAL_DEBS_DIR}"
        chmod +x "${INJECT_SCRIPT}"
        env -u ADDITIONAL_PACKAGES "${cmd[@]}"
    )
}

build_custom_prefix_bootstrap() {
    echo "[*] Building custom prefix bootstrap from source for ${PACKAGE_NAME}..."
    local build_sh="${TERMUX_PACKAGES_DIR}/scripts/build-bootstraps.sh"

    # Fix upstream variable bug where $package_arch is passed instead of $TERMUX_ARCH
    sed -i 's/add_termux_bootstrap_second_stage_files "\$package_arch"/add_termux_bootstrap_second_stage_files "\$TERMUX_ARCH"/g' "${build_sh}"

    local add_csv
    add_csv="$(build_add_list false)"

    local -a cmd=("./scripts/build-bootstraps.sh" "-f" "--architectures" "${TARGET_ARCH}")
    if [ -n "${add_csv}" ]; then
        cmd+=("--add" "${add_csv}")
    fi

    echo "[*] Running: ${cmd[*]}"
    (
        cd "${TERMUX_PACKAGES_DIR}"
        env -u ADDITIONAL_PACKAGES "${cmd[@]}"
    )
}

finalize_outputs() {
    mkdir -p "${OUTPUT_DIR}/debs"

    local raw_zip="${TERMUX_PACKAGES_DIR}/bootstrap-${TARGET_ARCH}.zip"
    if [ ! -f "${raw_zip}" ]; then
        echo "[!] Error: Expected bootstrap archive not found at ${raw_zip}" >&2
        exit 1
    fi

    local out_zip_name="bootstrap-${TARGET_ARCH}.zip"
    if [ "${PACKAGE_NAME}" != "com.termux" ]; then
        out_zip_name="bootstrap-${PACKAGE_NAME}-${TARGET_ARCH}.zip"
    fi

    cp -f "${raw_zip}" "${OUTPUT_DIR}/${out_zip_name}"

    if ls "${TERMUX_PACKAGES_DIR}/output"/*.deb >/dev/null 2>&1; then
        cp -f "${TERMUX_PACKAGES_DIR}/output"/*.deb "${OUTPUT_DIR}/debs/"
    fi

    python3 - "${OUTPUT_DIR}/${out_zip_name}" <<'PYEOF'
import sys, zipfile
zip_path = sys.argv[1]
with zipfile.ZipFile(zip_path, "r") as zf:
    names = set(zf.namelist())
if "SYMLINKS.txt" not in names:
    raise SystemExit(f"Invalid bootstrap zip {zip_path}: missing SYMLINKS.txt")
print(f"[+] Verified bootstrap zip entries: {len(names)}")
PYEOF

    (
        cd "${OUTPUT_DIR}"
        sha256sum "${out_zip_name}" > "SHA256SUMS.txt"
    )

    echo "======================================================================"
    echo " INTELLI TERMUX BOOTSTRAP BUILD COMPLETE"
    echo " Package Name   : ${PACKAGE_NAME}"
    echo " API App Target : ${API_PACKAGE_NAME} (enabled=${INCLUDE_TERMUX_API})"
    echo " X11 Repo       : ${INCLUDE_X11_REPO}"
    echo " Architecture   : ${TARGET_ARCH}"
    echo " Archive        : ${OUTPUT_DIR}/${out_zip_name} ($(du -h "${OUTPUT_DIR}/${out_zip_name}" | cut -f1))"
    echo " SHA256         : $(cat "${OUTPUT_DIR}/SHA256SUMS.txt")"
    echo "======================================================================"
}

main() {
    validate_config

    echo "======================================================================"
    echo " Starting Intelli Termux Bootstrap Build"
    echo " Package Name         : ${PACKAGE_NAME}"
    echo " Termux:API Target    : ${API_PACKAGE_NAME} (include=${INCLUDE_TERMUX_API})"
    echo " Include X11 Repo     : ${INCLUDE_X11_REPO}"
    echo " Target Architecture  : ${TARGET_ARCH}"
    echo " Bootstrap Type       : ${BOOTSTRAP_TYPE}"
    echo " Additional Packages  : ${EXTRA_PACKAGES}"
    echo " Output Directory     : ${OUTPUT_DIR}"
    echo "======================================================================"

    prepare_termux_packages
    configure_termux_properties

    if [ "${INCLUDE_TERMUX_API}" = "true" ]; then
        patch_termux_api_recipe
    fi

    if [ "${PACKAGE_NAME}" = "com.termux" ]; then
        build_termux_apt_bootstrap
    else
        build_custom_prefix_bootstrap
    fi

    finalize_outputs
}

main "$@"
