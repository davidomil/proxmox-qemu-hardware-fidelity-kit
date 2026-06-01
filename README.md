# Proxmox QEMU Hardware-Fidelity Kit

This repository contains the reproducible build, deployment, VM configuration,
and validation artifacts from a Proxmox VE hardware-fidelity experiment.

The goal is to reduce obvious guest-visible QEMU/Proxmox virtual-machine
markers in a Windows VM by rebuilding Proxmox's QEMU package, optionally
rebuilding Proxmox OVMF firmware, shaping the VM hardware profile, and running
repeatable detector/inventory checks.

This is not a guarantee that a proprietary detector will classify the VM as
physical hardware. Treat Pafish and the included Windows inventory scripts as
coverage tools, not as a complete decision engine.

## Verified Baseline

The captured run was verified on:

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

Port the patches before using this on a different Proxmox/QEMU major version.
Do not apply these files blindly to a production node.

## Repository Layout

```text
patches/
  qemu-10.2.1-proxmox-expanded-ad.patch
  pve-edk2-firmware-4.2025.05-ad1.patch
  pve-kernel-6.17.2-kvm-cpuid-leaf0-tsc-adjust.experimental.patch

scripts/
  run-build-container.sh
  build-patched-qemu.sh
  install-on-node.sh
  verify-package-in-container.sh
  run-edk2-build-container.sh
  build-patched-edk2-firmware.sh
  proxmox-vm-strict-config.py
  proxmox-q35-z370-config.py

tools/
  qtest and inventory comparison helpers

windows/
  PowerShell inventory, cleanup, timing, and Pafish repeat wrappers

docs/
  step-by-step build, deploy, validation, rollback, and porting guides

evidence/
  sanitized evidence notes only; raw private logs are intentionally excluded
```

## Quick Start

1. Read [docs/SAFETY_AND_SCOPE.md](docs/SAFETY_AND_SCOPE.md).
2. Build the patched QEMU package with [docs/BUILD.md](docs/BUILD.md).
3. Install the package and optional OVMF firmware with [docs/DEPLOY.md](docs/DEPLOY.md).
4. Adapt the VM hardware profile with [docs/VM_PROFILE.md](docs/VM_PROFILE.md).
5. Validate host and guest-visible surfaces with [docs/VALIDATION.md](docs/VALIDATION.md).
6. Keep the rollback commands in [docs/ROLLBACK.md](docs/ROLLBACK.md) open while testing.

The sanitized implementation chronology is preserved in
[docs/IMPLEMENTATION_LOG.md](docs/IMPLEMENTATION_LOG.md). Raw command logs from
the original environment are intentionally excluded from the public repository.

## Source Quality

Primary sources used while preparing this repository:

- Proxmox package repository and source/build conventions from Proxmox
  documentation and Proxmox project repositories.
- QEMU source from Proxmox `pve-qemu`.
- GitHub official documentation for public repository creation and `gh repo create`.
- Microsoft BCDEdit documentation for the temporary Windows recovery work.

Supporting sources include detector source code and local Proxmox/Windows
command output reviewed before publication. Private raw logs are not included.
