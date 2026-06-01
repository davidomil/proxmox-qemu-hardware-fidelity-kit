#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

WORK=/work/src/pve-edk2-firmware
OUT=/work/out/edk2-ad1
PVE_EDK2_COMMIT=${PVE_EDK2_COMMIT:-224fdd7df4e9aedea8b6821eb44545cf9c247584}

mkdir -p /work/src "$OUT"

apt-get update
apt-get install -y --no-install-recommends \
  bc \
  build-essential \
  ca-certificates \
  debhelper \
  dosfstools \
  devscripts \
  dpkg-dev \
  gcc-aarch64-linux-gnu \
  gcc-riscv64-linux-gnu \
  git \
  iasl \
  mtools \
  nasm \
  python3-pexpect \
  python3-virt-firmware \
  qemu-system-arm \
  qemu-system-x86 \
  qemu-utils \
  uuid-dev \
  xorriso

git config --global --add safe.directory "$WORK"
if [ ! -d "$WORK/.git" ]; then
  git clone https://git.proxmox.com/git/pve-edk2-firmware.git "$WORK"
fi
git -C "$WORK" fetch origin "$PVE_EDK2_COMMIT"
git -C "$WORK" checkout "$PVE_EDK2_COMMIT"
git -C "$WORK" reset --hard "$PVE_EDK2_COMMIT"
git -C "$WORK" clean -fdx
cd "$WORK"
git apply --check /work/patches/pve-edk2-firmware-4.2025.05-ad1.patch
git apply /work/patches/pve-edk2-firmware-4.2025.05-ad1.patch
PACKAGE_VERSION=$(dpkg-parsechangelog --show-field Version)
UPSTREAM_VERSION=${PACKAGE_VERSION%%-*}
BUILD_DIR="pve-edk2-firmware-$UPSTREAM_VERSION"

dpkg-checkbuilddeps
make submodule
make "$BUILD_DIR"
cd "$BUILD_DIR"
dpkg-checkbuilddeps
DEB_BUILD_OPTIONS=nocheck dpkg-buildpackage -b -us -uc

mkdir -p "$OUT"
shopt -s nullglob
debs=( "$WORK"/pve-edk2-firmware*_"$PACKAGE_VERSION"_*.deb )
((${#debs[@]}))
cp -av "${debs[@]}" "$OUT/"
sha256sum "$OUT"/*.deb
