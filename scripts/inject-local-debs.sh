#!/usr/bin/env bash
# Injects prebuilt local .deb packages (such as custom-targeted termux-api) into an
# unpacked Termux bootstrap rootfs before second-stage setup and SYMLINKS.txt packing.
set -euo pipefail

LOCAL_DEB_DIR="${1:-${INTELLI_LOCAL_DEB_DIR:-}}"
BOOTSTRAP_ROOTFS="${2:?Missing BOOTSTRAP_ROOTFS argument}"
TERMUX_PREFIX="${3:?Missing TERMUX_PREFIX argument}"
BOOTSTRAP_PKGDIR="${4:?Missing BOOTSTRAP_PKGDIR argument}"
ANDROID10_COMPAT="${5:-false}"

if [ -z "${LOCAL_DEB_DIR}" ] || [ ! -d "${LOCAL_DEB_DIR}" ]; then
    exit 0
fi

extract_tar_member() {
    local prefix="$1"
    if [ -f "./${prefix}.tar.xz" ]; then
        printf '%s.tar.xz' "$prefix"
    elif [ -f "./${prefix}.tar.gz" ]; then
        printf '%s.tar.gz' "$prefix"
    elif [ -f "./${prefix}.tar.zst" ]; then
        printf '%s.tar.zst' "$prefix"
    else
        return 1
    fi
}

for local_deb in "${LOCAL_DEB_DIR}"/*.deb; do
    [ -f "$local_deb" ] || continue

    local_pkg="$(dpkg-deb -f "$local_deb" Package)"
    local_tmpdir="${BOOTSTRAP_PKGDIR}/${local_pkg}"
    rm -rf "$local_tmpdir"
    mkdir -p "$local_tmpdir"

    echo "[*] Injecting local package '${local_pkg}' from $(basename "$local_deb")..."
    (
        cd "$local_tmpdir"
        ar x "$local_deb"

        data_archive="$(extract_tar_member data)" || {
            echo "[!] Error: No data archive found in '${local_deb}'." >&2
            exit 1
        }
        control_archive="$(extract_tar_member control)" || {
            echo "[!] Error: No control archive found in '${local_deb}'." >&2
            exit 1
        }

        tar xf "$data_archive" -C "$BOOTSTRAP_ROOTFS"

        if [ "${ANDROID10_COMPAT}" != "true" ]; then
            tar tf "$data_archive" \
                | sed -E -e 's@^\./@/@' -e 's@^/$@/.@' -e 's@^([^./])@/\1@' \
                > "${BOOTSTRAP_ROOTFS}/${TERMUX_PREFIX}/var/lib/dpkg/info/${local_pkg}.list"

            tar xf "$data_archive"
            if [ -d data ]; then
                find data -type f -print0 \
                    | xargs -0 -r md5sum \
                    | sed 's@^\.$@@g' \
                    > "${BOOTSTRAP_ROOTFS}/${TERMUX_PREFIX}/var/lib/dpkg/info/${local_pkg}.md5sums"
            fi

            tar xf "$control_archive"
            {
                cat control
                echo "Status: install ok installed"
                echo
            } >> "${BOOTSTRAP_ROOTFS}/${TERMUX_PREFIX}/var/lib/dpkg/status"

            for meta_file in conffiles postinst postrm preinst prerm triggers shlibs; do
                if [ -f "${PWD}/${meta_file}" ]; then
                    cp "$meta_file" "${BOOTSTRAP_ROOTFS}/${TERMUX_PREFIX}/var/lib/dpkg/info/${local_pkg}.${meta_file}"
                fi
            done
        fi
    )
done
