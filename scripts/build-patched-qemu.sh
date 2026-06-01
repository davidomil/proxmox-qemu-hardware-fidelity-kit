#!/usr/bin/env bash
set -euo pipefail

WORKDIR=/work
SRC_DIR="$WORKDIR/src"
OUT_DIR="$WORKDIR/out"
PVE_QEMU_COMMIT=ed7782b2471fc8f3888c3c4c0329d4d124cf38cb
PATCH_FILE="$WORKDIR/patches/qemu-10.2.1-proxmox-expanded-ad.patch"
RTL8139_PROBE="$WORKDIR/tools/rtl8139-pci-subsystem-qtest-probe.py"
PVE_QEMU_DIR="$SRC_DIR/pve-qemu"
FINAL_VERSION=${FINAL_VERSION:-10.2.1-2+ad45}
PCI_LAYOUT_PROBE="$WORKDIR/tools/pci-layout-qtest-probe.py"
PCI_BRIDGE_PROBE="$WORKDIR/tools/pci-bridge-id-qtest-probe.py"
PVE_Q35_CONFIG="$WORKDIR/configs/pve-q35-4.0.cfg"
KEYCODEMAPDB_REV=f5772a62ec52591ff6870b7e8ef32482371f22c6

export DEBIAN_FRONTEND=noninteractive
export DEBEMAIL=builder@example.invalid
export DEBFULLNAME="Local Builder"

mkdir -p "$SRC_DIR" "$OUT_DIR"

configure_repositories() {
    apt-get update
    apt-get install -y --no-install-recommends ca-certificates curl gpg

    curl -fsSL https://enterprise.proxmox.com/debian/proxmox-archive-keyring-trixie.gpg \
        -o /usr/share/keyrings/proxmox-archive-keyring.gpg

    cat > /etc/apt/sources.list.d/debian.sources <<'EOF'
Types: deb
URIs: http://deb.debian.org/debian/
Suites: trixie trixie-updates
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://security.debian.org/debian-security/
Suites: trixie-security
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF

    cat > /etc/apt/sources.list.d/proxmox.sources <<'EOF'
Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: trixie
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF

    cat > /etc/apt/sources.list.d/ceph.sources <<'EOF'
Types: deb
URIs: http://download.proxmox.com/debian/ceph-squid
Suites: trixie
Components: no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF

    apt-get update
}

install_build_tools() {
    apt-get install -y --no-install-recommends \
        build-essential \
        curl \
        devscripts \
        dpkg-dev \
        equivs \
        git \
        lintian \
        make \
        meson \
        ninja-build
}

checkout_sources() {
    git config --global --add safe.directory "$PVE_QEMU_DIR" || true
    git config --global --add safe.directory "$PVE_QEMU_DIR/qemu" || true
    git config --global --add safe.directory "$PVE_QEMU_DIR/qemu/subprojects/keycodemapdb" || true

    if [ ! -d "$PVE_QEMU_DIR/.git" ]; then
        git clone https://git.proxmox.com/git/pve-qemu.git "$PVE_QEMU_DIR"
    fi

    git -C "$PVE_QEMU_DIR" fetch origin "$PVE_QEMU_COMMIT"
    git -C "$PVE_QEMU_DIR" checkout "$PVE_QEMU_COMMIT"
    git -C "$PVE_QEMU_DIR" reset --hard "$PVE_QEMU_COMMIT"
    git -C "$PVE_QEMU_DIR" clean -fdx
    git -C "$PVE_QEMU_DIR" submodule sync --recursive
    git -C "$PVE_QEMU_DIR" submodule update --init --recursive
    git -C "$PVE_QEMU_DIR/qemu" reset --hard
    git -C "$PVE_QEMU_DIR/qemu" clean -ffdx
    cd "$PVE_QEMU_DIR/qemu"
    for attempt in 1 2 3 4 5; do
        if meson subprojects download -j 1; then
            download_ok=1
        else
            download_ok=0
        fi
        if [ "$download_ok" = 1 ] && [ -f subprojects/keycodemapdb/README ]; then
            return
        fi
        if [ -d subprojects/keycodemapdb/.git ]; then
            git -C subprojects/keycodemapdb fetch --depth 1 origin "$KEYCODEMAPDB_REV" || true
            git -C subprojects/keycodemapdb checkout --detach "$KEYCODEMAPDB_REV" || true
        fi
        if [ "$download_ok" = 1 ] && [ -f subprojects/keycodemapdb/README ]; then
            return
        fi
        meson subprojects update --reset -j 1 keycodemapdb || true
        if [ "$download_ok" = 1 ] && [ -f subprojects/keycodemapdb/README ]; then
            return
        fi
        echo "subproject download failed on attempt $attempt; retrying" >&2
        sleep 10
    done
    meson subprojects download -j 1
    test -f subprojects/keycodemapdb/README
}

