param(
    [string]$OutputDir = "$env:USERPROFILE\Tools\al-khaser-surface-inventory\latest"
)

$ErrorActionPreference = "Continue"

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

function Write-TextReport {
    param(
        [string]$Name,
        [scriptblock]$Body
    )

    $path = Join-Path $OutputDir $Name
    try {
        & $Body | Out-String -Width 4096 | Set-Content -Encoding UTF8 -Path $path
    } catch {
        "ERROR: $($_.Exception.Message)" | Set-Content -Encoding UTF8 -Path $path
    }
}

function Write-JsonReport {
    param(
        [string]$Name,
        [scriptblock]$Body
    )

    $path = Join-Path $OutputDir $Name
    try {
        & $Body | ConvertTo-Json -Depth 12 | Set-Content -Encoding UTF8 -Path $path
    } catch {
        @{ error = $_.Exception.Message } | ConvertTo-Json | Set-Content -Encoding UTF8 -Path $path
    }
}

function ConvertTo-RegistryProviderPath {
    param([string]$Path)

    $normalized = $Path -replace "^HKLM\\", "HKEY_LOCAL_MACHINE\"
    $normalized = $normalized -replace "^HKCU\\", "HKEY_CURRENT_USER\"
    "Registry::$normalized"
}

function Find-RegistryPattern {
    param([string]$Pattern)

    $lastSlash = $Pattern.LastIndexOf("\")
    if ($lastSlash -lt 0) {
        return @()
    }

    $parent = ConvertTo-RegistryProviderPath ($Pattern.Substring(0, $lastSlash))
    $childPattern = $Pattern.Substring($lastSlash + 1)
    Get-ChildItem -Path $parent -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -like $childPattern } |
        Select-Object @{ Name = "Pattern"; Expression = { $Pattern } }, PSChildName, Name
}

function Test-RegistryKey {
    param([string]$Path)

    if ($Path -like "*`**" -or $Path -like "*?*") {
        $matches = @(Find-RegistryPattern $Path)
        [ordered]@{
            path = $Path
            exists = $matches.Count -gt 0
            matches = $matches
        }
    } else {
        $providerPath = ConvertTo-RegistryProviderPath $Path
        [ordered]@{
            path = $Path
            exists = Test-Path $providerPath
            matches = @()
        }
    }
}

function Get-RegistryValueContains {
    param(
        [string]$Path,
        [string]$Name,
        [string]$Needle
    )

    $providerPath = ConvertTo-RegistryProviderPath $Path
    $value = $null
    try {
        $value = (Get-ItemProperty -Path $providerPath -Name $Name -ErrorAction Stop).$Name
    } catch {
        $value = $null
    }

    [ordered]@{
        path = $Path
        name = $Name
        needle = $Needle
        value = $value
        contains = ($null -ne $value -and (($value -join " ") -like "*$Needle*"))
    }
}

function ConvertTo-AsciiString {
    param([byte[]]$Bytes)

    $chars = foreach ($byte in $Bytes) {
        if ($byte -ge 32 -and $byte -le 126) {
            [char]$byte
        } else {
            " "
        }
    }
    -join $chars
}

