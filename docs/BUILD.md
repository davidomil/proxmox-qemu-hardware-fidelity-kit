# Build

This builds a local Proxmox `pve-qemu-kvm` package from Proxmox `pve-qemu`
source commit `ed7782b2471fc8f3888c3c4c0329d4d124cf38cb`, applying
`patches/qemu-10.2.1-proxmox-expanded-ad.patch`.

## Requirements

On the build machine:

```bash
sudo apt-get update
sudo apt-get install -y docker.io git
```

The build container uses Debian Trixie and configures Proxmox Trixie package
repositories internally.

## Build QEMU

```bash
git clone <this-repo-url>
cd proxmox-qemu-hardware-fidelity-kit
./scripts/run-build-container.sh
```

Expected outputs:

```text
out/pve-qemu-kvm_10.2.1-2+ad45_amd64.deb
out/pve-qemu-kvm-dbgsym_10.2.1-2+ad45_amd64.deb
out/pve-qemu-kvm_10.2.1-2+ad45_amd64.buildinfo
out/pve-qemu-kvm_10.2.1-2+ad45_amd64.changes
out/qemu-10.2.1-proxmox-expanded-ad.patch
```

The build script also records local verification artifacts under `out/`:

```text
out/pve-qemu-kvm_10.2.1-2+ad45_control.txt
out/qemu-system-x86_64-version.txt
out/rtl8139-pci-subsystem-probe-10.2.1-2+ad45.txt
out/pci-bridge-id-qtest-probe-10.2.1-2+ad45.txt
out/pci-layout-qtest-probe-10.2.1-2+ad45.txt
out/qemu-system-x86_64-string-check.txt
```

Those qtest checks run against the unpacked package before deployment.

## Verify Existing Output In A Container

After a build:

```bash
docker run --rm \
  --workdir /work \
  --mount "type=bind,src=$PWD,dst=/work" \
  debian:trixie \
  bash /work/scripts/verify-package-in-container.sh
```

## Build OVMF Firmware

The firmware rebuild is optional. It changes the Proxmox OVMF firmware vendor
string from the Proxmox EDK2 distribution string to an AMI-style string.

```bash
./scripts/run-edk2-build-container.sh
```

Expected outputs:

```text
out/edk2-ad1/pve-edk2-firmware_4.2025.05-2+ad1_all.deb
out/edk2-ad1/pve-edk2-firmware-ovmf_4.2025.05-2+ad1_all.deb
out/edk2-ad1/pve-edk2-firmware-legacy_4.2025.05-2+ad1_all.deb
```

## Porting To Another Proxmox Version

If your node is not on the verified package family, read
[PORTING_NOTES.md](PORTING_NOTES.md) before building. First identify the package
versions on the target node:

```bash
ssh "$NODE" "dpkg-query -W pve-qemu-kvm qemu-server pve-edk2-firmware pve-manager"
ssh "$NODE" "qemu-system-x86_64 --version"
```

Then clone the matching Proxmox source package, port the patch, and run:

```bash
git -C src/pve-qemu/qemu apply --check patches/qemu-10.2.1-proxmox-expanded-ad.patch
git -C src/pve-qemu/qemu diff --check
```

Do not force-apply a patch across major QEMU versions.
