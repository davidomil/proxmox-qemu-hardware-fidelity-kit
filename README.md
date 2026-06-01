# Proxmox QEMU Hardware-Fidelity Kit

This repository contains the files needed to build, install, configure, and
validate a patched Proxmox QEMU setup on a Proxmox VE node.

The goal is to reduce obvious guest-visible QEMU/Proxmox virtual-machine
markers in a Windows VM by rebuilding Proxmox's QEMU package, optionally
rebuilding Proxmox OVMF firmware, shaping the VM hardware profile, and running
repeatable detector/inventory checks.

This is not a guarantee that a proprietary detector will classify the VM as
physical hardware. Treat Pafish and the included Windows inventory scripts as
coverage tools, not as a complete decision engine.

## Verified Baseline

These files target this tested package family:

```text
Proxmox VE:          9.1.1
pve-qemu-kvm:        10.2.1-2+ad45
QEMU runtime:        10.2.1
qemu-server:         9.0.30
pve-edk2-firmware:   4.2025.05-2+ad1
Kernel package:      proxmox-kernel-6.17 6.17.2-1
Machine type:        pc-q35-10.1+pve0
Guest profile:       Windows VM with GPU passthrough, SATA disks, rtl8139 NIC
```

Port the patches before using a different Proxmox/QEMU major version.
Do not apply these files blindly to a production node.

## Anti-Cheat VM Compatibility

This kit is for controlled compatibility testing of Windows VMs on Proxmox,
including games or applications that use Easy Anti-Cheat and reject obvious VM
identity surfaces. It rebuilds QEMU, optionally rebuilds OVMF, and applies a VM
hardware profile so you can test a less obviously virtualized guest.

This is not a guarantee that Easy Anti-Cheat, a specific game, or an online
service will allow the VM. Epic documents a `Cannot run under Virtual Machine`
Easy Anti-Cheat error and states that the Easy Anti-Cheat client interface is
not currently supported on virtual machines:
<https://www.epicgames.com/help/c-202300000001639/c-202300000001736/errore-easy-anti-cheat-eac-impossibile-eseguire-in-una-macchina-virtuale-cannot-run-under-virtual-machine-a202300000085408>.

Use this only on infrastructure you administer and only where the software or
service terms allow VM use.

## Deployment Path

1. Read [docs/SAFETY_AND_SCOPE.md](docs/SAFETY_AND_SCOPE.md) and prepare rollback access.
2. Build the patched QEMU package with [docs/BUILD.md](docs/BUILD.md).
3. Install the package and optional OVMF firmware with [docs/DEPLOY.md](docs/DEPLOY.md).
4. Adapt the VM hardware profile with [docs/VM_PROFILE.md](docs/VM_PROFILE.md).
5. Validate host and guest-visible surfaces with [docs/VALIDATION.md](docs/VALIDATION.md).
6. Keep the rollback commands in [docs/ROLLBACK.md](docs/ROLLBACK.md) open while testing.

If your node is not on the verified package family, start with
[docs/PORTING_NOTES.md](docs/PORTING_NOTES.md).
