#!/bin/sh
# Host test for the static IMEI check: a value with a wrong check digit must
# never reach the modem. Needs lua5.1 and lua-bitop.
# Usage: sh tests/imei_test.sh
cd "$(dirname "$0")/.." || exit 1
_BM_LIB=files/lib/blue-merle
. files/lib/blue-merle/functions.sh

GOOD=352000111111112
BAD_DIGIT=352000111111113
FALLBACK=000000000000000
FAILS=0
STORED=""

uci() { printf '%s' "$STORED"; }
GENERATE_IMEI() { echo "$FALLBACK"; }

# $1 = name, $2 = got, $3 = expected
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got $2)"; FAILS=1; fi
}

valid() { if _imei_valid "$1"; then echo yes; else echo no; fi; }

check "correct check digit is accepted"   "$(valid $GOOD)" yes
check "wrong check digit is refused"      "$(valid $BAD_DIGIT)" no
check "14 digits are refused"             "$(valid 35200011111111)" no
check "16 digits are refused"             "$(valid 3520001111111120)" no
check "letters are refused"               "$(valid 35200011111111a)" no
check "an empty value is refused"         "$(valid '')" no

# $1 = name, $2 = stored value, $3 = expected IMEI, $4 = expected message
static_case() {
    STORED="$2"
    check "$1" "$(_gen_imei 1 static 2>/dev/null)" "$3"
    check "$1: message" "$(_gen_imei 1 static 2>&1 >/dev/null)" "$4"
}

static_case "stored IMEI is used" "$GOOD" "$GOOD" ""
static_case "stored wrong check digit falls back to random" "$BAD_DIGIT" "$FALLBACK" \
    "blue-merle: slot 1 static IMEI invalid - using random IMEI"
static_case "nothing stored falls back to random" "" "$FALLBACK" \
    "blue-merle: slot 1 static IMEI not configured - using random IMEI"

exit "$FAILS"
