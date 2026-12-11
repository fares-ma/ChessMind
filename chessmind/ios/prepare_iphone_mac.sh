#!/usr/bin/env bash
set -euo pipefail

IOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$IOS_DIR/.." && pwd)"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: This script must run on macOS (MacBook) with Xcode installed." >&2
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "Error: Xcode CLI tools not found. Install Xcode from the App Store and run:" >&2
  echo "  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer" >&2
  echo "  sudo xcodebuild -runFirstLaunch" >&2
  exit 1
fi

if ! command -v flutter >/dev/null 2>&1; then
  echo "Error: Flutter SDK not found. Install Flutter >= 3.47.0 (recommend 3.50.1+)." >&2
  exit 1
fi

if ! command -v pod >/dev/null 2>&1; then
  echo "Error: CocoaPods ('pod') not found. Install via Homebrew:" >&2
  echo "  brew install cocoapods" >&2
  exit 1
fi

echo "==> Checking Flutter version (requires >= 3.47.0 / Dart >= 3.14.0)..."
flutter --version

# 1. Optional (recommended) Native Rust FFI build for real iPhone (ARM64)
if command -v cargo >/dev/null 2>&1 && command -v rustup >/dev/null 2>&1; then
  echo "==> Building native Rust FFI library (libchessmind_rs.a) for aarch64-apple-ios..."
  if ! rustup target list --installed | grep -q '^aarch64-apple-ios$'; then
    rustup target add aarch64-apple-ios
  fi
  (cd "$APP_DIR/native/chessmind_rs" && cargo build --release --target aarch64-apple-ios)

  RUST_LDFLAGS='OTHER_LDFLAGS[sdk=iphoneos*] = $(inherited) -Wl,-force_load,$(SRCROOT)/../native/chessmind_rs/target/aarch64-apple-ios/release/libchessmind_rs.a'
  RUST_DEADCODE='DEAD_CODE_STRIPPING[sdk=iphoneos*] = NO'
  for cfg in "$IOS_DIR/Flutter/Debug.xcconfig" "$IOS_DIR/Flutter/Release.xcconfig"; do
    if ! grep -q 'DEAD_CODE_STRIPPING\[sdk=iphoneos\*\]' "$cfg"; then
      printf '\n%s\n' "$RUST_DEADCODE" >> "$cfg"
    fi
    if ! grep -q 'libchessmind_rs\.a' "$cfg"; then
      printf '%s\n' "$RUST_LDFLAGS" >> "$cfg"
    fi
  done
  echo "    Rust FFI linked for iphoneos Debug & Release builds."
else
  echo ""
  echo "WARNING: Rust ('cargo' / 'rustup') not found on this MacBook."
  echo "  The app will still build and run using the pure-Dart fallback,"
  echo "  but native Rust speed (cache, bitboard coach, PGN analytics, Rust Boss) will be disabled."
  echo "  To enable Rust FFI, install Rust and re-run this script:"
  echo "    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh && rustup target add aarch64-apple-ios"
  echo ""
fi

# 2. Enable 94 MB Stockfish Big NNUE asset for standalone iOS builds
echo "==> Enabling Stockfish Big NNUE (assets/engine/) in pubspec.yaml..."
python3 - "$APP_DIR/pubspec.yaml" <<'PY'
import sys
path = sys.argv[1]
text = open(path, "r", encoding="utf-8").read()
old = "- path: assets/engine/\n      flavors:\n        - full"
new = "- assets/engine/"
if old in text:
    open(path, "w", encoding="utf-8", newline="\n").write(text.replace(old, new, 1))
    print("    Patched pubspec.yaml to include assets/engine/ for iOS.")
elif new in text:
    print("    pubspec.yaml already includes assets/engine/.")
else:
    print("    WARNING: Could not locate assets/engine/ flavor block in pubspec.yaml.")
PY

# 3. Fetch Dart packages & CocoaPods
echo "==> Running flutter pub get..."
(cd "$APP_DIR" && flutter pub get)

echo "==> Installing CocoaPods dependencies (internet required)..."
(cd "$IOS_DIR" && pod install --repo-update)

echo ""
echo "================================================================="
echo "ChessMind iOS workspace is ready!"
echo "Next steps to run on your real iPhone:"
echo "  1. Connect your iPhone via USB and enable Settings -> Privacy & Security -> Developer Mode."
echo "  2. Open Xcode workspace (NEVER Runner.xcodeproj):"
echo "       open \"$IOS_DIR/Runner.xcworkspace\""
echo "  3. In Xcode: Runner project -> Runner target -> Signing & Capabilities:"
echo "       - Keep 'Automatically manage signing' checked"
echo "       - Select your Apple ID / Team"
echo "       - If Personal Team reports a Bundle ID collision, change com.chessmind.chessmind to e.g. com.<yourname>.chessmind"
echo "  4. Select your iPhone at the top bar and press Run (Cmd+R), or run from terminal:"
echo "       cd \"$APP_DIR\" && flutter run --release"
echo "  5. On first install with a Personal Apple ID, trust the developer profile on iPhone:"
echo "       Settings -> General -> VPN & Device Management"
echo "================================================================="
