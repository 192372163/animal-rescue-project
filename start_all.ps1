param(
    [int]$Port = 8001,
    [string]$FirebaseVapidKey = [Environment]::GetEnvironmentVariable(
        "PAWSOS_FIREBASE_VAPID_KEY",
        "User"
    ),
    [string]$MapProviderUrl = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$healthUrl = "http://127.0.0.1:$Port/health"
$healthy = $false
try {
    $existing = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2
    $healthy = $existing.status -eq "ok"
} catch {}
if (-not $healthy) {
    $backendScript = Join-Path $PSScriptRoot "start_backend.ps1"
    $backendArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$backendScript`" -Port $Port"
    $backend = Start-Process -FilePath "powershell.exe" -ArgumentList $backendArguments -PassThru
}
$deadline = (Get-Date).AddSeconds(60)
do {
    Start-Sleep -Milliseconds 500
    try {
        $response = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2
        if ($response.status -eq "ok") { break }
    } catch {}
} while ((Get-Date) -lt $deadline)
if ((Get-Date) -ge $deadline) {
    Write-Error "Backend did not become healthy at $healthUrl"
    exit 1
}
Write-Host "Backend healthy at $healthUrl"
& "$PSScriptRoot\start_frontend.ps1" -ApiUrl "http://127.0.0.1:$Port" -FirebaseVapidKey $FirebaseVapidKey -MapProviderUrl $MapProviderUrl