function Find-AsciiTokens {
    param(
        [byte[]]$Bytes,
        [string[]]$Tokens
    )

    $text = ConvertTo-AsciiString $Bytes
    foreach ($token in $Tokens) {
        if ($text.IndexOf($token, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $token
        }
    }
}

function ConvertFrom-FourCcBytes {
    param([byte[]]$Bytes)

    if ($Bytes.Count -lt 4) {
        return ""
    }
    -join ([char]$Bytes[0], [char]$Bytes[1], [char]$Bytes[2], [char]$Bytes[3])
}

function Count-SmbiosTables {
    param([byte[]]$Bytes)

    if ($Bytes.Count -lt 12) {
        return 0
    }

    $length = [BitConverter]::ToUInt32($Bytes, 4)
    $offset = 8
    $end = [Math]::Min($Bytes.Count, $offset + $length)
    $count = 0

    while ($offset + 4 -le $end) {
        $tableType = $Bytes[$offset]
        $tableLength = $Bytes[$offset + 1]
        if ($tableLength -lt 4 -or $offset + $tableLength -gt $end) {
            break
        }

        $count++
        $cursor = $offset + $tableLength
        while ($cursor + 1 -lt $end) {
            if ($Bytes[$cursor] -eq 0 -and $Bytes[$cursor + 1] -eq 0) {
                $cursor += 2
                break
            }
            $cursor++
        }

        if ($tableType -eq 127) {
            break
        }
        $offset = $cursor
    }

    $count
}

$firmwareSource = @"
using System;
using System.Runtime.InteropServices;

public static class FirmwareNative {
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern uint EnumSystemFirmwareTables(uint provider, byte[] buffer, uint size);

    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern uint GetSystemFirmwareTable(uint provider, uint table, byte[] buffer, uint size);

    public static uint FourCcBig(string text) {
        return ((uint)(byte)text[0] << 24) | ((uint)(byte)text[1] << 16) | ((uint)(byte)text[2] << 8) | (uint)(byte)text[3];
    }

    public static byte[] EnumTables(uint provider) {
        uint size = EnumSystemFirmwareTables(provider, null, 0);
        if (size == 0) {
            return new byte[0];
        }
        byte[] buffer = new byte[size];
        uint written = EnumSystemFirmwareTables(provider, buffer, size);
        if (written < buffer.Length) {
            Array.Resize(ref buffer, (int)written);
        }
        return buffer;
    }

    public static byte[] GetTable(uint provider, uint table) {
        uint size = GetSystemFirmwareTable(provider, table, null, 0);
        if (size == 0) {
            return new byte[0];
        }
        byte[] buffer = new byte[size];
        uint written = GetSystemFirmwareTable(provider, table, buffer, size);
        if (written < buffer.Length) {
            Array.Resize(ref buffer, (int)written);
        }
        return buffer;
    }
}
"@

try {
    Add-Type -TypeDefinition $firmwareSource -ErrorAction Stop
} catch {
    $script:FirmwareLoadError = $_.Exception.Message
}

Write-TextReport "00-session.txt" {
    "timestamp=$((Get-Date).ToString('o'))"
    "computer=$env:COMPUTERNAME"
    "user=$([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
    "powershell=$($PSVersionTable.PSVersion)"
    "output_dir=$OutputDir"
}

$qemuRegistryValues = @(
    @{ path = "HKLM\HARDWARE\DEVICEMAP\Scsi\Scsi Port 0\Scsi Bus 0\Target Id 0\Logical Unit Id 0"; name = "Identifier"; needle = "QEMU" },
    @{ path = "HKLM\HARDWARE\Description\System"; name = "SystemBiosVersion"; needle = "QEMU" }
)

$registryKeys = @(
    "HKLM\SYSTEM\CurrentControlSet\Enum\PCI\VEN_1B36*",
    "HKLM\SYSTEM\CurrentControlSet\Enum\PCI\VEN_1AF4*",
    "HKLM\SYSTEM\ControlSet001\Services\vioscsi",
    "HKLM\SYSTEM\ControlSet001\Services\viostor",
    "HKLM\SYSTEM\ControlSet001\Services\VirtIO-FS Service",
    "HKLM\SYSTEM\ControlSet001\Services\VirtioSerial",
    "HKLM\SYSTEM\ControlSet001\Services\BALLOON",
    "HKLM\SYSTEM\ControlSet001\Services\BalloonService",
    "HKLM\SYSTEM\ControlSet001\Services\netkvm",
    "HKLM\SYSTEM\CurrentControlSet\Services\vioscsi",
    "HKLM\SYSTEM\CurrentControlSet\Services\viostor",
    "HKLM\SYSTEM\CurrentControlSet\Services\VirtIO-FS Service",
    "HKLM\SYSTEM\CurrentControlSet\Services\VirtioSerial",
    "HKLM\SYSTEM\CurrentControlSet\Services\BALLOON",
    "HKLM\SYSTEM\CurrentControlSet\Services\BalloonService",
    "HKLM\SYSTEM\CurrentControlSet\Services\netkvm",
    "HKLM\SOFTWARE\Microsoft\Virtual Machine\Guest\Parameters"
)

Write-JsonReport "01-registry-surface.json" {
    [ordered]@{
        qemuRegistryValues = foreach ($entry in $qemuRegistryValues) {
            Get-RegistryValueContains -Path $entry.path -Name $entry.name -Needle $entry.needle
        }
        qemuKvmRegistryKeys = foreach ($key in $registryKeys) {
            Test-RegistryKey $key
        }
    }
}

Write-JsonReport "02-process-file-directory-surface.json" {
    $processNames = @("qemu-ga", "vdagent", "vdservice")
    $drivers = @(
        "balloon.sys",
        "netkvm.sys",
        "pvpanic.sys",
        "viofs.sys",
        "viogpudo.sys",
        "vioinput.sys",
        "viorng.sys",
        "vioscsi.sys",
        "vioser.sys",
        "viostor.sys"
    )
    $directories = @(
        (Join-Path $env:ProgramFiles "qemu-ga"),
        (Join-Path $env:ProgramFiles "SPICE Guest Tools"),
        (Join-Path $env:ProgramFiles "Virtio-Win")
    )
    if (${env:ProgramFiles(x86)}) {
        $directories += (Join-Path ${env:ProgramFiles(x86)} "qemu-ga")
        $directories += (Join-Path ${env:ProgramFiles(x86)} "SPICE Guest Tools")
        $directories += (Join-Path ${env:ProgramFiles(x86)} "Virtio-Win")
    }

    [ordered]@{
        processes = foreach ($name in $processNames) {
            Get-Process -Name $name -ErrorAction SilentlyContinue |
                Select-Object ProcessName, Id, Path
        }
        driverFiles = foreach ($driver in $drivers) {
            $path = Join-Path $env:SystemRoot "System32\drivers\$driver"
            [ordered]@{
                path = $path
                exists = Test-Path $path
            }
        }
        directories = foreach ($directory in $directories) {
            [ordered]@{
                path = $directory
                exists = Test-Path $directory
            }
        }
    }
}

Write-JsonReport "03-firmware-table-surface.json" {
    $tokens = @("QEMU", "qemu", "BOCHS", "BXPC", "FWCF", "QEMU0002", "KVM", "Red Hat", "VirtIO", "VirtualBox", "VMware", "WAET", "WSMT")

    if ($script:FirmwareLoadError) {
        return [ordered]@{ error = $script:FirmwareLoadError }
    }

    $rsmbProvider = [FirmwareNative]::FourCcBig("RSMB")
    $acpiProvider = [FirmwareNative]::FourCcBig("ACPI")
    $smbios = [FirmwareNative]::GetTable($rsmbProvider, 0)
    $acpiNames = [FirmwareNative]::EnumTables($acpiProvider)

    $acpiTables = @()
    for ($i = 0; $i + 3 -lt $acpiNames.Count; $i += 4) {
        $nameBytes = @($acpiNames[$i], $acpiNames[$i + 1], $acpiNames[$i + 2], $acpiNames[$i + 3])
        $tableId = [BitConverter]::ToUInt32([byte[]]$nameBytes, 0)
        $table = [FirmwareNative]::GetTable($acpiProvider, $tableId)
        $signature = ConvertFrom-FourCcBytes ([byte[]]$nameBytes)
        $acpiTables += [ordered]@{
            signature = $signature
            tableIdHex = ("0x{0:x8}" -f $tableId)
            size = $table.Count
            tokens = @(Find-AsciiTokens -Bytes $table -Tokens $tokens)
            pmProfileByte45 = if ($signature -eq "PCAF" -and $table.Count -gt 45) { $table[45] } else { $null }
        }
    }

    [ordered]@{
        smbiosSize = $smbios.Count
        smbiosTableCount = Count-SmbiosTables $smbios
        smbiosTokens = @(Find-AsciiTokens -Bytes $smbios -Tokens $tokens)
        acpiRawNameBytes = ($acpiNames | ForEach-Object { "{0:x2}" -f $_ }) -join " "
        acpiTableCount = [int]($acpiNames.Count / 4)
        acpiTables = $acpiTables
        qemuFirmwareSmbiosWouldTrace = @((Find-AsciiTokens -Bytes $smbios -Tokens @("QEMU", "qemu"))).Count -gt 0
        qemuFirmwareAcpiWouldTrace = @($acpiTables | Where-Object { @($_.tokens | Where-Object { $_ -in @("QEMU", "qemu", "BOCHS", "BXPC", "FWCF", "QEMU0002") }).Count -gt 0 }).Count -gt 0
        waetPresent = @($acpiTables | Where-Object { $_.signature -eq "TEAW" -or $_.tokens -contains "WAET" }).Count -gt 0
        wsmtPresent = @($acpiTables | Where-Object { $_.signature -eq "TMSW" -or $_.tokens -contains "WSMT" }).Count -gt 0
        facpPmProfileUnspecified = @($acpiTables | Where-Object { $_.signature -eq "PCAF" -and $_.pmProfileByte45 -eq 0 }).Count -gt 0
    }
}

Write-JsonReport "04-wmi-physicality-surface.json" {
    function Count-Cim {
        param(
            [string]$Namespace,
            [string]$ClassName
        )

        $items = @(Get-CimInstance -Namespace $Namespace -ClassName $ClassName -ErrorAction SilentlyContinue)
        $sample = @($items | Select-Object -First 3 | ForEach-Object {
            $properties = [ordered]@{}
            $_.CimInstanceProperties |
                Where-Object { $null -ne $_.Value } |
                Select-Object -First 16 |
                ForEach-Object { $properties[$_.Name] = $_.Value }

            [ordered]@{
                cimClass = $_.CimClass.CimClassName
                properties = $properties
            }
        })

        [ordered]@{
            namespace = $Namespace
            className = $ClassName
            count = $items.Count
            sample = $sample
        }
    }

    [ordered]@{
        cimv2 = @(
            Count-Cim "root\cimv2" "Win32_Fan"
            Count-Cim "root\cimv2" "Win32_CacheMemory"
            Count-Cim "root\cimv2" "Win32_PhysicalMemory"
            Count-Cim "root\cimv2" "Win32_MemoryDevice"
            Count-Cim "root\cimv2" "Win32_MemoryArray"
            Count-Cim "root\cimv2" "Win32_VoltageProbe"
            Count-Cim "root\cimv2" "Win32_PortConnector"
            Count-Cim "root\cimv2" "Win32_SMBIOSMemory"
            Count-Cim "root\cimv2" "Win32_SystemSlot"
            Count-Cim "root\cimv2" "CIM_Sensor"
            Count-Cim "root\cimv2" "CIM_NumericSensor"
            Count-Cim "root\cimv2" "CIM_TemperatureSensor"
            Count-Cim "root\cimv2" "CIM_VoltageSensor"
            Count-Cim "root\cimv2" "CIM_PhysicalConnector"
            Count-Cim "root\cimv2" "CIM_Slot"
        )
        wmi = @(
            Count-Cim "root\WMI" "MSAcpi_ThermalZoneTemperature"
        )
    }
}

Write-TextReport "05-summary.txt" {
    "Al-Khaser-style surface inventory complete"
    "Output directory: $OutputDir"
    ""
    Get-ChildItem -Path $OutputDir -Force | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
}

Write-Output $OutputDir
