#!/usr/bin/env bash
set -euo pipefail

FINAL_VERSION=${FINAL_VERSION:-10.2.1-2+ad45}
DEB="/work/out/pve-qemu-kvm_${FINAL_VERSION}_amd64.deb"

test -f "$DEB"
test -f /work/configs/pve-q35-4.0.cfg
test -f /work/tools/rtl8139-pci-subsystem-qtest-probe.py
test -f /work/tools/pci-bridge-id-qtest-probe.py
test -f /work/tools/pci-layout-qtest-probe.py

export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends ca-certificates curl gpg python3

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
apt-get install -y --no-install-recommends "$DEB"

qemu-system-x86_64 --version | tee "/work/out/qemu-system-x86_64-version-${FINAL_VERSION}.txt"
python3 /work/tools/rtl8139-pci-subsystem-qtest-probe.py --qemu /usr/bin/qemu-system-x86_64 \
    | tee "/work/out/rtl8139-pci-subsystem-probe-${FINAL_VERSION}.txt"
python3 /work/tools/pci-bridge-id-qtest-probe.py --qemu /usr/bin/qemu-system-x86_64 \
    | tee "/work/out/pci-bridge-id-qtest-probe-${FINAL_VERSION}.txt"
python3 /work/tools/pci-layout-qtest-probe.py --qemu /usr/bin/qemu-system-x86_64 \
    --readconfig /work/configs/pve-q35-4.0.cfg \
    | tee "/work/out/pci-layout-qtest-probe-${FINAL_VERSION}.txt"
