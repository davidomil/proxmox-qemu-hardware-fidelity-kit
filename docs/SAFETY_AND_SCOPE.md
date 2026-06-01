# Safety And Scope

This repository is for controlled hardware-fidelity research on infrastructure
you administer.

Before deployment:

1. Work on a non-production Proxmox node or maintenance window.
2. Back up the VM config, `/usr/share/qemu-server/pve-q35-4.0.cfg`, and any
   firmware packages you plan to replace.
3. Keep an out-of-band management path to the Proxmox host.
4. Do not run synthetic full-host CPU stress while validating a Windows guest.
5. Do not apply the experimental KVM timing patch unless you are prepared to
   stop all KVM guests and recover the host KVM module state.

Use this baseline while testing:

```text
Accepted:
  pve-qemu-kvm 10.2.1-2+ad45 QEMU package
  pve-edk2-firmware 4.2025.05-2+ad1 firmware package
  strict GPU-passthrough VM profile
  Windows Balanced power plan

Rejected:
  Windows High Performance power plan as the validation baseline.
  full-host synthetic CPU contention as a validation method.

Experimental:
  patches/pve-kernel-6.17.2-kvm-cpuid-leaf0-tsc-adjust.experimental.patch
```

Do not treat detector silence as proof that every application will accept the
VM as physical hardware.
