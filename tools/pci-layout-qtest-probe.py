#!/usr/bin/env python3
from __future__ import annotations

import argparse
import subprocess


PCI_CONFIG_ADDRESS = 0xCF8
PCI_CONFIG_DATA = 0xCFC

EXPECTED = {
    (0, 0x00, 0): 0x29C08086,  # OVMF-compatible Q35 host bridge
    (0, 0x1A, 0): 0x29378086,  # ICH9 UHCI4
    (0, 0x1A, 1): 0x29388086,  # ICH9 UHCI5
    (0, 0x1A, 2): 0x29398086,  # ICH9 UHCI6
    (0, 0x1A, 7): 0x293C8086,  # ICH9 EHCI2
    (0, 0x1B, 0): 0xA2F08086,  # Intel 200 Series HD Audio
    (0, 0x1C, 0): 0xA2908086,  # 200 Series root port #1
    (0, 0x1C, 1): 0xA2918086,  # 200 Series root port #2
    (0, 0x1C, 2): 0xA2928086,  # 200 Series root port #3
    (0, 0x1C, 3): 0xA2938086,  # 200 Series root port #4
    (0, 0x1D, 0): 0x29348086,  # ICH9 UHCI1
    (0, 0x1D, 1): 0x29358086,  # ICH9 UHCI2
    (0, 0x1D, 2): 0x29368086,  # ICH9 UHCI3
    (0, 0x1D, 7): 0x293A8086,  # ICH9 EHCI1
    (0, 0x1E, 0): 0x244E8086,  # legacy bridge kept for SATA/NIC routing
    (0, 0x1F, 0): 0xA2C98086,  # Z370 LPC/eSPI
    (0, 0x1F, 2): 0xA2828086,  # 200 Series/Z370 AHCI
    (0, 0x1F, 3): 0xFFFFFFFF,  # function 3 is HD Audio on real Z370, not SMBus
    (0, 0x1F, 4): 0xA2A38086,  # 200 Series/Z370 SMBus
}

DISALLOWED_VENDOR_IDS = {
    0x1AF4: "Red Hat/Qumranet virtio/QEMU vendor",
    0x1B36: "Red Hat/QEMU virtual-device vendor",
}

BOARD_SUBSYSTEM = 0x7B581462
EXPECTED_SUBSYSTEMS = {
    (0x00, 0): BOARD_SUBSYSTEM,
    (0x1A, 0): BOARD_SUBSYSTEM,
    (0x1A, 1): BOARD_SUBSYSTEM,
    (0x1A, 2): BOARD_SUBSYSTEM,
    (0x1A, 7): BOARD_SUBSYSTEM,
    (0x1B, 0): BOARD_SUBSYSTEM,
    (0x1D, 0): BOARD_SUBSYSTEM,
    (0x1D, 1): BOARD_SUBSYSTEM,
    (0x1D, 2): BOARD_SUBSYSTEM,
    (0x1D, 7): BOARD_SUBSYSTEM,
    (0x1F, 0): BOARD_SUBSYSTEM,
    (0x1F, 2): BOARD_SUBSYSTEM,
    (0x1F, 4): BOARD_SUBSYSTEM,
}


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


def pci_config_address(bus: int, slot: int, function: int, offset: int) -> int:
    devfn = (slot << 3) | function
    return 0x80000000 | (bus << 16) | (devfn << 8) | (offset & 0xFC)


def pci_readl(qtest: Qtest, bus: int, slot: int, function: int, offset: int) -> int:
    qtest.outl(PCI_CONFIG_ADDRESS, pci_config_address(bus, slot, function, offset))
    return qtest.inl(PCI_CONFIG_DATA)


def scan_devices(qtest: Qtest, bus_limit: int) -> list[tuple[int, int, int, int]]:
    devices = []
    for bus in range(bus_limit + 1):
        for slot in range(32):
            for function in range(8):
                observed = pci_readl(qtest, bus, slot, function, 0x00)
                if observed != 0xFFFFFFFF:
                    devices.append((bus, slot, function, observed))
    return devices


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default="qemu-system-x86_64")
    parser.add_argument("--machine", default="pc-q35-10.1+pve0")
    parser.add_argument("--readconfig", default="/usr/share/qemu-server/pve-q35-4.0.cfg")
    parser.add_argument(
        "--allow-legacy-pci-bridge",
        action="store_true",
        help="Retained for older runbooks; AD41 keeps the pve-q35 pcidmi/pci.0 bridge by default.",
    )
    parser.add_argument(
        "--scan-bus-limit",
        type=int,
        default=8,
        help="Highest PCI bus number to scan for disallowed QEMU/Red Hat vendor IDs.",
    )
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
    ]
    if args.readconfig:
        qemu_argv.extend(["-readconfig", args.readconfig])

    qtest = Qtest(qemu_argv)
    try:
        failures = []
        expected_values = dict(EXPECTED)
        if args.allow_legacy_pci_bridge:
            expected_values[(0, 0x1E, 0)] = 0x244E8086

        for (bus, slot, function), expected in expected_values.items():
            observed = pci_readl(qtest, bus, slot, function, 0x00)
            print(f"pci_{bus:02x}:{slot:02x}.{function} vendor_device=0x{observed:08x}")
            if observed != expected:
                failures.append(
                    f"{bus:02x}:{slot:02x}.{function} expected 0x{expected:08x}, got 0x{observed:08x}"
                )
        for (slot, function), expected in EXPECTED_SUBSYSTEMS.items():
            observed = pci_readl(qtest, 0, slot, function, 0x2C)
            print(f"pci_00:{slot:02x}.{function} subsystem=0x{observed:08x}")
            if observed != expected:
                failures.append(
                    f"00:{slot:02x}.{function} subsystem expected 0x{expected:08x}, got 0x{observed:08x}"
                )
        for bus, slot, function, observed in scan_devices(qtest, args.scan_bus_limit):
            vendor = observed & 0xFFFF
            if vendor in DISALLOWED_VENDOR_IDS:
                failures.append(
                    f"{bus:02x}:{slot:02x}.{function} exposes {DISALLOWED_VENDOR_IDS[vendor]} "
                    f"as 0x{observed:08x}"
                )
        if failures:
            raise RuntimeError("; ".join(failures))
        return 0
    finally:
        qtest.close()


if __name__ == "__main__":
    raise SystemExit(main())
