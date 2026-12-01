#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Flutter can leave assets from a previous build in this output directory.
rm -rf build/web
flutter build web --release --no-web-resources-cdn
# Flutter's --base-href only accepts absolute paths. Make the same package
# relocatable between /ui/, / and other directories served with a trailing /.
python3 - <<'PY'
import json
from pathlib import Path
root = Path('build/web')
# --no-web-resources-cdn also installs a Roboto override. Remove it so
# CanvasKit uses fontFallbackBaseUrl, while MaterialIcons stays local.
manifest = root / 'assets/FontManifest.json'
fonts = json.loads(manifest.read_text())
manifest.write_text(json.dumps([f for f in fonts if f['family'] != 'Roboto']))
(root / 'assets/fonts/fallback/Roboto-Regular.ttf').unlink(missing_ok=True)
# flutter_bootstrap.js pins canvasKitVariant=full on all browsers, and this
# is a JS build. Ship that portable pair, not alternate runtimes or symbols.
kit = root / 'canvaskit'
keep = {'canvaskit.js', 'canvaskit.wasm'}
assert all((kit / name).is_file() for name in keep)
for file in kit.rglob('*'):
    if file.is_file() and file.relative_to(kit).as_posix() not in keep:
        file.unlink()
index = root / 'index.html'
html = index.read_text()
base = '<base href="/">'
assert html.count(base) == 1, 'Unexpected Flutter base tag'
index.write_text(html.replace(base, '<base href="./">'))
PY
cp LICENSE THIRD_PARTY_NOTICES.md build/web/
mkdir -p build/web/licenses
cp licenses/*.txt build/web/licenses/
cp packages/prism_ui/LICENSE build/web/licenses/prism-ui-GPL-3.0.txt
cp packages/prism_ui/NOTICE build/web/licenses/prism-ui-NOTICE.txt
rm -f build/dist.zip
(cd build/web && zip -qr ../dist.zip . -x '.*')
printf 'Static files: build/web/\nRelease archive: build/dist.zip\n'