install_package_build_deps() {
    cd "$PVE_QEMU_DIR"
    mk-build-deps --install --remove --tool 'apt-get -y --no-install-recommends' debian/control
}

apply_ad_patch() {
    test -f "$PATCH_FILE"

    if git -C "$PVE_QEMU_DIR/qemu" apply --check "$PATCH_FILE"; then
        git -C "$PVE_QEMU_DIR/qemu" apply "$PATCH_FILE"
    else
        echo "Patch does not apply cleanly to QEMU submodule commit:" >&2
        git -C "$PVE_QEMU_DIR/qemu" rev-parse HEAD >&2
        echo "Review $PATCH_FILE and port failing hunks before building." >&2
        exit 42
    fi

    git -C "$PVE_QEMU_DIR/qemu" diff > "$OUT_DIR/qemu-10.2.1-proxmox-expanded-ad.patch"
}

build_package() {
    cd "$PVE_QEMU_DIR"
    dch --newversion "$FINAL_VERSION" --distribution trixie "Apply generic VM identity cleanup patch."
    DEB_BUILD_OPTIONS="parallel=$(nproc)" make
    cp -v ./*.deb ./*.buildinfo ./*.changes "$OUT_DIR"/
}

verify_artifacts() {
    local deb="$OUT_DIR/pve-qemu-kvm_${FINAL_VERSION}_amd64.deb"
    test -f "$deb"
    test -f "$PVE_Q35_CONFIG"
    dpkg-deb -I "$deb" > "$OUT_DIR/pve-qemu-kvm_${FINAL_VERSION}_control.txt"
    local unpack_dir
    unpack_dir=$(mktemp -d "$OUT_DIR/unpacked-${FINAL_VERSION}.XXXXXX")
    dpkg-deb -x "$deb" "$unpack_dir"
    "$unpack_dir/usr/bin/qemu-system-x86_64" --version \
        > "$OUT_DIR/qemu-system-x86_64-version.txt"
    python3 "$RTL8139_PROBE" --qemu "$unpack_dir/usr/bin/qemu-system-x86_64" \
        > "$OUT_DIR/rtl8139-pci-subsystem-probe-${FINAL_VERSION}.txt"
    python3 "$PCI_BRIDGE_PROBE" --qemu "$unpack_dir/usr/bin/qemu-system-x86_64" \
        > "$OUT_DIR/pci-bridge-id-qtest-probe-${FINAL_VERSION}.txt"
    python3 "$PCI_LAYOUT_PROBE" --qemu "$unpack_dir/usr/bin/qemu-system-x86_64" \
        --readconfig "$PVE_Q35_CONFIG" \
        > "$OUT_DIR/pci-layout-qtest-probe-${FINAL_VERSION}.txt"
    strings "$unpack_dir/usr/bin/qemu-system-x86_64" \
        | grep -E 'ASUS|QEMU0002|QEMUVGID|QEMU0001|QEMU123456|QEMUMPS|QEMU UFS|QEMU Virtual CPU|Common KVM|Microsoft Hv|QEMU HARDDISK|QEMU DVD-ROM|QEMU USB|QEMU CFG|bochs dispi|qemu extended regs|QEMU Guest Agent|QEMU-GA|QEMU Virtual Machine|KVM Virtual Machine' \
        > "$OUT_DIR/qemu-system-x86_64-string-check.txt" || true
}

configure_repositories
install_build_tools
checkout_sources
install_package_build_deps
apply_ad_patch
build_package
verify_artifacts
