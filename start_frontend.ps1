param(
    [string]$ApiUrl = "http://127.0.0.1:8001",
    [string]$FirebaseVapidKey = [Environment]::GetEnvironmentVariable(
        "PAWSOS_FIREBASE_VAPID_KEY",
        "User"
    ),
    [string]$MapProviderUrl = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "Flutter is not installed or is not on PATH."
}
flutter pub get
flutter run -d web-server --release --web-hostname=127.0.0.1 --web-port=3000 --dart-define="PAWSOS_API_BASE_URL=$ApiUrl" --dart-define=PAWSOS_FIREBASE_CONFIGURED=true --dart-define="PAWSOS_FIREBASE_VAPID_KEY=$FirebaseVapidKey" --dart-define="PAWSOS_MAP_PROVIDER_URL=$MapProviderUrl"

