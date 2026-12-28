param([int[]]$Ports = @(8001))
$ErrorActionPreference = "SilentlyContinue"
foreach ($port in $Ports) {
    $connections = Get-NetTCPConnection -State Listen -LocalPort $port
    foreach ($connection in $connections) {
        $process = Get-Process -Id $connection.OwningProcess
        if ($process.ProcessName -match "python|uvicorn|dart|flutter") {
            Write-Host "Stopping $($process.ProcessName) PID $($process.Id) on port $port"
            Stop-Process -Id $process.Id -Force
        }
    }
}
