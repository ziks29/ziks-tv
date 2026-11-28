#!/bin/sh
# Full local verification (pure logic + fake natives). This does NOT replace a real FiveM test.
set -e
cd "$(dirname "$0")/.."
for t in core locale accessstore listsstore access lists apps quad tooledit toolstate view dui tvs server client playback control notify screener studio tvtool_run; do lua tests/$t.lua; done
node --test tests/*.test.js
luac -p fxmanifest.lua config.lua shared/*.lua server/*.lua client/*.lua
echo "ALL OK"
