# Porting Notes

The current QEMU patch targets Proxmox `pve-qemu` commit:

```text
ed7782b2471fc8f3888c3c4c0329d4d124cf38cb
```

The QEMU submodule revision used by that package was:

```text
2d3df8abca265c9bcc9e438d691d561592060998
```

The optional firmware patch build defaults to Proxmox `pve-edk2-firmware`
commit:

```text
224fdd7df4e9aedea8b6821eb44545cf9c247584
```

Porting checklist:

1. Identify the target Proxmox package versions.
2. Clone the matching `pve-qemu` source.
3. Apply the patch with `git apply --check`.
4. Resolve hunks in source, not in generated package output.
5. Run `git diff --check`.
6. Build with the same Debian/Proxmox suite as the target node.
7. Verify the package with the qtest and fw_cfg tools before installing it on a VM host.
8. Power-cycle the VM after package install.

Important patch areas:

```text
QEMU/Bochs strings in devices and firmware paths
Hypervisor CPUID and CPU identity surfaces
ACPI/fw_cfg table exposure
q35/ICH9/PCI bridge IDs and topology
SATA/AHCI disk strings
USB/input/audio strings
QEMU guest agent installer/service strings
```

Do not copy SMBIOS serials, UUIDs, disk IDs, MAC addresses, or PCI addresses
from another machine. Generate values for the target VM.
