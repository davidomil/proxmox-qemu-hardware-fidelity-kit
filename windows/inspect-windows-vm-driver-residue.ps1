param(
    [string]$OutputPath = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\vm-driver-residue.txt"
)

$ErrorActionPreference = "Continue"

$patterns = "VirtIO|Red Hat|QEMU|VEN_1AF4|QEMU0002"
$lines = [System.Collections.Generic.List[string]]::new()

$lines.Add("# PnP devices matching VM residue patterns")
Get-PnpDevice |
    Where-Object {
        ($_.FriendlyName -match $patterns) -or
        ($_.InstanceId -match $patterns) -or
        ($_.Manufacturer -match $patterns)
    } |
    Sort-Object Status, Class, FriendlyName |
    ForEach-Object {
        $lines.Add("")
        $lines.Add("Status=$($_.Status)")
        $lines.Add("Class=$($_.Class)")
        $lines.Add("FriendlyName=$($_.FriendlyName)")
        $lines.Add("InstanceId=$($_.InstanceId)")
        $lines.Add("Manufacturer=$($_.Manufacturer)")
        $lines.Add("Problem=$($_.Problem)")
    }

$lines.Add("")
$lines.Add("# Win32_NetworkAdapter VM residue")
Get-CimInstance Win32_NetworkAdapter |
    Where-Object {
        ($_.Name -match $patterns) -or
        ($_.Manufacturer -match $patterns) -or
        ($_.PNPDeviceID -match $patterns) -or
        ($_.ServiceName -match $patterns)
    } |
    ForEach-Object {
        $lines.Add("")
        $lines.Add("Name=$($_.Name)")
        $lines.Add("Manufacturer=$($_.Manufacturer)")
        $lines.Add("PNPDeviceID=$($_.PNPDeviceID)")
        $lines.Add("MACAddress=$($_.MACAddress)")
        $lines.Add("NetConnectionID=$($_.NetConnectionID)")
        $lines.Add("NetEnabled=$($_.NetEnabled)")
        $lines.Add("PhysicalAdapter=$($_.PhysicalAdapter)")
        $lines.Add("ServiceName=$($_.ServiceName)")
        $lines.Add("Index=$($_.Index)")
    }

$lines.Add("")
$lines.Add("# Disconnected network devices from pnputil")
$lines.Add((& pnputil /enum-devices /disconnected /class Net) -join [Environment]::NewLine)

$lines.Add("")
$lines.Add("# Third-party drivers matching VM residue patterns")
$driverBlocks = ((& pnputil /enum-drivers) -join "`n") -split "(\r?\n){2,}"
foreach ($block in $driverBlocks) {
    if ($block -match $patterns) {
        $lines.Add("")
        $lines.Add($block.Trim())
    }
}

$dir = Split-Path -Parent $OutputPath
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$lines | Set-Content -Encoding UTF8 -Path $OutputPath
Get-Content $OutputPath
