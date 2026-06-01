#!/usr/bin/env bash
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

docker run --rm \
    --name pve-qemu-hw-fidelity-build \
    --workdir /work \
    --mount "type=bind,src=$REPO_DIR,dst=/work" \
    debian:trixie \
    bash /work/scripts/build-patched-qemu.sh
