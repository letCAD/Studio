#!/bin/bash
# Tries the machine as a visitor's is: unpacked on another Linux with 2 cores and 4 GB, no internet, and reached by its own address.
#   playground/check.sh machine.tar.gz
set -euo pipefail
site=cube.example.com
machine=$(docker run -d --privileged --network none --cpus 2 --memory 4g -v "$(realpath "$1"):/machine.tar.gz:ro" ubuntu:24.04 sleep infinity)
trap 'docker rm -f "$machine" >/dev/null' EXIT
docker exec "$machine" sh -c 'mkdir /machine && tar xzf /machine.tar.gz -C /machine'
docker exec -d "$machine" sh -c "/machine/start.sh $site cube > /log 2>&1"
inside() { docker exec "$machine" chroot /machine "$@"; }
# as the visitor's browser: ask /path [body]
ask() {
  inside curl -fsS -H "Host: $site" -H "Origin: https://$site" ${2:+-H "Content-Type: application/json" -d "$2"} "http://localhost:8787$1"
}
# built <seconds> <what> [words]: waits for another exact model than the last, of the code as it is, whose info has these words
model=
built() {
  local from=$EPOCHREALTIME state=
  for _ in $(seq $(($1 * 20))); do
    state=$(ask /state 2>/dev/null || true)
    if jq -e --arg last "$model" --arg words "${3:-}" '.current and .error == null and .building == null and .report.draft == false
        and "\(.report.id)" != $last and (.report.info | join(" ") | contains($words))' <<< "$state" >/dev/null 2>&1; then
      model=$(jq -r .report.id <<< "$state")
      echo "$2: $(bc <<< "scale=2; ($EPOCHREALTIME - $from) / 1") s"
      return
    fi
    sleep 0.05
  done
  echo "$2: not built in $1 s"; echo "$state"; docker exec "$machine" cat /log; exit 1
}
# with its last line's end, which the shell would drop
code() { inside cat /play/cube/Sources/cube/Cube.swift; echo .; }
# change <to look for> <instead>: typed in the code
change() {
  local old new
  old=$(code) old=${old%.}
  new=${old/"$1"/"$2"}
  [ "$new" != "$old" ] || { echo "The cube's code has no $1"; exit 1; }
  ask /text "$(jq -n --arg old "$old" --arg new "$new" '{file: "Cube.swift", $old, $new}')" >/dev/null
}

built 30 "Started" 60.00
ask /build '{"edgeRounding": 12}' >/dev/null
built 30 "A slider moved"
change "let side = 60" "let side = 40"
built 60 "A number changed in the code" 40.00
change ".fillet(edgeRounding)" ".fillet(edgeRounding).offset(x: 5)"
built 60 "Other code"
# the other way: a hole made on the model is written in the code
ask /hole '{"owner": "Cube", "hole": {"kind": "circle", "side": "front", "from": "center", "x": 0, "y": 0, "width": 7}}' >/dev/null
[[ $(code) == *".cut(on: .front"* ]] || { echo "The hole isn't in the code:"; code; exit 1; }
built 60 "A hole made on the model"
ask /draw '{"owner": "Cube", "drawing": {"way": "add", "place": {"side": "top"}, "size": 5, "hollows": false, "variable": true, "shapes": [{"kind": "rectangle", "x": 0, "y": 0, "width": 20, "height": 10}]}}' >/dev/null
[[ $(code) == *".extrude(on: .top"* ]] || { echo "The sketch isn't in the code:"; code; exit 1; }
built 60 "A sketch extruded on the model"
# the page itself, and nobody else's
ask / | grep -q '<html'
ask /viewer.js >/dev/null
# no Ask, so nobody leaves a key on the machine, and no tests or other folders
for request in "GET /simulation" "POST /open" "POST /open/start" "GET /ask" "GET /ask/models" "POST /ask" "POST /ask/settings"; do
  read -r method path <<< "$request"
  status=$(inside curl -s -o /dev/null -w '%{http_code}' -X "$method" -H "Host: $site" -H "Content-Type: application/json" -d '{"provider": "openai", "key": "not-a-key"}' "http://localhost:8787$path")
  [ "$status" = 404 ] || { echo "It answers $request: $status"; exit 1; }
done
for wrong in "other.example.com https://$site" "$site https://other.example.com"; do
  read -r host origin <<< "$wrong"
  status=$(inside curl -s -o /dev/null -w '%{http_code}' -H "Host: $host" -H "Origin: $origin" http://localhost:8787/state)
  [ "$status" = 403 ] || { echo "It answers $host from $origin: $status"; exit 1; }
done
if inside curl -sm 5 https://1.1.1.1 >/dev/null; then echo "It reaches the internet"; exit 1; fi
echo "The machine works"
