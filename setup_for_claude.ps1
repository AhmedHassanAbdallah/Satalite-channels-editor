$ErrorActionPreference = "Stop"
Write-Host ">>> Initializing Flutter Android/iOS platform folders..."
flutter create --org com.arzoqi --project-name arzoqi_sat --platforms=android,ios .
Write-Host ">>> Fetching dependencies..."
flutter pub get
Write-Host ">>> Running static analyzer..."
flutter analyze
Write-Host ">>> Running unit tests..."
flutter test
Write-Host ">>> READY! You can now run: flutter run"
