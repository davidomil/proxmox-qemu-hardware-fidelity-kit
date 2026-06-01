param(
    [string]$OutputPath = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\smbios-type0.txt"
)

$ErrorActionPreference = "Stop"

function Get-SmbiosStrings {
    param(
        [byte[]]$Data,
        [int]$StringStart,
        [int]$MinimumCount = 0
    )

    $strings = @()
    $pos = $StringStart
    while ($pos -lt ($Data.Length - 1)) {
        if ($Data[$pos] -eq 0 -and $Data[$pos + 1] -eq 0 -and $strings.Count -ge $MinimumCount) {
            return [pscustomobject]@{
                Strings = $strings
                Next = $pos + 2
            }
        }

        $start = $pos
        while ($pos -lt $Data.Length -and $Data[$pos] -ne 0) {
            $pos++
        }

        $strings += [Text.Encoding]::ASCII.GetString($Data, $start, $pos - $start)
        $pos++
        if ($MinimumCount -gt 0 -and $strings.Count -ge $MinimumCount) {
            return [pscustomobject]@{
                Strings = $strings
                Next = $pos
            }
        }
    }

    return [pscustomobject]@{
        Strings = $strings
        Next = $Data.Length
    }
}

function Get-SmbiosString {
    param(
        [string[]]$Strings,
        [byte]$Index
    )

    if ($Index -eq 0) {
        return ""
    }

    if ($Index -gt $Strings.Count) {
        return "<invalid:$Index>"
    }

    return $Strings[$Index - 1]
}

$raw = Get-CimInstance -Namespace root\wmi -ClassName MSSmBios_RawSMBiosTables
$data = [byte[]]$raw.SMBiosData
$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add("Used20CallingMethod=$($raw.Used20CallingMethod)")
$lines.Add("SmbiosVersion=$($raw.SmbiosMajorVersion).$($raw.SmbiosMinorVersion)")
$lines.Add("DmiRevision=$($raw.DmiRevision)")
$lines.Add("DataLength=$($data.Length)")
$lines.Add("")

$offset = 0
$type = $data[$offset]
$length = $data[$offset + 1]
$handle = [BitConverter]::ToUInt16($data, $offset + 2)
if ($type -ne 0) {
    throw "Expected SMBIOS Type 0 at offset 0, found type $type"
}

$vendorIndex = $data[$offset + 4]
$versionIndex = $data[$offset + 5]
$releaseDateIndex = $data[$offset + 8]
$neededStrings = [Math]::Max([Math]::Max($vendorIndex, $versionIndex), $releaseDateIndex)
$stringInfo = Get-SmbiosStrings -Data $data -StringStart ($offset + $length) -MinimumCount $neededStrings
$strings = [string[]]$stringInfo.Strings

$vendor = Get-SmbiosString -Strings $strings -Index $vendorIndex
$version = Get-SmbiosString -Strings $strings -Index $versionIndex
$releaseDate = Get-SmbiosString -Strings $strings -Index $releaseDateIndex

$lines.Add("Type0Handle=0x{0:x4}" -f $handle)
$lines.Add("Type0Length=$length")
$lines.Add("Vendor=$vendor")
$lines.Add("Version=$version")
$lines.Add("ReleaseDate=$releaseDate")
if ($length -ge 0x16) {
    $lines.Add("SystemBiosMajorRelease=$($data[$offset + 0x14])")
    $lines.Add("SystemBiosMinorRelease=$($data[$offset + 0x15])")
}
$lines.Add("Strings:")
for ($i = 0; $i -lt $strings.Count; $i++) {
    $lines.Add("  $($i + 1): $($strings[$i])")
}
$lines.Add("")

$rawText = [Text.Encoding]::ASCII.GetString($data)
foreach ($pattern in @("Proxmox", "EDK", "OVMF", "QEMU", "BOCHS", "ALASKA", "American")) {
    if ($rawText -match $pattern) {
        $lines.Add("RawSmbiosAsciiHit=$pattern")
    }
}

$dir = Split-Path -Parent $OutputPath
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$lines | Set-Content -Encoding UTF8 -Path $OutputPath
Get-Content $OutputPath
