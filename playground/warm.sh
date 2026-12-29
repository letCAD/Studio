#!/bin/bash
# Opens the example once while the image is made, so its program is compiled and its model is there for the visitor
set -euo pipefail
/studio/.build/release/c2c view /play/cube 8787 --no-open > /tmp/warm.txt 2>&1 &
viewer=$!
calm=0
for _ in $(seq 600); do
  state=$(curl -fsS http://localhost:8787/state 2>/dev/null || true)
  # the model is exact and nothing compiles any more: the program that answers numbers typed in the code comes last
  if [[ $state == *'"current":true'* && $state != *'"building"'* ]] && ls /play/cube/.build/code2cad-harness/.build/debug/code2cad-live-cube >/dev/null 2>&1; then
    calm=$((calm + 1))
    [ $calm -ge 10 ] && break
  else
    calm=0
  fi
  sleep 0.5
done
kill $viewer; wait $viewer || true
[ $calm -ge 10 ] || { cat /tmp/warm.txt; echo "$state"; exit 1; }
