#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
build_dir="${project_root}/build"

cmake -S "${project_root}" -B "${build_dir}" -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_INSTALL_PREFIX=/usr >/dev/null
GOOSEBERRY_BUILD_DIR="${build_dir}" "${project_root}/verify.sh"
# Shuffle's install key, where it is set up, installs with no password: the
# build is laid out here with this account's own rights, and a root-owned helper
# takes the files as a stream and puts only Gooseberry's own in place.
install_key=/usr/local/libexec/shuffle/install-step
if [[ -x "${install_key}" ]] \
        && sudo -n -l "${install_key}" gooseberry install >/dev/null 2>&1; then
    stage="$(mktemp -d "${TMPDIR:-/tmp}/gooseberry-stage.XXXXXX")"
    trap 'rm -rf -- "${stage}"' EXIT
    # An earlier install with sudo left this list owned by root.
    rm -f -- "${build_dir}/install_manifest.txt"
    DESTDIR="${stage}" cmake --install "${build_dir}" >/dev/null
    if tar -C "${stage}" -cf - . | sudo -n "${install_key}" gooseberry install; then
        # The list then names where each file landed, as an install with sudo does.
        sed -i "s|^${stage}||" "${build_dir}/install_manifest.txt"
    else
        # An install key set up before one of these files existed, such as
        # Notes' tool file, refuses the whole set and places nothing.
        echo "The install key does not take every file of this build; installing with sudo." >&2
        rm -f -- "${build_dir}/install_manifest.txt"
        sudo cmake --install "${build_dir}"
    fi
else
    sudo cmake --install "${build_dir}"
fi
# Plasma's list of applications gains Gooseberry, which is also what lets the
# desktop tell Gooseberry which window is in front.
kbuildsycoca6 >/dev/null 2>&1 || true

# A Gooseberry already running in this session keeps the build it started
# with, so it is restarted on the new one, ready and showing nothing. Notes are
# kept as they are written, so nothing typed is lost.
if pgrep -u "$(id -u)" -x gooseberry >/dev/null 2>&1; then
    pkill -u "$(id -u)" -x gooseberry || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -u "$(id -u)" -x gooseberry >/dev/null 2>&1 || break
        sleep 0.3
    done
    if [[ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]]; then
        setsid -f gooseberry --background >/dev/null 2>&1 < /dev/null || true
        echo "Gooseberry restarted on the new build."
    fi
fi

echo "Gooseberry installed. Find it in the launcher; it starts by itself from the next login."
