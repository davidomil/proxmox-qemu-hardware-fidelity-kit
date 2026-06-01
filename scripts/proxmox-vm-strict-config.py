#!/usr/bin/env python3
from __future__ import annotations

import base64
import os
from pathlib import Path


CONFIG = Path(
    os.environ.get(
        "PVE_VM_CONFIG",
        f"/etc/pve/qemu-server/{os.environ.get('VMID', '100')}.conf",
    )
)

REQUIRED_PROFILE_VARS = (
    "GPU_PCI_ADDR",
    "GPU_AUDIO_PCI_ADDR",
    "NIC_MAC",
    "SATA0_VOLUME",
    "SATA1_VOLUME",
    "SATA0_SERIAL",
    "SATA1_SERIAL",
    "SMBIOS_UUID",
    "BOARD_SERIAL",
)

SMBIOS_PORTS = [
    ("JUSB1", "USB 2.0 Port 1", 0x12, 0x10),
    ("JUSB2", "USB 2.0 Port 2", 0x12, 0x10),
    ("JUSB3", "USB 3.1 Gen1 Port 1", 0x12, 0x10),
    ("JUSB4", "USB 3.1 Gen1 Port 2", 0x12, 0x10),
    ("JUSB5", "USB 3.1 Gen2 Type-C", 0x23, 0x10),
    ("JLAN1", "Intel I219-V RJ45", 0x0b, 0x1f),
    ("JAUD1", "HD Audio Jack", 0x1f, 0x1d),
    ("JHDMI1", "HDMI Port", 0x1f, 0x1f),
    ("JDP1", "DisplayPort", 0x1f, 0x1f),
    ("JSATA1", "SATA 6Gb/s Port 1", 0x1f, 0x20),
    ("JSATA2", "SATA 6Gb/s Port 2", 0x1f, 0x20),
    ("JSATA3", "SATA 6Gb/s Port 3", 0x1f, 0x20),
    ("JSATA4", "SATA 6Gb/s Port 4", 0x1f, 0x20),
    ("JSATA5", "SATA 6Gb/s Port 5", 0x1f, 0x20),
    ("JSATA6", "SATA 6Gb/s Port 6", 0x1f, 0x20),
    ("JFP1", "Front Panel Header", 0x1f, 0xff),
    ("JTPM1", "TPM Module Header", 0x1f, 0xff),
    ("JCOM1", "Serial Port Header", 0x09, 0x0b),
    ("JCI1", "Chassis Intrusion Header", 0x1f, 0xff),
    ("CPUFAN1", "CPU Fan Header", 0x1f, 0xff),
    ("PUMPFAN1", "Pump Fan Header", 0x1f, 0xff),
    ("SYSFAN1", "System Fan Header 1", 0x1f, 0xff),
    ("SYSFAN2", "System Fan Header 2", 0x1f, 0xff),
    ("SYSFAN3", "System Fan Header 3", 0x1f, 0xff),
]

SMBIOS_SLOTS = [
    ("PCI_E1", 0xb6, 0x0d, 0x04, 0x04, 0x01, 0x04, 0x03),
    ("PCI_E2", 0xb6, 0x0d, 0x03, 0x03, 0x02, 0x04, 0x03),
    ("PCI_E3", 0xb6, 0x0d, 0x03, 0x03, 0x03, 0x04, 0x03),
    ("PCI_E4", 0xb6, 0x0d, 0x04, 0x04, 0x04, 0x04, 0x03),
    ("PCI_E5", 0xb6, 0x0d, 0x03, 0x03, 0x05, 0x04, 0x03),
    ("PCI_E6", 0xb6, 0x0d, 0x03, 0x03, 0x06, 0x04, 0x03),
    ("M2_1", 0xb6, 0x0d, 0x03, 0x03, 0x07, 0x04, 0x03),
    ("M2_2", 0xb6, 0x0d, 0x03, 0x03, 0x08, 0x04, 0x03),
]

REMOVE = {"audio0", "description", "meta", "scsihw", "usb0", "vmgenid"}


def env(name: str, default: str) -> str:
    return os.environ.get(name, default)


