#!/usr/bin/env python3
from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path


PCI_CONFIG_ADDRESS = 0xCF8
PCI_CONFIG_DATA = 0xCFC
PCI_BAR5 = 0x24
PCI_COMMAND_STATUS = 0x04

AHCI_CAP = 0x00
AHCI_GHC = 0x04
AHCI_PI = 0x0C
AHCI_VS = 0x10
AHCI_PORT0_SSTS = 0x100 + 0x28


class Qtest:
    def __init__(self, argv: list[str]) -> None:
        self.proc = subprocess.Popen(
            argv,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )

    def command(self, text: str) -> str:
        if self.proc.stdin is None or self.proc.stdout is None:
            raise RuntimeError("qtest pipes are not available")
        self.proc.stdin.write(text + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline().strip()
        if not line.startswith("OK"):
            stderr = self.proc.stderr.read() if self.proc.stderr else ""
            raise RuntimeError(f"qtest command failed: {text!r}: {line!r}\n{stderr}")
        return line

    def value_command(self, text: str) -> int:
        line = self.command(text)
        parts = line.split()
        if len(parts) != 2:
            raise RuntimeError(f"unexpected qtest response for {text!r}: {line!r}")
        return int(parts[1], 16)

    def outl(self, port: int, value: int) -> None:
        self.command(f"outl 0x{port:x} 0x{value:x}")

    def inl(self, port: int) -> int:
        return self.value_command(f"inl 0x{port:x}") & 0xFFFFFFFF

    def writel(self, address: int, value: int) -> None:
        self.command(f"writel 0x{address:x} 0x{value:x}")

    def readl(self, address: int) -> int:
        return self.value_command(f"readl 0x{address:x}") & 0xFFFFFFFF

    def close(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=3)


def pci_config_address(slot: int, function: int, offset: int) -> int:
    devfn = (slot << 3) | function
    return 0x80000000 | (devfn << 8) | (offset & 0xFC)


def pci_readl(qtest: Qtest, slot: int, function: int, offset: int) -> int:
    qtest.outl(PCI_CONFIG_ADDRESS, pci_config_address(slot, function, offset))
    return qtest.inl(PCI_CONFIG_DATA)


def pci_writel(qtest: Qtest, slot: int, function: int, offset: int, value: int) -> None:
    qtest.outl(PCI_CONFIG_ADDRESS, pci_config_address(slot, function, offset))
    qtest.outl(PCI_CONFIG_DATA, value)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default="qemu-system-x86_64")
    parser.add_argument("--machine", default="pc-q35-10.1+pve0")
    parser.add_argument("--readconfig")
    parser.add_argument("--bus", default="pcie.0")
    parser.add_argument("--slot", type=lambda text: int(text, 0), default=0x7)
    parser.add_argument("--function", type=lambda text: int(text, 0), default=0)
    parser.add_argument("--bar", type=lambda text: int(text, 0), default=0xFEBF0000)
    parser.add_argument("--expect-version", type=lambda text: int(text, 0), default=0x00010301)
    parser.add_argument("--expect-iss", type=lambda text: int(text, 0), default=3)
    parser.add_argument("--expect-port-speed", type=lambda text: int(text, 0), default=3)
    args = parser.parse_args()

    with tempfile.NamedTemporaryFile(prefix="qemu-ahci-probe-", suffix=".raw") as disk:
        Path(disk.name).write_bytes(b"\0" * 4096)
        disk.flush()

        qemu_argv = [
            args.qemu,
            "-qtest",
            "stdio",
            "-qtest-log",
            "/dev/null",
            "-display",
            "none",
            "-nodefaults",
            "-machine",
            args.machine,
            "-accel",
            "qtest",
            "-m",
            "128",
        ]
        if args.readconfig:
            qemu_argv.extend(["-readconfig", args.readconfig])
        qemu_argv.extend(
            [
                "-drive",
                f"if=none,id=drive0,file={disk.name},format=raw",
                "-device",
                f"ahci,id=ahci0,multifunction=on,bus={args.bus},addr=0x{args.slot:x}",
                "-device",
                "ide-hd,bus=ahci0.0,drive=drive0,id=sata0,serial=FI68N123456789,rotation_rate=1",
            ]
        )

        qtest = Qtest(qemu_argv)
        try:
            vendor_device = pci_readl(qtest, args.slot, args.function, 0x00)
            pci_writel(qtest, args.slot, args.function, PCI_BAR5, args.bar)
            command_status = pci_readl(qtest, args.slot, args.function, PCI_COMMAND_STATUS)
            pci_writel(
                qtest,
                args.slot,
                args.function,
                PCI_COMMAND_STATUS,
                (command_status & 0xFFFF0000) | 0x0006,
            )
            bar5 = pci_readl(qtest, args.slot, args.function, PCI_BAR5) & ~0xF

            cap = qtest.readl(bar5 + AHCI_CAP)
            version = qtest.readl(bar5 + AHCI_VS)
            ports_impl = qtest.readl(bar5 + AHCI_PI)
            qtest.writel(bar5 + AHCI_GHC, 0x80000000)
            port0_ssts = qtest.readl(bar5 + AHCI_PORT0_SSTS)

            iss = (cap >> 20) & 0xF
            det = port0_ssts & 0xF
            speed = (port0_ssts >> 4) & 0xF
            ipm = (port0_ssts >> 8) & 0xF

            print(f"pci_vendor_device=0x{vendor_device:08x}")
            print(f"pci_bar5=0x{bar5:08x}")
            print(f"ahci_cap=0x{cap:08x} iss={iss}")
            print(f"ahci_version=0x{version:08x}")
            print(f"ahci_ports_impl=0x{ports_impl:08x}")
            print(f"ahci_port0_ssts=0x{port0_ssts:08x} det={det} speed={speed} ipm={ipm}")

            failures = []
            if version != args.expect_version:
                failures.append(f"version expected 0x{args.expect_version:08x}")
            if iss != args.expect_iss:
                failures.append(f"CAP.ISS expected {args.expect_iss}")
            if speed != args.expect_port_speed:
                failures.append(f"PxSSTS.SPD expected {args.expect_port_speed}")
            if failures:
                raise RuntimeError("; ".join(failures))
            return 0
        finally:
            qtest.close()


if __name__ == "__main__":
    raise SystemExit(main())
