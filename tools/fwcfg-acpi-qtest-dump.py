#!/usr/bin/env python3
from __future__ import annotations

import argparse
import struct
import subprocess
import sys
from pathlib import Path


FW_CFG_FILE_DIR = 0x19
FW_CFG_CTL = 0x510
FW_CFG_DATA = 0x511
ACPI_TABLES_FILE = "etc/acpi/tables"
SMBIOS_TABLES_FILE = "etc/smbios/smbios-tables"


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

    def close(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=3)


def fwcfg_read(qtest: Qtest, selector: int, size: int) -> bytes:
    qtest.outw(FW_CFG_CTL, selector)
    return bytes(qtest.inb(FW_CFG_DATA) for _ in range(size))


def read_file_directory(qtest: Qtest) -> dict[str, tuple[int, int]]:
    count_data = fwcfg_read(qtest, FW_CFG_FILE_DIR, 4)
    count = struct.unpack(">I", count_data)[0]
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


def parse_acpi_tables(blob: bytes) -> list[tuple[str, int, int, int, str, str, str, bytes]]:
    tables: list[tuple[str, int, int, int, str, str, str, bytes]] = []
    offset = 0
    while offset + 36 <= len(blob):
        sig = blob[offset : offset + 4].decode("ascii", errors="replace")
        length = struct.unpack_from("<I", blob, offset + 4)[0]
        if length < 36 or offset + length > len(blob):
            tables.append((sig, offset, length, 0, "", "", "", blob[offset:]))
            break
        data = blob[offset : offset + length]
        revision = data[8]
        oem_id = data[10:16].decode("ascii", errors="replace")
        oem_table_id = data[16:24].decode("ascii", errors="replace")
        creator_id = data[28:32].decode("ascii", errors="replace")
        tables.append((sig, offset, length, revision, oem_id, oem_table_id, creator_id, data))
        offset += length
    return tables


def describe_fadt(data: bytes) -> list[str]:
    if len(data) < 134:
        return ["FACP: too short to inspect"]

    preferred_pm_profile = data[45]
    plvl2_lat = struct.unpack_from("<H", data, 96)[0]
    plvl3_lat = struct.unpack_from("<H", data, 98)[0]
    hypervisor_vendor = data[268:276] if len(data) >= 276 else b""
    return [
        f"FACP Preferred_PM_Profile={preferred_pm_profile}",
        f"FACP P_LVL2_LAT={plvl2_lat}",
        f"FACP P_LVL3_LAT={plvl3_lat}",
        f"FACP HypervisorVendorIdentity={hypervisor_vendor.hex() or 'unavailable'}",
    ]


def suspicious_strings(blob: bytes) -> list[str]:
    needles = [
        b"QEMU",
        b"KVM",
        b"BOCHS",
        b"BXPC",
        b"pc-q35",
        b"Q35 +",
        b"FWCF",
        b"WAET",
        b"ACPI(S",
        b"#ACPI(S",
        b"QEMU0002",
        b"QEMUVGID",
        b"QEMU0001",
        b"OVMF",
        b"EDK",
        b"Red Hat",
        b"VMM",
        b"System manufacturer",
        b"System Product Name",
        b"System Version",
        b"To be filled by O.E.M.",
    ]
    return [needle.decode("ascii") for needle in needles if needle in blob]


def parse_smbios_structures(blob: bytes) -> list[tuple[int, int, int, bytes, list[str]]]:
    structures: list[tuple[int, int, int, bytes, list[str]]] = []
    offset = 0
    while offset + 4 <= len(blob):
        smbios_type = blob[offset]
        length = blob[offset + 1]
        handle = struct.unpack_from("<H", blob, offset + 2)[0]
        if length < 4 or offset + length > len(blob):
            break

        strings: list[str] = []
        cursor = offset + length
        while cursor < len(blob):
            if blob[cursor] == 0:
                cursor += 1
                if cursor >= len(blob) or blob[cursor] == 0:
                    cursor += 1
                    break
                continue
            end = blob.find(b"\0", cursor)
            if end == -1:
                cursor = len(blob)
                break
            strings.append(blob[cursor:end].decode("utf-8", errors="replace"))
            cursor = end

        structures.append((smbios_type, handle, length, blob[offset : offset + length], strings))
        offset = cursor
        if smbios_type == 127:
            break
    return structures


