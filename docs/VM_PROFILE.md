# VM Profile

The included VM profile script is intentionally a template:

```text
scripts/proxmox-vm-strict-config.py
```

Before running it on another setup, provide every site-specific value. The
script intentionally refuses to apply the profile when required machine identity
variables are missing.

## Values You Must Replace

```text
VMID or PVE_VM_CONFIG
hostpci0 and hostpci1 GPU/audio PCI addresses
net0 MAC address
sata0 and sata1 storage IDs and serials
SMBIOS UUID and identity values
all raw -smbios type 0/2/3/4/8/9/17 values in args
machine type if your Proxmox node does not provide pc-q35-10.1
```

The verified profile used:

```text
CPU: host, hidden, +pcid, no hypervisor CPUID bit, no KVM paravirt CPU flags
Machine: pc-q35-10.1 with S3/S4 enabled
Network: rtl8139 with a non-Proxmox MAC prefix
Storage: SATA disks with non-QEMU serials
Display: none, GPU passthrough used
Agent/tablet/balloon/hotplug/vmgenid: disabled or removed
SMBIOS: board, BIOS, chassis, CPU, memory, connector, and slot strings shaped
```

## Apply Manually

```bash
scp scripts/proxmox-vm-strict-config.py "$NODE:$REMOTE_DIR/scripts/"
ssh "$NODE" "cp -a /etc/pve/qemu-server/$VMID.conf $REMOTE_DIR/backups/$VMID.conf.before-strict-profile"
ssh "$NODE" "VMID=$VMID GPU_PCI_ADDR=REPLACE_WITH_GPU_PCI GPU_AUDIO_PCI_ADDR=REPLACE_WITH_GPU_AUDIO_PCI NIC_MAC=REPLACE_WITH_GUEST_MAC SATA0_VOLUME=REPLACE_WITH_STORAGE_DISK0 SATA1_VOLUME=REPLACE_WITH_STORAGE_DISK1 SATA0_SERIAL=REPLACE_WITH_DISK0_SERIAL SATA1_SERIAL=REPLACE_WITH_DISK1_SERIAL SMBIOS_UUID=REPLACE_WITH_UUID BOARD_SERIAL=REPLACE_WITH_BOARD_SERIAL python3 $REMOTE_DIR/scripts/proxmox-vm-strict-config.py"
ssh "$NODE" "qm config $VMID"
ssh "$NODE" "qm showcmd $VMID --pretty"
```

Replace the placeholder values before applying the profile.

If you want to target a non-standard config path:

```bash
ssh "$NODE" "PVE_VM_CONFIG=/etc/pve/qemu-server/$VMID.conf VMID=$VMID ... python3 $REMOTE_DIR/scripts/proxmox-vm-strict-config.py"
```

## Boot Recovery Note

Do not use the old diagnostic VGA profile as the recovery target for this
setup. In the verified run, the diagnostic VGA profile reached Windows but
BSODed with `PAGE_FAULT_IN_NONPAGED_AREA`. The recovered booting state was the
strict GPU-passthrough profile.
