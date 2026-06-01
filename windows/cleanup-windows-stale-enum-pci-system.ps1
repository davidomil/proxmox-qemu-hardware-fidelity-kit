param(
    [string]$OutputDir = "$env:USERPROFILE\Tools\al-khaser-residue-cleanup\system-enum-delete"
)

$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

function ConvertTo-RegistryProviderPath {
    param([string]$Path)

    $normalized = $Path -replace "^HKLM\\", "HKEY_LOCAL_MACHINE\"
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

function Invoke-RegExe {
    param([string[]]$Arguments)

    $output = & reg.exe @Arguments 2>&1 | Out-String -Width 4096
    [ordered]@{
        arguments = $Arguments
        exitCode = $LASTEXITCODE
        output = $output
    }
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

$patterns = @(
    "HKLM\SYSTEM\CurrentControlSet\Enum\PCI\VEN_1B36*",
    "HKLM\SYSTEM\CurrentControlSet\Enum\PCI\VEN_1AF4*"
)

$matches = foreach ($pattern in $patterns) {
    foreach ($match in Find-RegistryPattern $pattern) {
        [ordered]@{
            pattern = $pattern
            psChildName = $match.PSChildName
            name = $match.Name
        }
    }
}

$exports = @()
$deletes = @()
$guardPassed = $presentGuard.Count -eq 0

if ($guardPassed) {
    foreach ($match in $matches) {
        $safeName = ($match.psChildName -replace "[^A-Za-z0-9_.-]", "_")
        $exportPath = Join-Path $OutputDir "system-registry-$safeName.reg"
        $exports += Invoke-RegExe @("export", $match.name, $exportPath, "/y")
        $deletes += Invoke-RegExe @("delete", $match.name, "/f")
    }
}

$result = [ordered]@{
    timestamp = (Get-Date).ToString("o")
    user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    guardPassed = $guardPassed
    presentGuard = $presentGuard
    matches = $matches
    exports = $exports
    deletes = $deletes
}

$result | ConvertTo-Json -Depth 12 | Set-Content -Encoding UTF8 -Path (Join-Path $OutputDir "system-cleanup-result.json")
$result | ConvertTo-Json -Depth 12
