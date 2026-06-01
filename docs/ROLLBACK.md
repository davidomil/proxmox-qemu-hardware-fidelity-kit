# Rollback

Keep these commands available while testing.

## Select Backups

If you ran the preflight commands in [DEPLOY.md](DEPLOY.md), use the stable
backup names:

```bash
export VM_CONF_BACKUP=$REMOTE_DIR/backups/$VMID.conf.before-hw-fidelity
export Q35_BACKUP=$REMOTE_DIR/backups/pve-q35-4.0.cfg.before-hw-fidelity
```

If you rely on `scripts/install-on-node.sh` backups, pick the timestamped files
from `$REMOTE_DIR/backups/` and set the same variables to those remote paths.

## VM Config

```bash
ssh "$NODE" "qm stop $VMID --timeout 60 || true"
ssh "$NODE" "cp -a $VM_CONF_BACKUP /etc/pve/qemu-server/$VMID.conf"
ssh "$NODE" "qm start $VMID"
```

## q35 Template

```bash
ssh "$NODE" "cp -a $Q35_BACKUP /usr/share/qemu-server/pve-q35-4.0.cfg"
```

## QEMU Package

Unhold and reinstall the package version from your configured Proxmox
repositories:

```bash
ssh "$NODE" "apt-mark unhold pve-qemu-kvm"
ssh "$NODE" "apt-cache policy pve-qemu-kvm"
ssh "$NODE" "apt install pve-qemu-kvm"
ssh "$NODE" "qm stop $VMID --timeout 60 || true"
ssh "$NODE" "qm start $VMID"
```

If you staged a known-good `.deb` in `$REMOTE_DIR/rollback`, install that exact
file instead.

## OVMF Firmware

```bash
ssh "$NODE" "apt-mark unhold pve-edk2-firmware pve-edk2-firmware-ovmf"
ssh "$NODE" "apt install pve-edk2-firmware pve-edk2-firmware-ovmf"
ssh "$NODE" "qm stop $VMID --timeout 60 || true"
ssh "$NODE" "qm start $VMID"
```

## KVM Module State

Only do this if you tested the experimental KVM patch, and only when all KVM
guests are stopped:

```bash
ssh "$NODE" "qm list"
ssh "$NODE" "modprobe -r kvm_intel kvm; modprobe kvm_intel"
ssh "$NODE" "ls /sys/module/kvm/parameters | grep cpuid_leaf0 || true"
```

Stock KVM should not expose the experimental `cpuid_leaf0_*` module parameters.
