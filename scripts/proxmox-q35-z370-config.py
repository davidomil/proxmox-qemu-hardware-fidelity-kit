from datetime import datetime, timezone
from pathlib import Path


CONFIG = Path("/usr/share/qemu-server/pve-q35-4.0.cfg")
BACKUP_DIR = Path("/root/qemu-hardware-fidelity-kit/q35-config-backups")

ROOT_PORT_COUNT = 4
REMOVE_DEVICES = {
    "audio0",
    "ehci",
    "ehci-2",
    "uhci-1",
    "uhci-2",
    "uhci-3",
    "uhci-4",
    "uhci-5",
    "uhci-6",
}

ROOT_PORT_5 = """\
[device "ich9-pcie-port-5"]
  driver = "pcie-root-port"
  x-speed = "8"
  x-width = "1"
  multifunction = "on"
  bus = "pcie.0"
  addr = "1d.0"
  port = "5"
  chassis = "5"

"""


def device_name(header: str) -> str | None:
    if not header.startswith('[device "'):
        return None
    return header.split('"', 2)[1]


def normalize_root_port_links(text: str) -> str:
    if '[device "ich9-pcie-port-5"]' not in text:
        marker = '[device "pcidmi"]'
        text = text.replace(marker, ROOT_PORT_5 + "\n" + marker)

    lines = text.splitlines(keepends=True)
    result = []
    index = 0

    while index < len(lines):
        line = lines[index]
        name = device_name(line)
        if name in REMOVE_DEVICES:
            index += 1
            while index < len(lines) and not lines[index].startswith("[device "):
                index += 1
            continue

        if not line.startswith('[device "ich9-pcie-port-'):
            result.append(line)
            index += 1
            continue

        block = [line]
        index += 1
        while index < len(lines) and not lines[index].startswith("[device "):
            if not lines[index].lstrip().startswith(("x-speed", "x-width")):
                block.append(lines[index])
            index += 1

        header = block[0]
        try:
            port = int(header.split("ich9-pcie-port-", 1)[1].split('"', 1)[0])
        except (IndexError, ValueError) as exc:
            raise RuntimeError(f"unexpected root-port header {header!r}") from exc

        if 1 <= port <= ROOT_PORT_COUNT:
            try:
                driver_index = next(i for i, value in enumerate(block) if value.strip() == 'driver = "pcie-root-port"')
            except StopIteration as exc:
                raise RuntimeError(f"root port {port} is missing pcie-root-port driver") from exc
            block[driver_index + 1:driver_index + 1] = [
                '  x-speed = "8"\n',
                '  x-width = "1"\n',
            ]

        result.extend(block)

    return "".join(result)


def main() -> None:
    text = CONFIG.read_text()

    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    backup = BACKUP_DIR / f"pve-q35-4.0.cfg.pre-z370-{timestamp}"
    backup.write_text(text)

    updated = normalize_root_port_links(text)
    CONFIG.write_text(updated)
    print(f"rewrote {CONFIG}; backup is {backup}")


if __name__ == "__main__":
    main()
