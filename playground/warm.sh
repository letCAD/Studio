#!/bin/bash
# Opens every example once while the image is made, so its program is compiled and its model is there for the visitor.
# Several at once, each on a port of its own: Studio takes what a viewer on another port built
set -euo pipefail

warm() {
  local example=$1 port=$2 log=/tmp/warm-$2.txt calm=0 state='' viewer
  /studio/.build/release/c2c view "/play/$example" "$port" --no-open > "$log" 2>&1 &
  viewer=$!
  for _ in $(seq 1200); do
    state=$(curl -fsS "http://localhost:$port/state" 2>/dev/null || true)
    # the model is exact and nothing compiles any more: the program that answers numbers typed in the code comes last.
    # Code it can't be made from has none, so it's waited for a minute at most
    if [[ $state == *'"current":true'* && $state != *'"building"'* ]]; then
      calm=$((calm + 1))
      [ $calm -ge 120 ] && break
      [ $calm -ge 10 ] && ls "/play/$example/.build/code2cad-harness/.build/debug/code2cad-live-"* >/dev/null 2>&1 && break
    else
      calm=0
    fi
    sleep 0.5
  done
  kill $viewer; wait $viewer || true
  [ $calm -ge 10 ] || { echo "$example isn't ready:"; cat "$log"; echo "$state"; return 1; }
  echo "$example is ready"
}
export -f warm

port=8800
for example in /play/*; do
  echo "$(basename "$example") $port"
  port=$((port + 20))  # when one is taken, Studio tries the next
done | xargs -P "$((($(nproc) + 1) / 2))" -L 1 bash -c 'set -euo pipefail; warm "$1" "$2"' -
rm -rf /play/*/.build/code2cad-harness/.build/*/debug/index  # for editors only
rm -rf /root/.local/share/code2CAD/recent.json /tmp/warm-*.txt  # a visitor opens one, and hasn't seen the others
