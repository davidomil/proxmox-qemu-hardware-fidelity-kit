param(
    [string]$OutputDir = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\hyperv-vbs-inspect"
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
        & $Body | ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 -Path $path
    } catch {
        @{ error = $_.Exception.Message } | ConvertTo-Json | Set-Content -Encoding UTF8 -Path $path
    }
}

Write-TextReport "01-pnp-hyperv.txt" {
    Get-PnpDevice |
        Where-Object {
            $_.FriendlyName -like "*Hyper-V*" -or
            $_.InstanceId -like "ROOT\VID*" -or
            $_.Service -like "*Vid*" -or
            $_.Service -like "*Vmbus*"
        } |
        Sort-Object Present, Status, Class, FriendlyName |
        Select-Object Status, Present, Class, FriendlyName, InstanceId, Manufacturer, Service, Problem |
        Format-List
}

Write-TextReport "02-bcdedit.txt" {
    bcdedit /enum all
}

Write-TextReport "03-systeminfo.txt" {
    systeminfo
}

Write-TextReport "04-optional-features.txt" {
    Get-WindowsOptionalFeature -Online |
        Where-Object {
            $_.FeatureName -match "Hyper-V|VirtualMachinePlatform|HypervisorPlatform|Containers|Windows-Defender-ApplicationGuard|Microsoft-Windows-Subsystem-Linux|Client-DeviceLockdown"
        } |
        Sort-Object FeatureName |
        Select-Object FeatureName, State |
        Format-Table -AutoSize
}

Write-JsonReport "05-deviceguard.json" {
    Get-CimInstance -Namespace root/Microsoft/Windows/DeviceGuard -ClassName Win32_DeviceGuard |
        Select-Object SecurityServicesConfigured, SecurityServicesRunning, VirtualizationBasedSecurityStatus, RequiredSecurityProperties, AvailableSecurityProperties, CodeIntegrityPolicyEnforcementStatus, UsermodeCodeIntegrityPolicyEnforcementStatus
}

Write-TextReport "06-hyperv-services.txt" {
    Get-Service |
        Where-Object {
            $_.Name -match "^(hv|vm|vid|vmbus|vmcompute|vmms|vmic|hns)" -or
            $_.DisplayName -match "Hyper-V|Virtual Machine|Virtualization|Host Network Service"
        } |
        Sort-Object Name |
        Select-Object Name, DisplayName, Status, StartType |
        Format-Table -AutoSize
}

Write-TextReport "07-vbs-registry.txt" {
    reg query "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard" /s
    reg query "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" /v LsaCfgFlags
    reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard" /s
    reg query "HKLM\SYSTEM\CurrentControlSet\Control\CI\Config" /s
}

Write-Output $OutputDir
