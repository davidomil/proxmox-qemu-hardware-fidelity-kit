param(
    [string]$OutputDir = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\vm-residue-cleanup",
    [switch]$Apply
)

$ErrorActionPreference = "Stop"

$devicePatterns = @(
    "QEMU",
    "VirtIO",
    "Red Hat",
    "VEN_1AF4",
    "QEMU0002",
    "QEMUVGID",
    "QEMU_VIRTUAL_CPU",
    "VEN_QEMU",
    "VEN_RED_HAT",
    "PROD_VIRTIO",
    "SUBSYS_11001AF4"
)

$driverOriginalNames = @(
    "balloon.inf",
    "fwcfg.inf",
    "viofs.inf",
    "vioinput.inf",
    "viorng.inf",
    "vioscsi.inf",
    "vioser.inf",
    "viostor.inf",
    "netkvm.inf",
    "qemupciserial.inf",
    "viomem.inf"
)

function Test-MatchesPattern {
    param(
        [AllowNull()][string[]]$Values,
        [string[]]$Patterns
    )

    $text = ($Values | Where-Object { $_ }) -join " "
    foreach ($pattern in $Patterns) {
        if ($text -like "*$pattern*") {
            return $true
        }
    }
    return $false
}

function ConvertTo-DeviceRecord {
    param($Device)

    [ordered]@{
        Status = [string]$Device.Status
        Class = [string]$Device.Class
        FriendlyName = [string]$Device.FriendlyName
        InstanceId = [string]$Device.InstanceId
        Manufacturer = [string]$Device.Manufacturer
        Problem = [string]$Device.Problem
    }
}

function Invoke-PnPUtil {
    param([string[]]$Arguments)

    $output = & pnputil.exe @Arguments 2>&1
    [ordered]@{
        command = "pnputil.exe $($Arguments -join ' ')"
        exitCode = $LASTEXITCODE
        output = @($output)
    }
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$allDevices = @(Get-PnpDevice)
$presentResidue = @(
    Get-PnpDevice -PresentOnly |
        Where-Object {
            Test-MatchesPattern `
                -Values @($_.FriendlyName, $_.InstanceId, $_.Manufacturer, $_.Class) `
                -Patterns $devicePatterns
        } |
        ForEach-Object { ConvertTo-DeviceRecord $_ }
)

$candidateDevices = @(
    $allDevices |
        Where-Object {
            (Test-MatchesPattern `
                -Values @($_.FriendlyName, $_.InstanceId, $_.Manufacturer, $_.Class) `
                -Patterns $devicePatterns) -and
            ($_.Status -ne "OK" -or [string]$_.Problem -eq "CM_PROB_PHANTOM")
        } |
        ForEach-Object { ConvertTo-DeviceRecord $_ }
)

$driverBlocks = ((& pnputil.exe /enum-drivers) -join "`n") -split "(\r?\n){2,}"
$candidateDrivers = foreach ($block in $driverBlocks) {
    $published = [regex]::Match($block, "Published Name:\s+(.+)")
    $original = [regex]::Match($block, "Original Name:\s+(.+)")
    $provider = [regex]::Match($block, "Provider Name:\s+(.+)")
    if (-not $published.Success -or -not $original.Success) {
        continue
    }

    $originalName = $original.Groups[1].Value.Trim()
    if ($driverOriginalNames -contains $originalName) {
        [ordered]@{
            PublishedName = $published.Groups[1].Value.Trim()
            OriginalName = $originalName
            ProviderName = if ($provider.Success) { $provider.Groups[1].Value.Trim() } else { "" }
            Block = $block.Trim()
        }
    }
}
$candidateDrivers = @($candidateDrivers)

$plan = [ordered]@{
    timestamp = (Get-Date).ToString("o")
    computer = $env:COMPUTERNAME
    user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    mode = if ($Apply) { "apply" } else { "dry-run" }
    outputDir = $OutputDir
    activeResidueGuard = $presentResidue
    devicesToRemove = $candidateDevices
    driversToDelete = $candidateDrivers
}

$planPath = Join-Path $OutputDir "cleanup-plan.json"
$plan | ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 -Path $planPath

$operations = [System.Collections.Generic.List[object]]::new()
if ($Apply) {
    if ($presentResidue.Count -gt 0) {
        throw "Refusing to apply cleanup because matching residue is present/active. See $planPath"
    }

    foreach ($device in $candidateDevices) {
        $operations.Add((Invoke-PnPUtil -Arguments @("/remove-device", $device.InstanceId)))
    }

    foreach ($driver in $candidateDrivers) {
        $operations.Add((Invoke-PnPUtil -Arguments @("/delete-driver", $driver.PublishedName, "/uninstall", "/force")))
    }
}

$operationsPath = Join-Path $OutputDir "cleanup-operations.json"
$operations | ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 -Path $operationsPath

[ordered]@{
    plan = $planPath
    operations = $operationsPath
    activeResidueGuardCount = $presentResidue.Count
    deviceRemovalCount = $candidateDevices.Count
    driverDeletionCount = $candidateDrivers.Count
    applied = [bool]$Apply
} | ConvertTo-Json -Depth 4
