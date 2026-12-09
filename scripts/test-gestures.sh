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
# Timestamp parser used for the message header.
python3 - <<'PY'
s=open('firmware/template/panda_firmware.ino.in').read()
block=s.split('// BEGIN TIMEPARSE')[1].split('// END TIMEPARSE')[0].split('\n',1)[1]
open('/tmp/timeparse_extracted.h','w').write('#pragma once\n'+block)
PY
g++ -std=c++17 -Wall -Wextra -I/tmp -o /tmp/time_test tests/time_test.cpp
/tmp/time_test
