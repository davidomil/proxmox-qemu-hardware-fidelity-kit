param(
    [string]$InstallDir = "$env:USERPROFILE\Tools\pafish",
    [string]$OutputDir = "$env:USERPROFILE\Tools\hardware-fidelity-inventory\pafish-manual"
)

$ErrorActionPreference = "Stop"

$downloads = @(
    [ordered]@{
        Name = "pafish64.exe"
        Url = "https://github.com/a0rtega/pafish/releases/download/v0.6/pafish64.exe"
    },
    [ordered]@{
        Name = "pafish.exe"
        Url = "https://github.com/a0rtega/pafish/releases/download/v0.6/pafish.exe"
    }
)

New-Item -ItemType Directory -Force -Path $InstallDir, $OutputDir | Out-Null

$defenderResult = [ordered]@{
    attempted = $true
    success = $false
    message = $null
}

try {
    Add-MpPreference -ExclusionPath $InstallDir -ErrorAction Stop
    $defenderResult.success = $true
} catch {
    $defenderResult.message = $_.Exception.Message
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$files = foreach ($download in $downloads) {
    $target = Join-Path $InstallDir $download.Name
    Invoke-WebRequest -Uri $download.Url -OutFile $target -UseBasicParsing
    Unblock-File -Path $target -ErrorAction SilentlyContinue
    $item = Get-Item $target
    $hash = Get-FileHash $target -Algorithm SHA256
    [ordered]@{
        name = $download.Name
        url = $download.Url
        path = $item.FullName
        length = $item.Length
        lastWriteTimeUtc = $item.LastWriteTimeUtc.ToString("o")
        sha256 = $hash.Hash
    }
}

$metadata = [ordered]@{
    installDir = (Resolve-Path $InstallDir).Path
    outputDir = (Resolve-Path $OutputDir).Path
    defenderExclusion = $defenderResult
    files = @($files)
}

$metadata | ConvertTo-Json -Depth 5 |
    Set-Content -Encoding UTF8 -Path (Join-Path $OutputDir "pafish-install.json")

$pafish64 = Join-Path $InstallDir "pafish64.exe"
Push-Location $OutputDir
try {
    Stop-Process -Name "pafish64" -Force -ErrorAction SilentlyContinue
    Remove-Item ".\pafish64-ssh-output.txt", ".\pafish.log", ".\hi_*" -Force -ErrorAction SilentlyContinue
    "" | & $pafish64 *> ".\pafish64-ssh-output.txt"
    $LASTEXITCODE | Set-Content -Encoding ASCII -Path ".\pafish64-exit-code.txt"
} finally {
    Pop-Location
}

$metadata | ConvertTo-Json -Depth 5