def env_bool(name: str, default: bool) -> bool:
    raw = os.environ.get(name)
    if raw is None:
        return default
    return raw.lower() not in {"0", "false", "no", "off"}


def require_env(name: str) -> str:
    value = os.environ.get(name)
    if not value or value.startswith("<") or value.startswith("REPLACE_"):
        raise SystemExit(f"set {name} before applying the VM profile")
    return value


def qemu_smbios_value(value: str) -> str:
    if "'" in value:
        raise SystemExit("SMBIOS values must not contain single quotes")
    return value.replace(",", ",,")


def b64(value: str) -> str:
    return base64.b64encode(value.encode()).decode()


def smbios_physicality_args() -> str:
    ports = [
        "-smbios 'type=8,internal_reference=%s,external_reference=%s,"
        "connector_type=%d,port_type=%d'" % port
        for port in SMBIOS_PORTS
    ]
    slots = [
        "-smbios 'type=9,slot_designation=%s,slot_type=%d,"
        "slot_data_bus_width=%d,current_usage=%d,slot_length=%d,"
        "slot_id=%d,slot_characteristics1=%d,slot_characteristics2=%d'" % slot
        for slot in SMBIOS_SLOTS
    ]
    return " ".join(ports + slots)


def build_settings() -> dict[str, str]:
    values = {name: require_env(name) for name in REQUIRED_PROFILE_VARS}

    strict_stealth = env_bool("STRICT_STEALTH", True)
    bios_vendor = qemu_smbios_value(env("BIOS_VENDOR", "Example BIOS Vendor"))
    bios_version = qemu_smbios_value(env("BIOS_VERSION", "1.0"))
    bios_date = qemu_smbios_value(env("BIOS_DATE", "01/01/2026"))
    raw_board_vendor = env("BOARD_VENDOR", "Example Board Vendor")
    raw_board_product = env("BOARD_PRODUCT", "Example Board Product")
    raw_board_version = env("BOARD_VERSION", "1.0")
    raw_board_serial = values["BOARD_SERIAL"]
    board_vendor = qemu_smbios_value(raw_board_vendor)
    board_product = qemu_smbios_value(raw_board_product)
    board_version = qemu_smbios_value(raw_board_version)
    board_serial = qemu_smbios_value(raw_board_serial)
    board_asset = qemu_smbios_value(env("BOARD_ASSET", "Example Asset"))
    board_location = qemu_smbios_value(env("BOARD_LOCATION", "Example Location"))
    chassis_vendor = qemu_smbios_value(env("CHASSIS_VENDOR", board_vendor))
    chassis_version = qemu_smbios_value(env("CHASSIS_VERSION", "1.0"))
    cpu_brand = qemu_smbios_value(env("CPU_BRAND", "Example CPU"))
    dimm_vendor = qemu_smbios_value(env("DIMM_VENDOR", "Example DIMM Vendor"))
    dimm_part = qemu_smbios_value(env("DIMM_PART", "Example DIMM Part"))

    cpu_config = (
        "cpu: host,flags=+pcid,hidden=1,phys-bits=host"
        if strict_stealth
        else "cpu: host,flags=+pcid,hidden=1,hv-vendor-id=intel,phys-bits=host"
    )

    return {
        "agent": "agent: 0",
        "args": (
            f"args: -smp '{qemu_smbios_value(env('VM_SMP', '8,sockets=1,cores=4,threads=2,maxcpus=8'))}' "
            "-cpu 'host,kvm=off,-hypervisor,-kvm_pv_eoi,-kvm_pv_unhalt,+pcid,host-phys-bits=true' "
            f"-smbios 'type=0,vendor={bios_vendor},version={bios_version},"
            f"date={bios_date},release=5.12,uefi=on' "
            f"-smbios 'type=2,manufacturer={board_vendor},product={board_product},"
            f"version={board_version},serial={board_serial},asset={board_asset},"
            f"location={board_location}' "
            f"-smbios 'type=3,manufacturer={chassis_vendor},version={chassis_version},"
            "serial=Example Chassis Serial,asset=Example Chassis Asset,"
            "sku=Example Chassis SKU' "
            f"-smbios 'type=17,manufacturer={dimm_vendor},loc_pfx=Channel,"
            f"speed={qemu_smbios_value(env('DIMM_SPEED', '3200'))},"
            "serial=Example DIMM Serial,asset=Example DIMM Asset,"
            f"part={dimm_part}' "
            f"-smbios 'type=4,manufacturer={qemu_smbios_value(env('CPU_VENDOR', 'Example CPU Vendor'))},"
            f"version={cpu_brand},max-speed={qemu_smbios_value(env('CPU_MAX_MHZ', '4700'))},"
            f"current-speed={qemu_smbios_value(env('CPU_CURRENT_MHZ', '3700'))}' "
            + smbios_physicality_args()
        ),
        "balloon": "balloon: 0",
        "boot": "boot: order=sata0",
        "cpu": cpu_config,
        "hotplug": "hotplug: 0",
        "hostpci0": f"hostpci0: {values['GPU_PCI_ADDR']},pcie=1,x-vga=1",
        "hostpci1": f"hostpci1: {values['GPU_AUDIO_PCI_ADDR']},pcie=1",
        "localtime": "localtime: 1",
        "machine": f"machine: {env('MACHINE_TYPE', 'pc-q35-10.1')},enable-s3=1,enable-s4=1",
        "net0": f"net0: rtl8139={values['NIC_MAC']},bridge={env('NET_BRIDGE', 'vmbr0')}",
        "numa": "numa: 1",
        "ostype": "ostype: other" if strict_stealth else "ostype: win11",
        "sata0": (
            f"sata0: {values['SATA0_VOLUME']},serial={values['SATA0_SERIAL']},"
            f"size={env('SATA0_SIZE', '100G')},ssd=1"
        ),
        "sata1": (
            f"sata1: {values['SATA1_VOLUME']},backup=0,discard=on,"
            f"serial={values['SATA1_SERIAL']},size={env('SATA1_SIZE', '500G')}"
        ),
        "smbios1": (
            f"smbios1: uuid={values['SMBIOS_UUID']},manufacturer={b64(raw_board_vendor)},"
            f"product={b64(raw_board_product)},version={b64(raw_board_version)},"
            f"serial={b64(raw_board_serial)},sku={b64(env('BOARD_SKU', 'Example SKU'))},"
            f"family={b64(env('SYSTEM_FAMILY', 'Example Family'))},base64=1"
        ),
        "tablet": "tablet: 0",
        "vga": "vga: none",
    }


