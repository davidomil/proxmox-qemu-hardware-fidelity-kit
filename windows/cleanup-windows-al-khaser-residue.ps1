param(
    [string]$OutputDir = "$env:USERPROFILE\Tools\al-khaser-residue-cleanup\latest",
    [switch]$Apply
)

$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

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
    @(Get-ChildItem -Path $parent -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -like $childPattern })
}

function Export-RegistryKey {
    param(
        [string]$RegistryName,
        [string]$FileName
    )

    $target = Join-Path $OutputDir $FileName
    & reg.exe export $RegistryName $target /y | Out-Null
    [ordered]@{
        key = $RegistryName
        file = $target
        exitCode = $LASTEXITCODE
    }
}

function Remove-RegistryKey {
    param([string]$RegistryName)

    $output = & reg.exe delete "$RegistryName" /f 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "reg.exe delete failed with exit code $LASTEXITCODE`: $($output -join "`n")"
    }
    $output
}

function Invoke-CleanupCommand {
    param(
        [string]$Name,
        [scriptblock]$Command
    )

    try {
        $output = & $Command 2>&1 | Out-String -Width 4096
        [ordered]@{
            name = $Name
            ok = $true
            output = $output
        }
    } catch {
        [ordered]@{
            name = $Name
            ok = $false
            output = $_.Exception.Message
        }
    }
}

$session = [ordered]@{
    timestamp = (Get-Date).ToString("o")
    computer = $env:COMPUTERNAME
    user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    applied = [bool]$Apply
}

$presentGuard = @(
    Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object {
            $_.InstanceId -like "PCI\VEN_1B36*" -or
            $_.InstanceId -like "PCI\VEN_1AF4*" -or
            $_.FriendlyName -like "*VirtIO*" -or
            $_.FriendlyName -like "*Red Hat*" -or
            $_.Manufacturer -like "*Red Hat*"
        } |
        Select-Object Status, Class, FriendlyName, InstanceId, Manufacturer
)

$registryPatterns = @(
    "HKLM\SYSTEM\CurrentControlSet\Enum\PCI\VEN_1B36*",
    "HKLM\SYSTEM\CurrentControlSet\Enum\PCI\VEN_1AF4*"
)

$registryMatches = foreach ($pattern in $registryPatterns) {
    foreach ($match in Find-RegistryPattern $pattern) {
        [ordered]@{
            pattern = $pattern
            psChildName = $match.PSChildName
            name = $match.Name
        }
    }
}

$serviceNames = @("BalloonService")
$services = foreach ($serviceName in $serviceNames) {
    $service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
    $config = & sc.exe qc $serviceName 2>&1 | Out-String -Width 4096
    [ordered]@{
        name = $serviceName
        exists = $null -ne $service
        status = if ($service) { $service.Status.ToString() } else { $null }
        config = $config
    }
}

$directories = @(
    "C:\Program Files\Virtio-Win",
    "C:\Program Files (x86)\Virtio-Win"
)

$directoryMatches = foreach ($directory in $directories) {
    if (Test-Path $directory) {
        $items = @(Get-ChildItem -Path $directory -Recurse -Force -ErrorAction SilentlyContinue)
        [ordered]@{
            path = $directory
            exists = $true
            itemCount = $items.Count
            totalBytes = ($items | Measure-Object -Property Length -Sum).Sum
        }
    }
}

$exports = @()
$actions = @()
$guardPassed = $presentGuard.Count -eq 0

if ($Apply -and $guardPassed) {
    foreach ($match in $registryMatches) {
        $safeName = ($match.psChildName -replace "[^A-Za-z0-9_.-]", "_")
        $exports += Export-RegistryKey -RegistryName $match.name -FileName "registry-$safeName.reg"
        $actions += Invoke-CleanupCommand "delete registry $($match.name)" {
            Remove-RegistryKey $match.name
        }
    }

    foreach ($service in $services | Where-Object { $_.exists }) {
        $actions += Invoke-CleanupCommand "stop service $($service.name)" {
            & sc.exe stop $service.name
        }
        Start-Sleep -Seconds 2
        $actions += Invoke-CleanupCommand "delete service $($service.name)" {
            & sc.exe delete $service.name
        }
    }

    foreach ($directory in $directoryMatches) {
        $actions += Invoke-CleanupCommand "remove directory $($directory.path)" {
            Remove-Item -LiteralPath $directory.path -Recurse -Force
        }
    }
}

$result = [ordered]@{
    session = $session
    guardPassed = $guardPassed
    presentGuard = $presentGuard
    registryMatches = $registryMatches
    services = $services
    directoryMatches = $directoryMatches
    exports = $exports
    actions = $actions
}

$result | ConvertTo-Json -Depth 12 | Set-Content -Encoding UTF8 -Path (Join-Path $OutputDir "cleanup-result.json")
$result | ConvertTo-Json -Depth 12
