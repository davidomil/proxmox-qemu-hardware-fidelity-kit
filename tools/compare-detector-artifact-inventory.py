#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Rule:
    category: str
    label: str
    needles: tuple[str, ...]
    note: str


RULES = (
    Rule(
        "qemu_disk",
        "QEMU IDE/AHCI disk identity",
        ("QEMU HARDDISK", "VEN_QEMU", "PROD_HARDDISK", "UEFI QEMU HARDDISK"),
        "AD41 changes QEMU IDE/AHCI default model strings; EFI boot entries may persist until NVRAM is refreshed.",
    ),
    Rule(
        "qemu_fwcfg_acpi",
        "QEMU fw_cfg ACPI device",
        ("QEMU FwCfg Device", "ACPI\\QEMU0002", "QEMU0002", "Manufacturer : Red Hat, Inc."),
        "AD41 suppresses the QEMU fw_cfg ACPI DSDT node; retest after install.",
    ),
    Rule(
        "bochs_acpi_oem",
        "BOCHS/BXPC ACPI table OEM identity",
        ("\\ACPI\\DSDT\\BOCHS_", "\\ACPI\\FADT\\BOCHS_", "\\ACPI\\RSDT\\BOCHS_", "BXPC____"),
        "AD41 changes QEMU ACPI table OEM IDs; retest after install.",
    ),
    Rule(
        "firmware_bios_version",
        "Proxmox/EDK/BOCHS firmware BIOS string",
        ("BOCHS  - 1", "Proxmox distribution of EDK II", "EDK II - 10000"),
        "AD1 changes the Proxmox OVMF firmware vendor path; Windows must be fully rebooted to refresh this volatile registry value.",
    ),
    Rule(
        "virtio_residue",
        "VirtIO or Red Hat device/driver residue",
        ("VirtIO", "Red Hat VirtIO"),
        "May be a retained Windows driver/device record; confirm whether the device is active.",
    ),
    Rule(
        "qemu_pci_subsystem",
        "QEMU/Red Hat PCI subsystem identity",
        (
            "SUBSYS_11001AF4",
            "SUBSYS_11001af4",
            "VEN_1AF4",
            "VEN_1af4",
            "PCI_SUBVENDOR_ID_REDHAT_QUMRANET",
            "VEN_1B36",
            "VEN_1b36",
            "PCI_VENDOR_ID_REDHAT",
        ),
        "AD42 gives the active RTL8139 NIC explicit Realtek subsystem IDs instead of QEMU's default 1af4:1100.",
    ),
    Rule(
        "hyperv_stack",
        "Windows Hyper-V stack visible inside guest",
        ("Microsoft Hyper-V Virtualization Infrastructure Driver", "ROOT\\VID"),
        "Windows feature/state finding, not necessarily a QEMU package artifact.",
    ),
    Rule(
        "rdtsc_timing",
        "RDTSC forced VM-exit timing",
        ("hi_CPU_VM_rdtsc_force_vm_exit", "rdtsc) forcing VM exit", "CPU VM traced"),
        "Timing behavior, not a string/registry identity patch.",
    ),
    Rule(
        "ssh_interaction",
        "SSH-session mouse/dialog artifacts",
        (
            "hi_sandbox_mouse_presence",
            "hi_sandbox_rtt_mouse",
            "hi_sandbox_rtt_confirm",
            "absence of mouse device",
            "missing mouse",
            "missing dialog",
            "implausible dialog",
        ),
        "Expected when Pafish is run through non-interactive SSH.",
    ),
)

TEXT_SUFFIXES = {".txt", ".log"}
JSON_SUFFIXES = {".json"}


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8-sig", errors="replace")


def iter_text_files(directory: Path) -> list[Path]:
    return sorted(
        path
        for path in directory.iterdir()
        if path.is_file() and (path.suffix in TEXT_SUFFIXES or path.name.startswith("hi_"))
    )


def flatten_json(value: object) -> str:
    if isinstance(value, dict):
        return "\n".join(f"{key}: {flatten_json(item)}" for key, item in value.items())
    if isinstance(value, list):
        return "\n".join(flatten_json(item) for item in value)
    return "" if value is None else str(value)


def load_corpus(directory: Path) -> dict[str, str]:
    corpus: dict[str, str] = {}
    for path in iter_text_files(directory):
        corpus[path.name] = read_text(path)

    for path in sorted(directory.glob("*.json")):
        try:
            corpus[path.name] = flatten_json(json.loads(read_text(path)))
        except json.JSONDecodeError as exc:
            corpus[path.name] = f"JSON_ERROR: {exc}"

    return corpus


def find_matches(corpus: dict[str, str], rule: Rule) -> list[str]:
    matches: list[str] = []
    for filename, text in corpus.items():
        lower_text = text.lower()
        for needle in rule.needles:
            if needle.lower() in lower_text:
                matches.append(f"{filename}: {needle}")
                break
    return matches


def summarize(directory: Path) -> dict[str, list[str]]:
    corpus = load_corpus(directory)
    return {rule.category: find_matches(corpus, rule) for rule in RULES}


def status(matches: list[str]) -> str:
    return "present" if matches else "absent"


def print_single(directory: Path, summary: dict[str, list[str]]) -> None:
    print(f"# Hardware Fidelity Inventory Summary\n")
    print(f"Inventory: `{directory}`\n")
    print("| Category | Status | Evidence | Note |")
    print("|---|---:|---|---|")
    for rule in RULES:
        matches = summary[rule.category]
        evidence = "<br>".join(matches[:4])
        if len(matches) > 4:
            evidence += f"<br>... {len(matches) - 4} more"
        print(f"| {rule.label} | {status(matches)} | {evidence or '-'} | {rule.note} |")


def print_compare(reference: Path, candidate: Path, ref: dict[str, list[str]], cand: dict[str, list[str]]) -> None:
    print(f"# Hardware Fidelity Inventory Comparison\n")
    print(f"Reference: `{reference}`")
    print(f"Candidate: `{candidate}`\n")
    print("| Category | Reference | Candidate | Change | Note |")
    print("|---|---:|---:|---|---|")
    for rule in RULES:
        before = status(ref[rule.category])
        after = status(cand[rule.category])
        if before == after:
            change = "unchanged"
        elif before == "present" and after == "absent":
            change = "cleared"
        else:
            change = "new"
        print(f"| {rule.label} | {before} | {after} | {change} | {rule.note} |")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path, nargs="?")
    args = parser.parse_args()

    reference = args.reference.resolve()
    if not reference.is_dir():
        raise SystemExit(f"not a directory: {reference}")

    ref_summary = summarize(reference)
    if args.candidate:
        candidate = args.candidate.resolve()
        if not candidate.is_dir():
            raise SystemExit(f"not a directory: {candidate}")
        print_compare(reference, candidate, ref_summary, summarize(candidate))
    else:
        print_single(reference, ref_summary)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