def key_for(line: str) -> str | None:
    if not line or line.startswith("#") or ":" not in line:
        return None
    return line.split(":", 1)[0]


def main_config_lines(text: str) -> list[str]:
    lines = []
    for line in text.splitlines():
        if line == "[PENDING]":
            break
        lines.append(line)
    return lines


def rewrite(lines: list[str], settings: dict[str, str]) -> list[str]:
    seen = set()
    out = []

    for line in lines:
        if line.startswith("#"):
            continue
        key = key_for(line)
        if key is None:
            out.append(line)
            continue
        if key in seen or key in REMOVE:
            continue
        if key == "virtio0":
            out.append(settings["sata0"])
            seen.add("sata0")
            continue
        if key == "virtio1":
            out.append(settings["sata1"])
            seen.add("sata1")
            continue
        if key in settings:
            out.append(settings[key])
            seen.add(key)
            continue
        out.append(line)
        seen.add(key)

    for key in (
        "agent",
        "args",
        "balloon",
        "boot",
        "cpu",
        "hotplug",
        "hostpci0",
        "hostpci1",
        "localtime",
        "machine",
        "net0",
        "numa",
        "ostype",
        "sata0",
        "sata1",
        "smbios1",
        "tablet",
        "vga",
    ):
        if key not in seen:
            out.append(settings[key])

    return out


def main() -> None:
    settings = build_settings()
    CONFIG.write_text("\n".join(rewrite(main_config_lines(CONFIG.read_text()), settings)) + "\n")


if __name__ == "__main__":
    main()
