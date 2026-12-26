#!/bin/sh
# Tests the SIM record cleanup. Needs lua with cjson; on a machine without it:
#   docker run --rm -v "$PWD:/r:ro" -w /r alpine:3.20 sh -c \
#     'apk add -q lua5.1 lua5.1-cjson && LUA=lua5.1 sh tests/prune_records_test.sh'
cd "$(dirname "$0")/.." || exit 1
LUA=${LUA:-lua}
PRUNE=files/lib/blue-merle/prune_records.lua
"$LUA" -e 'require("cjson")' 2>/dev/null || { echo "SKIP: no lua cjson"; exit 0; }

FAILS=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got '$3')"; FAILS=1; fi
}
DIR=$(mktemp -d)
trap 'rm -rf "${DIR:?}"' EXIT
keys() { "$LUA" -e 'local d=require("cjson").decode(io.read("*a")); local t={}
    if d.apns then for _,e in ipairs(d.apns) do t[#t+1]=e.iccid end
    else for k in pairs(d) do t[#t+1]=k end end
    table.sort(t); io.write(table.concat(t, " "))' < "$1"; }

echo '{"111F":{"apn":"a","pincode":"1234"},"222":{"apn":"b"},"333":{"manual":true}}' > "$DIR/map"
"$LUA" "$PRUNE" "$DIR/map" 111 333
check "only inserted SIMs kept, F padding ignored" "111F 333" "$(keys "$DIR/map")"

echo '{"apns":[{"iccid":"111","apn":"a"},{"iccid":"222","apn":"b"}]}' > "$DIR/hist"
"$LUA" "$PRUNE" "$DIR/hist" 222
check "history entry of a removed SIM dropped" 222 "$(keys "$DIR/hist")"
"$LUA" "$PRUNE" "$DIR/hist" 999
check "empty history stays a list" '{"apns":[]}' "$(cat "$DIR/hist")"

echo 'not json' > "$DIR/bad"
"$LUA" "$PRUNE" "$DIR/bad" 111 2>/dev/null
check "unreadable file is left alone" "not json" "$(cat "$DIR/bad")"
"$LUA" "$PRUNE" "$DIR/map" 2>/dev/null
check "no SIM list removes nothing" "111F 333" "$(keys "$DIR/map")"
exit "$FAILS"
