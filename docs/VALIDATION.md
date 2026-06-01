# Validation

Run host-side checks first, then guest-side checks.

## Host Package And Runtime

```bash
ssh "$NODE" "dpkg-query -W pve-qemu-kvm qemu-server pve-edk2-firmware pve-manager"
ssh "$NODE" "qemu-system-x86_64 --version"
ssh "$NODE" "apt-mark showhold | grep -E '^(pve-qemu-kvm|pve-edk2-firmware|pve-edk2-firmware-ovmf)$' || true"
ssh "$NODE" "qm showcmd $VMID --pretty"
```

## QEMU qtest Probes

```bash
ssh "$NODE" "python3 $REMOTE_DIR/tools/rtl8139-pci-subsystem-qtest-probe.py --qemu /usr/bin/kvm"
ssh "$NODE" "python3 $REMOTE_DIR/tools/pci-bridge-id-qtest-probe.py --qemu /usr/bin/kvm"
ssh "$NODE" "python3 $REMOTE_DIR/tools/pci-layout-qtest-probe.py --qemu /usr/bin/kvm"
ssh "$NODE" "python3 $REMOTE_DIR/tools/ahci-qtest-probe.py --qemu /usr/bin/kvm"
ssh "$NODE" "python3 $REMOTE_DIR/tools/fwcfg-signature-qtest.py --qemu /usr/bin/kvm --consume-acpi"
ssh "$NODE" "python3 $REMOTE_DIR/tools/fwcfg-acpi-qtest-dump.py --qemu /usr/bin/kvm --list-fwcfg-files"
```

## Windows Inventory

Copy the PowerShell tooling:

```bash
export WIN=windows-user@win.example
export WINUSER=windows-user
scp windows/*.ps1 "$WIN:C:/Users/$WINUSER/Tools/"
```

`win.example` is a documentation hostname. Replace it with your guest hostname
or address.

Run the hardware inventory:

```bash
ssh "$WIN" "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\$WINUSER\Tools\windows-al-khaser-surface-inventory.ps1 -OutputDir C:\Users\$WINUSER\Tools\hardware-fidelity-inventory\manual"
```

After copying an inventory directory back to this repository, summarize it with:

```bash
python3 tools/compare-detector-artifact-inventory.py path/to/manual
```

Run Pafish repeat testing only after the VM has been up long enough that uptime
checks are not expected to fire:

```bash
ssh "$WIN" "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\$WINUSER\Tools\run-pafish-repeat.ps1 -OutputDir C:\Users\$WINUSER\Tools\hardware-fidelity-inventory\pafish-repeat -Runs 5"
```

Pafish runs launched through Windows OpenSSH can report mouse or dialog
interaction artifacts. Confirm suspicious interaction findings from an
interactive Windows session before treating them as QEMU identity regressions.

## CPU Timing And Power Plan

Keep Windows on Balanced:

```bash
ssh "$WIN" "cmd /c powercfg /GETACTIVESCHEME"
ssh "$WIN" "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\$WINUSER\Tools\measure-cpuid-rdtsc.ps1"
```

Keep the guest on Balanced while validating. The Windows High Performance plan
can change timing behavior and should not be used as the baseline.

## Optional Scheduler Weight

Only after the VM is healthy and passes validation:

```bash
ssh "$NODE" "qm set $VMID --cpuunits 10000"
ssh "$NODE" "cat /sys/fs/cgroup/qemu.slice/$VMID.scope/cpu.weight"
```

Rollback:

```bash
ssh "$NODE" "qm set $VMID --delete cpuunits"
```
