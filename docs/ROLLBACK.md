# Rollback

Keep these commands available while testing.

## VM Config

```bash
ssh "$NODE" "qm stop $VMID --timeout 60 || true"
ssh "$NODE" "cp -a $REMOTE_DIR/backups/$VMID.conf.before-hw-fidelity /etc/pve/qemu-server/$VMID.conf"
ssh "$NODE" "qm start $VMID"
```

## q35 Template

```bash
ssh "$NODE" "cp -a $REMOTE_DIR/backups/pve-q35-4.0.cfg.before-hw-fidelity /usr/share/qemu-server/pve-q35-4.0.cfg"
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

Only do this when all KVM guests are stopped:

```bash
ssh "$NODE" "qm list"
ssh "$NODE" "modprobe -r kvm_intel kvm; modprobe kvm_intel"
ssh "$NODE" "ls /sys/module/kvm/parameters | grep cpuid_leaf0 || true"
```

In the recovered state, stock KVM had no `cpuid_leaf0_*` parameters present.

