param(
    [string]$CleanupScript = "$env:USERPROFILE\Tools\cleanup-windows-stale-enum-pci-system.ps1",
    [string]$OutputDir = "$env:USERPROFILE\Tools\al-khaser-residue-cleanup\system-enum-delete",
    [string]$TaskName = "QemuAdStaleEnumCleanup"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $CleanupScript)) {
    throw "cleanup script not found: $CleanupScript"
}

$argument = "-NoProfile -ExecutionPolicy Bypass -File `"$CleanupScript`" -OutputDir `"$OutputDir`""
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argument
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(10)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -User "SYSTEM" -RunLevel Highest -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName

$deadline = (Get-Date).AddSeconds(60)
do {
    Start-Sleep -Seconds 2
    $task = Get-ScheduledTask -TaskName $TaskName
    $info = Get-ScheduledTaskInfo -TaskName $TaskName
} while ($task.State -ne "Ready" -and (Get-Date) -lt $deadline)

$resultPath = Join-Path $OutputDir "system-cleanup-result.json"
[ordered]@{
    taskName = $TaskName
    state = $task.State.ToString()
    lastTaskResult = $info.LastTaskResult
    outputDir = $OutputDir
    resultPath = $resultPath
    resultExists = Test-Path $resultPath
} | ConvertTo-Json -Depth 4

Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
