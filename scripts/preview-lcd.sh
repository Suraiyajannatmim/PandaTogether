#!/bin/sh
# Compiles the firmware's drawing code for the desktop and renders PNG previews.
# Needs g++, python3, ImageMagick and the Adafruit GFX library (GFX_DIR).
set -e
cd "$(dirname "$0")/.."
GFX_DIR=${GFX_DIR:-$HOME/Arduino/libraries/Adafruit_GFX_Library}
python3 - <<'PY'
s=open('firmware/template/panda_firmware.ino.in').read()
def cut(a,b): return s.split(a)[1].split(b)[0]
open('/tmp/hostable_extracted.h','w').write('#pragma once\n'+cut('// BEGIN HOSTABLE','// END HOSTABLE'))
open('/tmp/gesture_extracted.h','w').write('#pragma once\n#include <cstdint>\n'+cut('// BEGIN GESTURE','// END GESTURE').split('\n',2)[2])
open('/tmp/render_extracted.h','w').write('#pragma once\n'+cut('// BEGIN RENDER (host-renderable: tests/render_preview.cpp)','// END RENDER'))
PY
mkdir -p previews/lcd
g++ -std=c++17 -O1 -w -DARDUINO=10819 -Itests/host -I"$GFX_DIR" -I"$GFX_DIR/src" -I/tmp tests/render_preview.cpp "$GFX_DIR"/Adafruit_GFX.cpp -o /tmp/render_preview 2>/dev/null \
 || g++ -std=c++17 -O1 -w -DARDUINO=10819 -Itests/host -I"$GFX_DIR" -I"$GFX_DIR/src" -I/tmp tests/render_preview.cpp "$GFX_DIR"/src/Adafruit_GFX.cpp -o /tmp/render_preview
/tmp/render_preview "$@"
for f in previews/lcd/*.ppm; do convert "$f" "${f%.ppm}.png" && rm "$f"; done
echo "previews in previews/lcd/"
