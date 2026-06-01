# Deploy

These steps install the rebuilt package on a Proxmox node and optionally apply
the q35 template and VM profile.

Set variables:

```bash
export NODE=root@pve.example
export VMID=100
export REMOTE_DIR=/root/qemu-hardware-fidelity-kit
export FINAL_VERSION=10.2.1-2+ad45
```

`pve.example` is a documentation hostname. Replace it with your Proxmox node
hostname or address before running the commands.

## Preflight And Backups

```bash
ssh "$NODE" "pveversion -v"
ssh "$NODE" "dpkg-query -W pve-qemu-kvm qemu-server pve-edk2-firmware pve-edk2-firmware-ovmf pve-manager"
ssh "$NODE" "qm status $VMID"
ssh "$NODE" "qm config $VMID"
ssh "$NODE" "mkdir -p $REMOTE_DIR/backups"
ssh "$NODE" "cp -a /etc/pve/qemu-server/$VMID.conf $REMOTE_DIR/backups/$VMID.conf.before-hw-fidelity"
ssh "$NODE" "cp -a /usr/share/qemu-server/pve-q35-4.0.cfg $REMOTE_DIR/backups/pve-q35-4.0.cfg.before-hw-fidelity"
```

These stable backup names are the defaults used by
[ROLLBACK.md](ROLLBACK.md). `scripts/install-on-node.sh` also creates
timestamped backups in the same directory before it changes the node.

## Install QEMU Package

Build first, then:

```bash
./scripts/install-on-node.sh
```

By default this installs `pve-qemu-kvm` and holds the package, but does not
rewrite the q35 template or VM config. The script stages the qtest tools on the
node, dry-runs the package install, installs the rebuilt `.deb`, holds
`pve-qemu-kvm`, and reruns the shipped PCI qtest probes against `/usr/bin/kvm`.

To also apply the q35 template rewrite:

```bash
APPLY_Q35_CONFIG=1 ./scripts/install-on-node.sh
```

To also apply the included VM profile template after you have edited it for
your system:

```bash
APPLY_Q35_CONFIG=1 APPLY_VM_PROFILE=1 ./scripts/install-on-node.sh
```

Power-cycle the guest so the VM process uses the newly installed QEMU:

```bash
ssh "$NODE" "qm shutdown $VMID --timeout 180 || qm stop $VMID --timeout 60"
ssh "$NODE" "qm start $VMID"
ssh "$NODE" "qm status $VMID"
```

## Install OVMF Firmware Packages

If you built the firmware package:

```bash
ssh "$NODE" "mkdir -p $REMOTE_DIR/edk2-ad1"
scp out/edk2-ad1/pve-edk2-firmware*_4.2025.05-2+ad1_*.deb "$NODE:$REMOTE_DIR/edk2-ad1/"
ssh "$NODE" "apt install -y $REMOTE_DIR/edk2-ad1/pve-edk2-firmware_4.2025.05-2+ad1_all.deb $REMOTE_DIR/edk2-ad1/pve-edk2-firmware-ovmf_4.2025.05-2+ad1_all.deb"
ssh "$NODE" "apt-mark hold pve-edk2-firmware pve-edk2-firmware-ovmf"
```

Then cold-start the VM. Do not rely on a warm reboot to refresh every Windows
hardware registry path.
