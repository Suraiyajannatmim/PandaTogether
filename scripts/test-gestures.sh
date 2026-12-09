#!/bin/sh
# Extracts the GestureEngine from the firmware template and runs host tests.
set -e
cd "$(dirname "$0")/.."
python3 - <<'PY'
s=open('firmware/template/panda_firmware.ino.in').read()
block=s.split('// BEGIN GESTURE')[1].split('// END GESTURE')[0].split('\n',2)[2]
open('/tmp/gesture_extracted.h','w').write('#pragma once\n#include <cstdint>\n'+block)
PY
g++ -std=c++17 -Wall -Wextra -I/tmp -o /tmp/gesture_test tests/gesture_test.cpp
/tmp/gesture_test
