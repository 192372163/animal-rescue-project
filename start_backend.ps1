param([int]$Port = 8001)
$ErrorActionPreference = "Stop"
Set-Location "$PSScriptRoot\backend"
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw "Python 3.12 is required but was not found on PATH."
}
if (-not (Get-Command uvicorn -ErrorAction SilentlyContinue)) {
    throw "Uvicorn is not installed. Run: python -m pip install -r requirements.txt"
}
if (-not (Test-Path ".env")) { Copy-Item ".env.example" ".env" }
Write-Host "Starting PawSOS API on http://127.0.0.1:$Port"
python -m uvicorn app.main:app --host 127.0.0.1 --port $Port --reload