def describe_smbios(blob: bytes) -> list[str]:
    lines: list[str] = []
    for smbios_type, handle, length, formatted, strings in parse_smbios_structures(blob):
        summary = ",".join(strings) if strings else "no-strings"
        lines.append(
            f"SMBIOS type={smbios_type} handle=0x{handle:04x} "
            f"length={length} strings={summary}"
        )
        if smbios_type == 0:
            vm_bit = "unavailable"
            if len(formatted) > 19:
                vm_bit = "set" if formatted[19] & (1 << 4) else "clear"
            lines.append(f"SMBIOS type=0 byte19_vm_bit={vm_bit}")
    return lines


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default="qemu-system-x86_64")
    parser.add_argument("--machine", default="pc-q35-10.1+pve0")
    parser.add_argument("--readconfig", default="/usr/share/qemu-server/pve-q35-4.0.cfg")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--list-fwcfg-files", action="store_true")
    parser.add_argument(
        "--dump-fwcfg-file",
        action="append",
        default=[],
        metavar="NAME:PATH",
        help="Dump a fw_cfg file by directory name to a host path.",
    )
    parser.add_argument(
        "--qemu-arg",
        action="append",
        default=[],
        help="Extra raw QEMU argv item. Use once per argv item.",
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
        "-machine",
        args.machine,
        "-accel",
        "qtest",
        "-m",
        "128",
    ]
    if args.readconfig:
        qemu_argv.extend(["-readconfig", args.readconfig])
    qemu_argv.extend(args.qemu_arg)

    qtest = Qtest(qemu_argv)
    try:
        directory = read_file_directory(qtest)
        if args.list_fwcfg_files:
            for name, (selector, size) in sorted(directory.items()):
                print(f"fw_cfg_file name={name} selector=0x{selector:04x} size={size}")

        for item in args.dump_fwcfg_file:
            name, sep, output = item.partition(":")
            if not sep or not name or not output:
                raise RuntimeError("--dump-fwcfg-file must use NAME:PATH")
            if name not in directory:
                raise RuntimeError(f"fw_cfg file {name!r} was not found")
            selector, size = directory[name]
            Path(output).write_bytes(fwcfg_read(qtest, selector, size))
            print(f"dumped_fw_cfg_file name={name} selector=0x{selector:04x} size={size} output={output}")

        if ACPI_TABLES_FILE not in directory:
            print(f"{ACPI_TABLES_FILE}: not found", file=sys.stderr)
            print("available fw_cfg files:")
            for name in sorted(directory):
                print(name)
            return 2

        selector, size = directory[ACPI_TABLES_FILE]
        blob = fwcfg_read(qtest, selector, size)
        if args.output:
            args.output.write_bytes(blob)

        print(f"{ACPI_TABLES_FILE}: selector=0x{selector:04x} size={size}")
        for sig, offset, length, revision, oem_id, oem_table_id, creator_id, data in parse_acpi_tables(blob):
            print(
                f"table {sig} offset={offset} length={length} revision={revision} "
                f"oem_id={oem_id!r} oem_table_id={oem_table_id!r} creator_id={creator_id!r}"
            )
            if sig == "FACP":
                for line in describe_fadt(data):
                    print(line)

        matches = suspicious_strings(blob)
        print("suspicious_strings=" + (",".join(matches) if matches else "none"))

        if SMBIOS_TABLES_FILE in directory:
            selector, size = directory[SMBIOS_TABLES_FILE]
            smbios_blob = fwcfg_read(qtest, selector, size)
            print(f"{SMBIOS_TABLES_FILE}: selector=0x{selector:04x} size={size}")
            for line in describe_smbios(smbios_blob):
                print(line)
            matches = suspicious_strings(smbios_blob)
            print("smbios_suspicious_strings=" + (",".join(matches) if matches else "none"))
        else:
            print(f"{SMBIOS_TABLES_FILE}: not found")
        return 0
    finally:
        qtest.close()


if __name__ == "__main__":
    raise SystemExit(main())
