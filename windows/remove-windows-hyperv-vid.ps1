param(
    [string]$OutputDir = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\hyperv-vid-remove",
    [switch]$Apply
)

$ErrorActionPreference = "Continue"
$InstanceId = "ROOT\VID\0000"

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

function Get-HypervVidDevice {
    Get-PnpDevice -InstanceId $InstanceId -ErrorAction SilentlyContinue |
        Select-Object Status, Present, Class, FriendlyName, InstanceId, Manufacturer, Service, Problem
}

Write-TextReport "01-before-get-pnp-device.txt" {
    Get-HypervVidDevice | Format-List
}

Write-TextReport "02-before-pnputil-enum.txt" {
    pnputil.exe /enum-devices /instanceid $InstanceId /services /drivers /properties
}

Write-TextReport "03-before-vid-service-registry.txt" {
    reg query "HKLM\SYSTEM\CurrentControlSet\Services\Vid" /s
}

$before = Get-HypervVidDevice
$removeExitCode = $null

if ($Apply) {
    Write-TextReport "04-remove-device.txt" {
        pnputil.exe /remove-device $InstanceId
        $script:removeExitCode = $LASTEXITCODE
        "pnputil exit code: $script:removeExitCode"
    }
} else {
    "dry run: no removal attempted" |
        Set-Content -Encoding UTF8 -Path (Join-Path $OutputDir "04-remove-device.txt")
}

Write-TextReport "05-after-get-pnp-device.txt" {
    Get-HypervVidDevice | Format-List
}

Write-TextReport "06-after-pnputil-enum.txt" {
    pnputil.exe /enum-devices /instanceid $InstanceId /services /drivers /properties
}

$after = Get-HypervVidDevice
$summary = [ordered]@{
    instanceId = $InstanceId
    applied = [bool]$Apply
    beforePresent = [bool]$before
    beforeStatus = if ($before) { $before.Status } else { $null }
    beforeFriendlyName = if ($before) { $before.FriendlyName } else { $null }
    removeExitCode = $removeExitCode
    afterPresent = [bool]$after
    afterStatus = if ($after) { $after.Status } else { $null }
    afterFriendlyName = if ($after) { $after.FriendlyName } else { $null }
    outputDir = (Resolve-Path $OutputDir).Path
}

$summary |
    ConvertTo-Json -Depth 5 |
    Set-Content -Encoding UTF8 -Path (Join-Path $OutputDir "summary.json")

$summary | ConvertTo-Json -Depth 5
