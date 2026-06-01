#!/usr/bin/env bash
set -euo pipefail

extra=()
for arg in "$@"; do
    if [[ "$arg" == "q35" ]]; then
        extra=(-readconfig /usr/share/qemu-server/pve-q35-4.0.cfg)
        break
    fi
done

exec /usr/bin/qemu-system-x86_64 "$@" "${extra[@]}"
