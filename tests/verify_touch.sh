#!/bin/sh
# Rebuilds blue-merle-touch from src/ and compares it with the committed
# program, and with the hash the README publishes.
# Usage, from the repository root:
#   docker run --rm --platform linux/arm64 -v "$PWD:/r:ro" alpine:3.20 sh /r/tests/verify_touch.sh
cd "$(dirname "$0")/.." || exit 1
BIN=files/usr/bin/blue-merle-touch
BUILT=/tmp/blue-merle-touch

if [ "$(uname -m)" != aarch64 ]; then
    echo "verify_touch: needs an arm64 container (--platform linux/arm64)" >&2
    exit 2
fi
apk add -q --no-cache gcc musl-dev linux-headers || exit 2
gcc -O2 -s -static -o "$BUILT" src/blue-merle-touch.c || exit 2

sha256sum "$BIN" "$BUILT"
if ! cmp -s "$BIN" "$BUILT"; then
    echo "DIFFERENT: $BIN was not built from src/blue-merle-touch.c" >&2
    exit 1
fi
if ! grep -q "$(sha256sum "$BIN" | cut -d' ' -f1)" README.md; then
    echo "DIFFERENT: the hash in README.md is not this program's" >&2
    exit 1
fi
echo "MATCH: the committed program is built from the source, and the README lists its hash"
