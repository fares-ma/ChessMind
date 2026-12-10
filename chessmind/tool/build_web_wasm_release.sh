#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

FLUTTER_BIN="$(command -v flutter)"
FLUTTER_SDK="$(cd "$(dirname "$FLUTTER_BIN")/.." && pwd)"
WEB_SDK="$FLUTTER_SDK/bin/cache/flutter_web_sdk"

echo "[1/4] Syncing Flutter web bundle & assets..."
flutter build bundle --release --no-pub

echo "[2/4] Compiling Release Wasm via Flutter dart2wasm..."
set +e
flutter build web --wasm --no-pub >/tmp/flutter_wasm_build.log 2>&1
set -e

WASM_DIR=""
for d in $(ls -1dt .dart_tool/flutter_build/*/ 2>/dev/null); do
  if [ -f "${d}main.dart.wasm" ] && [ -f "${d}main.dart.mjs" ]; then
    size=$(wc -c < "${d}main.dart.wasm")
    if [ "$size" -lt 10485760 ]; then
      WASM_DIR="${d%/}"
      break
    fi
  fi
done

if [ -z "$WASM_DIR" ]; then
  cat /tmp/flutter_wasm_build.log
  echo "Release main.dart.wasm not produced." >&2
  exit 1
fi

OUT_DIR="$ROOT_DIR/build/web"
mkdir -p "$OUT_DIR/canvaskit"
cp -R "$ROOT_DIR/web/"* "$OUT_DIR/"
rm -rf "$OUT_DIR/assets"
cp -R "$ROOT_DIR/build/flutter_assets" "$OUT_DIR/assets"
cp -R "$WEB_SDK/canvaskit/"* "$OUT_DIR/canvaskit/"
cp "$WEB_SDK/flutter_js/flutter.js" "$OUT_DIR/flutter.js"
cp "$WASM_DIR/main.dart.wasm" "$OUT_DIR/main.dart.wasm"
cp "$WASM_DIR/main.dart.mjs" "$OUT_DIR/main.dart.mjs"
[ -f "$WASM_DIR/main.dart.support.js" ] && cp "$WASM_DIR/main.dart.support.js" "$OUT_DIR/main.dart.support.js"
rm -f "$OUT_DIR/main.dart.js"
find "$OUT_DIR" -type f -name '*.map' -delete
find "$OUT_DIR/assets" -type f \( -name 'chessmind_local.db.gz' -o -name 'chessmind_opening_book.bin.gz' \) -delete

sha() { sha256sum "$1" | awk '{print $1}'; }
ENGINE_REV="$(cat "$FLUTTER_SDK/bin/internal/engine.version" 2>/dev/null || echo '4d35714800b9266b6693a58e1225ecd7e9e45ed7')"
APP_VER="$(grep -E '^version:' "$ROOT_DIR/pubspec.yaml" | awk '{print $2}' | cut -d+ -f1)"
BUILD_NUM="$(grep -E '^version:' "$ROOT_DIR/pubspec.yaml" | awk '{print $2}' | cut -d+ -f2)"

cat "$OUT_DIR/flutter.js" > "$OUT_DIR/flutter_bootstrap.js"
cat >> "$OUT_DIR/flutter_bootstrap.js" <<EOF

if (!window._flutter) { window._flutter = {}; }
_flutter.buildConfig = {"engineRevision":"${ENGINE_REV}","wasmHashes":{"main.dart.wasm":"$(sha "$OUT_DIR/main.dart.wasm")","canvaskit.wasm":"$(sha "$OUT_DIR/canvaskit/canvaskit.wasm")","chromium/canvaskit.wasm":"$(sha "$OUT_DIR/canvaskit/chromium/canvaskit.wasm")","skwasm.wasm":"$(sha "$OUT_DIR/canvaskit/skwasm.wasm")","skwasm_heavy.wasm":"$(sha "$OUT_DIR/canvaskit/skwasm_heavy.wasm")","webparagraph/canvaskit.wasm":"$(sha "$OUT_DIR/canvaskit/webparagraph/canvaskit.wasm")","wimp.wasm":"$(sha "$OUT_DIR/canvaskit/wimp.wasm")"},"builds":[{"compileTarget":"dart2wasm","renderer":"skwasm","mainWasmPath":"main.dart.wasm","jsSupportRuntimePath":"main.dart.mjs"}]};
_flutter.loader.load();
EOF

printf '{"app_name":"chessmind","version":"%s","build_number":"%s","package_name":"chessmind"}' "$APP_VER" "$BUILD_NUM" > "$OUT_DIR/version.json"
echo "SUCCESS: Production Wasm Release built -> $OUT_DIR"
