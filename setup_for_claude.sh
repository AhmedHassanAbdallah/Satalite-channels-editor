#!/usr/bin/env bash
set -euo pipefail
echo ">>> Initializing Flutter Android/iOS platform folders..."
flutter create --org com.arzoqi --project-name arzoqi_sat --platforms=android,ios .
echo ">>> Fetching dependencies..."
flutter pub get
echo ">>> Running static analyzer..."
flutter analyze
echo ">>> Running unit tests..."
flutter test
echo ">>> READY! You can now run: flutter run"
