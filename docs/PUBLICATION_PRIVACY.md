# Publication Privacy Gate

This repository is intended to be public. Do not publish raw logs from a live
node or guest.

## Excluded From Public History

```text
private IP addresses and DNS names
local filesystem paths
usernames and hostnames
VM IDs from a real environment
MAC addresses, UUIDs, disk IDs, and serial numbers from a real environment
SSH known-hosts files and command transcripts
screenshots, dumps, VM disks, package build trees, and binary artifacts
```

Use reserved documentation hostnames or RFC 5737 documentation IP ranges in
examples:

```text
pve.example
win.example
192.0.2.0/24
198.51.100.0/24
203.0.113.0/24
```

## Required Local Scans

Run these before committing or pushing:

```bash
rg -n "/home/|/Users/|C:\\\\Users\\\\" .
rg -n "\\b(10\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}|172\\.(1[6-9]|2[0-9]|3[01])\\.[0-9]{1,3}\\.[0-9]{1,3}|192\\.168\\.[0-9]{1,3}\\.[0-9]{1,3})\\b" .
rg -n "root@|@[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+|known_hosts|UserKnownHostsFile" .
rg -n "([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}" .
rg -n "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}" .
rg -n "vm-[0-9]+-disk|VM[0-9]+|/etc/pve/qemu-server/[0-9]+\\.conf" .
```

Expected remaining matches must be placeholders, documentation addresses, or
generic commands. Do not commit first and clean later; Git history preserves the
leak.

The QEMU patch contains upstream Windows Installer GUIDs. Those are expected;
new UUID matches outside upstream patch context require review.

## GitHub Settings

After creating the public repository, keep GitHub secret scanning and push
protection enabled. Treat that as a backstop only; the local scans above are the
release gate.
