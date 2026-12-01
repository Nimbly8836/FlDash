#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build web --release --no-web-resources-cdn
# Flutter's --base-href only accepts absolute paths. Make the same package
# relocatable between /ui/, / and other directories served with a trailing /.
python3 - <<'PY'
from pathlib import Path
index = Path('build/web/index.html')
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
