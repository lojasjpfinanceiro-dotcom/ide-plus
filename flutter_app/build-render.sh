#!/usr/bin/env bash
# Optional Render build command after the pilot is approved: bash flutter_app/build-render.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUTTER_VERSION=3.38.9
SDK="${FLUTTER_SDK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/ide-plus/flutter-$FLUTTER_VERSION}"
if [ ! -x "$SDK/bin/flutter" ]; then
  mkdir -p "$(dirname "$SDK")"
  git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$SDK"
fi
export PATH="$SDK/bin:$PATH"
export CI=true
flutter --version
cd "$ROOT/flutter_app"
flutter create --platforms=web --project-name ide_plus_flutter --no-pub .
python3 brand_icons.py web
mkdir -p assets/fonts
FONT=$(find "$SDK" -type f -name 'Roboto-Regular.ttf' -print -quit)
if [ -n "$FONT" ]; then cp "$FONT" assets/fonts/Roboto-Regular.ttf; else curl -fL --retry 3 'https://raw.githubusercontent.com/google/fonts/main/ofl/roboto/Roboto%5Bwdth,wght%5D.ttf' -o assets/fonts/Roboto-Regular.ttf; fi
flutter pub get
flutter analyze
flutter test --dart-define=IDE_API_URL=https://example.com
(cd "$ROOT" && node --check src/routes/nivel4.js && node --test test/avaliacoes.test.js)
BUILD_ID="${RENDER_GIT_COMMIT:-$(git rev-parse HEAD)}"
flutter build web --release --base-href "/ide-app/$BUILD_ID/" --pwa-strategy=none --no-web-resources-cdn
cd "$ROOT"
if [ -f package-lock.json ]; then npm ci; else npm install; fi
rm -rf -- public/flutter
mkdir -p public/flutter
cp -a flutter_app/build/web/. public/flutter/
printf '%s' "$BUILD_ID" > public/flutter/build-id.txt
test -s public/flutter/index.html
echo "IDE+ Flutter ready at /ide-app/$BUILD_ID/index.html"
