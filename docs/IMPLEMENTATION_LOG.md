# Sanitized Implementation Log

This is the public, reproducible chronology of the work. Raw logs from the
original node and guest are intentionally excluded because they contained local
paths, private addresses, hostnames, usernames, MAC addresses, UUIDs, disk IDs,
and VM-specific identifiers.

## 1. Baseline The Environment

Relevant commands:

```bash
ssh "$NODE" "pveversion -v"
ssh "$NODE" "dpkg-query -W pve-qemu-kvm qemu-server pve-edk2-firmware pve-edk2-firmware-ovmf pve-manager"
ssh "$NODE" "qemu-system-x86_64 --version"
ssh "$NODE" "qm status $VMID"
ssh "$NODE" "qm config $VMID"
ssh "$NODE" "qm showcmd $VMID --pretty"
```

The verified setup used Proxmox VE 9.1.1, `pve-qemu-kvm` 10.2.1, q35, OVMF,
GPU passthrough, SATA disks, and an `rtl8139` NIC. These values are a porting
baseline, not a compatibility guarantee.

## 2. Build A Patched QEMU Package

Relevant commands:

```bash
./scripts/run-build-container.sh
bash /work/scripts/build-patched-qemu.sh
```

The build container cloned Proxmox `pve-qemu`, checked out the pinned package
commit, applied `patches/qemu-10.2.1-proxmox-expanded-ad.patch`, built
`pve-qemu-kvm_10.2.1-2+ad45_amd64.deb`, and copied build artifacts to `out/`.

## 3. Verify The Built Package Before Installing

Relevant commands:

```bash
python3 tools/rtl8139-pci-subsystem-qtest-probe.py --qemu /path/to/kvm
python3 tools/pci-bridge-id-qtest-probe.py --qemu /path/to/kvm
python3 tools/pci-layout-qtest-probe.py --qemu /path/to/kvm
python3 tools/ahci-qtest-probe.py --qemu /path/to/kvm
```

The probes checked the patched QEMU binary for the expected PCI, bridge, layout,
and AHCI identity behavior before deployment.

## 4. Install QEMU On The Node

Relevant commands:

```bash
./scripts/install-on-node.sh
ssh "$NODE" "apt install -y --allow-change-held-packages $REMOTE_DIR/pve-qemu-kvm_10.2.1-2+ad45_amd64.deb"
ssh "$NODE" "apt-mark hold pve-qemu-kvm"
```

The node-side install backed up the VM config and q35 template, installed the
rebuilt package, held `pve-qemu-kvm`, and reran qtest probes against
`/usr/bin/kvm`.

## 5. Patch And Install OVMF Firmware

Relevant commands:

```bash
./scripts/run-edk2-build-container.sh
ssh "$NODE" "apt install -y $REMOTE_DIR/edk2-ad1/pve-edk2-firmware_4.2025.05-2+ad1_all.deb $REMOTE_DIR/edk2-ad1/pve-edk2-firmware-ovmf_4.2025.05-2+ad1_all.deb"
ssh "$NODE" "apt-mark hold pve-edk2-firmware pve-edk2-firmware-ovmf"
```

The firmware patch changes the OVMF vendor string used by Windows BIOS
inventory paths. A full guest power cycle was required for clean validation.

## 6. Apply The q35 Template And VM Profile

Relevant commands:

```bash
ssh "$NODE" "python3 $REMOTE_DIR/scripts/proxmox-q35-z370-config.py"
ssh "$NODE" "VMID=$VMID ... python3 $REMOTE_DIR/scripts/proxmox-vm-strict-config.py"
```

The q35 helper rewrote the Proxmox q35 template. The VM profile helper shaped
CPU flags, machine type, GPU passthrough, SATA disks, NIC, SMBIOS data, and
disabled VM features that were not needed for this guest.

## 7. Validate From Inside Windows

Relevant commands:

```bash
scp windows/*.ps1 "$WIN:C:/Users/$WINUSER/Tools/"
ssh "$WIN" "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\$WINUSER\Tools\windows-al-khaser-surface-inventory.ps1 -OutputDir C:\Users\$WINUSER\Tools\hardware-fidelity-inventory\manual"
ssh "$WIN" "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\$WINUSER\Tools\run-pafish-repeat.ps1 -OutputDir C:\Users\$WINUSER\Tools\hardware-fidelity-inventory\pafish-repeat -Runs 5"
```

The Windows inventory and Pafish wrappers were used as regression checks for
guest-visible strings, device identity residue, firmware inventory, timing, and
interactive-session artifacts.

## 8. Recovery And Rejected Experiments

Rejected changes from the verified work:

```text
Windows High Performance power plan
full-host synthetic CPU contention during validation
experimental KVM module timing patch as the default runtime state
```

The final recovered state used the patched QEMU package, optional patched OVMF,
stock KVM modules, the strict GPU-passthrough profile, and Windows Balanced
power plan.

## 9. Public Release Sanitization

Before publishing, the public repository was rebuilt as a clean tree with no
private Git history. Raw evidence logs were removed and replaced by this
sanitized log. The release gate scans for local paths, private IP ranges,
hostnames, usernames, MAC addresses, UUIDs, and VM-specific identifiers.
