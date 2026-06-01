#!/usr/bin/env bash
set -euo pipefail

NODE=${NODE:?set NODE, for example NODE=root@pve.example}
VMID=${VMID:?set VMID, for example VMID=100}
REMOTE_DIR=${REMOTE_DIR:-/root/qemu-hardware-fidelity-kit}
FINAL_VERSION=${FINAL_VERSION:-10.2.1-2+ad45}
APPLY_Q35_CONFIG=${APPLY_Q35_CONFIG:-0}
APPLY_VM_PROFILE=${APPLY_VM_PROFILE:-0}
REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
DEB="$REPO_DIR/out/pve-qemu-kvm_${FINAL_VERSION}_amd64.deb"

require_file() {
  test -f "$1" || {
    echo "missing required file: $1" >&2
    exit 2
  }
}

require_file "$DEB"
require_file "$REPO_DIR/scripts/proxmox-q35-z370-config.py"
require_file "$REPO_DIR/scripts/proxmox-vm-strict-config.py"
require_file "$REPO_DIR/scripts/qemu-pve-qtest-wrapper.sh"
require_file "$REPO_DIR/tools/rtl8139-pci-subsystem-qtest-probe.py"
require_file "$REPO_DIR/tools/pci-bridge-id-qtest-probe.py"
require_file "$REPO_DIR/tools/pci-layout-qtest-probe.py"
require_file "$REPO_DIR/tools/ahci-qtest-probe.py"
require_file "$REPO_DIR/tools/fwcfg-acpi-qtest-dump.py"
require_file "$REPO_DIR/tools/fwcfg-signature-qtest.py"

ssh "$NODE" "mkdir -p '$REMOTE_DIR' '$REMOTE_DIR/backups' '$REMOTE_DIR/tools' '$REMOTE_DIR/scripts' '$REMOTE_DIR/rollback'"
ssh "$NODE" "cp -a /etc/pve/qemu-server/$VMID.conf '$REMOTE_DIR/backups/$VMID.conf.before-hw-fidelity-\$(date -u +%Y%m%dT%H%M%SZ)'"
ssh "$NODE" "cp -a /usr/share/qemu-server/pve-q35-4.0.cfg '$REMOTE_DIR/backups/pve-q35-4.0.cfg.before-hw-fidelity-\$(date -u +%Y%m%dT%H%M%SZ)'"

scp "$DEB" "$NODE:$REMOTE_DIR/"
scp "$REPO_DIR/scripts/proxmox-q35-z370-config.py" \
    "$REPO_DIR/scripts/proxmox-vm-strict-config.py" \
    "$REPO_DIR/scripts/qemu-pve-qtest-wrapper.sh" \
    "$NODE:$REMOTE_DIR/scripts/"
scp "$REPO_DIR/tools/rtl8139-pci-subsystem-qtest-probe.py" \
    "$REPO_DIR/tools/pci-bridge-id-qtest-probe.py" \
    "$REPO_DIR/tools/pci-layout-qtest-probe.py" \
    "$REPO_DIR/tools/ahci-qtest-probe.py" \
    "$REPO_DIR/tools/fwcfg-acpi-qtest-dump.py" \
    "$REPO_DIR/tools/fwcfg-signature-qtest.py" \
    "$NODE:$REMOTE_DIR/tools/"

ssh "$NODE" "chmod +x '$REMOTE_DIR/scripts/qemu-pve-qtest-wrapper.sh'"
ssh "$NODE" "apt-get -s install '$REMOTE_DIR/$(basename "$DEB")'"
ssh "$NODE" "apt install -y --allow-change-held-packages '$REMOTE_DIR/$(basename "$DEB")'"
ssh "$NODE" "apt-mark hold pve-qemu-kvm"

if [[ "$APPLY_Q35_CONFIG" == "1" ]]; then
  ssh "$NODE" "python3 '$REMOTE_DIR/scripts/proxmox-q35-z370-config.py'"
else
  echo "Skipping q35 template rewrite. Set APPLY_Q35_CONFIG=1 to apply it."
fi

if [[ "$APPLY_VM_PROFILE" == "1" ]]; then
  required_profile_vars=(
    GPU_PCI_ADDR
    GPU_AUDIO_PCI_ADDR
    NIC_MAC
    SATA0_VOLUME
    SATA1_VOLUME
    SATA0_SERIAL
    SATA1_SERIAL
    SMBIOS_UUID
    BOARD_SERIAL
  )
  for var in "${required_profile_vars[@]}"; do
    if [[ -z "${!var:-}" ]]; then
      echo "missing $var; set all profile identity variables before APPLY_VM_PROFILE=1" >&2
      exit 2
    fi
  done

  profile_env=("VMID=$VMID")
  for var in "${required_profile_vars[@]}" VM_SMP CPU_VENDOR CPU_BRAND CPU_MAX_MHZ CPU_CURRENT_MHZ BIOS_VENDOR BIOS_VERSION BIOS_DATE BOARD_VENDOR BOARD_PRODUCT BOARD_VERSION BOARD_ASSET BOARD_LOCATION BOARD_SKU SYSTEM_FAMILY CHASSIS_VENDOR CHASSIS_VERSION DIMM_VENDOR DIMM_PART DIMM_SPEED SATA0_SIZE SATA1_SIZE NET_BRIDGE MACHINE_TYPE STRICT_STEALTH; do
    [[ -z "${!var:-}" ]] || profile_env+=("$var=${!var}")
  done
  printf -v profile_prefix "%q " "${profile_env[@]}"
  ssh "$NODE" "${profile_prefix}python3 '$REMOTE_DIR/scripts/proxmox-vm-strict-config.py'"
else
  echo "Skipping VM profile rewrite. Set profile identity variables, then set APPLY_VM_PROFILE=1."
fi

ssh "$NODE" "dpkg-query -W pve-qemu-kvm"
ssh "$NODE" "qemu-system-x86_64 --version"
ssh "$NODE" "python3 '$REMOTE_DIR/tools/rtl8139-pci-subsystem-qtest-probe.py' --qemu /usr/bin/kvm"
ssh "$NODE" "python3 '$REMOTE_DIR/tools/pci-bridge-id-qtest-probe.py' --qemu /usr/bin/kvm"
ssh "$NODE" "python3 '$REMOTE_DIR/tools/pci-layout-qtest-probe.py' --qemu /usr/bin/kvm"
ssh "$NODE" "qm config '$VMID'"
ssh "$NODE" "qm showcmd '$VMID' --pretty"
