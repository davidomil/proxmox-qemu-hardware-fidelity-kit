#!/usr/bin/env python3
from __future__ import annotations

import argparse
import struct
import subprocess
import time


FW_CFG_FILE_DIR = 0x19
FW_CFG_CTL = 0x510
FW_CFG_DATA = 0x511
FW_CFG_DMA = 0x514
ACPI_TABLES_FILE = "etc/acpi/tables"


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

    def outw(self, port: int, value: int) -> None:
        self.command(f"outw 0x{port:x} 0x{value:x}")

    def inb(self, port: int) -> int:
        line = self.command(f"inb 0x{port:x}")
        parts = line.split()
        if len(parts) != 2:
            raise RuntimeError(f"unexpected inb response: {line!r}")
        return int(parts[1], 16) & 0xFF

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


def read_signature(qtest: Qtest) -> bytes:
    qtest.outw(FW_CFG_CTL, 0)
    return bytes(qtest.inb(FW_CFG_DATA) for _ in range(4))


def read_dma_signature(qtest: Qtest) -> bytes:
    return qtest.inl(FW_CFG_DMA).to_bytes(4, "little") + qtest.inl(FW_CFG_DMA + 4).to_bytes(4, "little")


def fwcfg_read(qtest: Qtest, selector: int, size: int) -> bytes:
    qtest.outw(FW_CFG_CTL, selector)
    return bytes(qtest.inb(FW_CFG_DATA) for _ in range(size))


def read_file_directory(qtest: Qtest) -> dict[str, tuple[int, int]]:
    count = struct.unpack(">I", fwcfg_read(qtest, FW_CFG_FILE_DIR, 4))[0]
    data = fwcfg_read(qtest, FW_CFG_FILE_DIR, 4 + count * 64)
    seen_count = struct.unpack(">I", data[:4])[0]
    if seen_count != count:
        raise RuntimeError(f"fw_cfg directory count changed from {count} to {seen_count}")

    files: dict[str, tuple[int, int]] = {}
    offset = 4
    for _ in range(count):
        size, selector, _reserved = struct.unpack(">IHH", data[offset : offset + 8])
        name = data[offset + 8 : offset + 64].split(b"\0", 1)[0].decode("ascii")
        files[name] = (selector, size)
        offset += 64
    return files


def consume_acpi_tables(qtest: Qtest) -> int:
    directory = read_file_directory(qtest)
    if ACPI_TABLES_FILE not in directory:
        raise RuntimeError(f"{ACPI_TABLES_FILE!r} was not present in fw_cfg directory")
    selector, size = directory[ACPI_TABLES_FILE]
    fwcfg_read(qtest, selector, size)
    return size


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default="/usr/bin/kvm")
    parser.add_argument("--machine", default="pc-q35-10.1+pve0")
    parser.add_argument("--readconfig", default="/usr/share/qemu-server/pve-q35-4.0.cfg")
    parser.add_argument("--delay", type=float, default=0.0)
    parser.add_argument(
        "--consume-acpi",
        action="store_true",
        help=f"Read the full {ACPI_TABLES_FILE} fw_cfg file before the delayed signature read.",
    )
    args = parser.parse_args()

    argv = [
        args.qemu,
        "-qtest",
        "stdio",
        "-qtest-log",
        "/dev/null",
        "-display",
        "none",
        "-machine",
        args.machine,
        "-accel",
        "qtest",
        "-m",
        "128",
    ]
    if args.readconfig:
        argv.extend(["-readconfig", args.readconfig])

    qtest = Qtest(argv)
    try:
        first = read_signature(qtest)
        first_dma = read_dma_signature(qtest)
        print(f"signature_initial_hex={first.hex()}")
        print(f"signature_initial_ascii={first.decode('ascii', errors='replace')}")
        print(f"dma_signature_initial_hex={first_dma.hex()}")
        print(f"dma_signature_initial_ascii={first_dma.decode('ascii', errors='replace')}")
        if args.consume_acpi:
            size = consume_acpi_tables(qtest)
            print(f"consumed_fw_cfg_file={ACPI_TABLES_FILE} size={size}")
        if args.consume_acpi or args.delay:
            time.sleep(args.delay)
            suffix = f"after_{args.delay:g}s" if args.delay else "after"
            delayed = read_signature(qtest)
            delayed_dma = read_dma_signature(qtest)
            print(f"signature_{suffix}_hex={delayed.hex()}")
            print(f"signature_{suffix}_ascii={delayed.decode('ascii', errors='replace')}")
            print(f"dma_signature_{suffix}_hex={delayed_dma.hex()}")
            print(f"dma_signature_{suffix}_ascii={delayed_dma.decode('ascii', errors='replace')}")
    finally:
        qtest.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
