#!/usr/bin/env python3
from __future__ import annotations

import argparse
import subprocess


PCI_CONFIG_ADDRESS = 0xCF8
PCI_CONFIG_DATA = 0xCFC
BRIDGE_SLOT = 3
EXPECTED_VENDOR_DEVICE = 0x244E8086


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

    def outl(self, port: int, value: int) -> None:
        self.command(f"outl 0x{port:x} 0x{value:x}")

    def inl(self, port: int) -> int:
        line = self.command(f"inl 0x{port:x}")
        parts = line.split()
        if len(parts) != 2:
            raise RuntimeError(f"unexpected inl response: {line!r}")
        return int(parts[1], 16) & 0xFFFFFFFF

    def close(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=3)


def pci_config_address(slot: int, offset: int) -> int:
    return 0x80000000 | (slot << 11) | (offset & 0xFC)


def pci_readl(qtest: Qtest, slot: int, offset: int) -> int:
    qtest.outl(PCI_CONFIG_ADDRESS, pci_config_address(slot, offset))
    return qtest.inl(PCI_CONFIG_DATA)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default="qemu-system-x86_64")
    parser.add_argument("--machine", default="pc")
    args = parser.parse_args()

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
        "-device",
        f"pci-bridge,addr=0x{BRIDGE_SLOT:x},chassis_nr=1",
    ]

    qtest = Qtest(qemu_argv)
    try:
        vendor_device = pci_readl(qtest, BRIDGE_SLOT, 0x00)
        print(f"pci-bridge vendor_device=0x{vendor_device:08x}")
        if vendor_device != EXPECTED_VENDOR_DEVICE:
            raise RuntimeError(
                f"expected vendor/device 0x{EXPECTED_VENDOR_DEVICE:08x}, got 0x{vendor_device:08x}"
            )
        return 0
    finally:
        qtest.close()


if __name__ == "__main__":
    raise SystemExit(main())
