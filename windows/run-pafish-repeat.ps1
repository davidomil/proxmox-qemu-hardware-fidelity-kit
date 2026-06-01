param(
    [string]$PafishPath = "C:\Tools\pafish\pafish64.exe",
    [string]$OutputDir = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\pafish-repeat",
    [int]$Runs = 5,
    [int]$TimeoutSeconds = 90,
    [int]$ExitGraceSeconds = 2
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $PafishPath)) {
    throw "Pafish executable not found: $PafishPath"
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$summary = for ($i = 1; $i -le $Runs; $i++) {
    $runDir = Join-Path $OutputDir ("run-{0:D2}" -f $i)
    New-Item -ItemType Directory -Force -Path $runDir | Out-Null

    Push-Location $runDir
    try {
        Remove-Item ".\pafish-run.txt", ".\pafish.log", ".\hi_*" -Force -ErrorAction SilentlyContinue

        $command = 'echo.|"{0}" > ".\pafish-run.txt" 2>&1' -f $PafishPath
        $process = Start-Process -FilePath $env:ComSpec `
            -ArgumentList @('/d', '/c', $command) `
            -WindowStyle Hidden `
            -PassThru

        $started = Get-Date
        $logEnded = $false
        $timedOut = $false
        $terminatedAfterLogEnd = $false

        while (-not $process.WaitForExit(250)) {
            $logEnded =
                ((Test-Path ".\pafish.log") -and
                    (Select-String -Path ".\pafish.log" -SimpleMatch "[pafish] End" -Quiet)) -or
                ((Test-Path ".\pafish-run.txt") -and
                    (Select-String -Path ".\pafish-run.txt" -SimpleMatch "Pafish has finished analyzing the system" -Quiet))

            if ($logEnded) {
                Start-Sleep -Seconds $ExitGraceSeconds
                if (-not $process.HasExited) {
                    & taskkill.exe /F /T /PID $process.Id *> $null
                    $terminatedAfterLogEnd = $true
                }
                break
            }

            if (((Get-Date) - $started).TotalSeconds -ge $TimeoutSeconds) {
                $timedOut = $true
                & taskkill.exe /F /T /PID $process.Id *> $null
                break
            }
        }

        if (-not $process.HasExited) {
            $process.WaitForExit(5000) | Out-Null
        }

        $exitCode = if ($process.HasExited) { $process.ExitCode } else { -1 }
    } finally {
        Pop-Location
    }

    $logPath = Join-Path $runDir "pafish.log"
    $log = if (Test-Path $logPath) {
        Get-Content -Raw -Path $logPath
    } else {
        ""
    }
    $runText = if (Test-Path (Join-Path $runDir "pafish-run.txt")) {
        Get-Content -Raw -Path (Join-Path $runDir "pafish-run.txt")
    } else {
        ""
    }
    $evidence = (@($log, $runText) | Where-Object { $_ }) -join "`n"

    $logEnded = ($evidence -match "\[pafish\] End") -or
        ($evidence -match "Pafish has finished analyzing the system")

    [pscustomobject]@{
        run = $i
        directory = $runDir
        exitCode = $exitCode
        logEnded = $logEnded
        timedOut = $timedOut
        terminatedAfterLogEnd = $terminatedAfterLogEnd
        rdtscForceVmExit = $evidence -match "forcing VM exit .*traced|traced by checking the difference between CPU timestamp counters \(rdtsc\) forcing VM exit"
        rdtscPlain = $evidence -match "timestamp counters \(rdtsc\) \.\.\. traced|traced by checking the difference between CPU timestamp counters \(rdtsc\)(?! forcing)"
        qemu = $evidence -match "Qemu.*traced|traced.*Qemu"
        bochs = $evidence -match "Bochs.*traced|traced.*Bochs"
        virtualBox = $evidence -match "VirtualBox.*traced|traced.*VirtualBox"
        vmware = $evidence -match "VMware.*traced|traced.*VMware"
        interaction = $evidence -match "mouse|dialog"
        log = ($evidence -split "`r?`n" | Where-Object { $_ }) -join " | "
    }
}

$summaryPath = Join-Path $OutputDir "summary.json"
$summary | ConvertTo-Json -Depth 4 | Set-Content -Encoding UTF8 -Path $summaryPath
$summary | Format-Table -AutoSize
Write-Host "summary=$summaryPath"
