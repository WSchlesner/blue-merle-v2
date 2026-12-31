#!/bin/sh
# Everything GitHub runs: syntax checks, unit tests and the fake-router run.
# Runs in a throwaway Alpine container, from any directory:
#   docker run --rm -v "$PWD:/r:ro" alpine:3.20 sh /r/tests/ci.sh
if [ ! -f /.dockerenv ] && [ ! -f /run/.containerenv ]; then
    echo "ci: run this in a throwaway container (see the header of this file)" >&2
    exit 2
fi
cd "$(dirname "$0")/.." || exit 1
apk add -q bash nodejs lua5.1 lua5.1-cjson lua5.1-bitop binutils file make tar || exit 1
ln -sf /usr/bin/lua5.1 /usr/bin/lua
FAILS=0

# $1 = name, rest = command that must succeed
must() {
    _name=$1; shift
    "$@" || { echo "FAIL $_name"; FAILS=1; }
}

check_shell() {
    for f in files/usr/bin/blue-merle files/usr/libexec/blue-merle files/lib/blue-merle/*.sh \
        files/etc/init.d/* tests/*.sh tests/e2e/*.sh; do
        must "shell syntax: $f" sh -n "$f"
    done
    for f in build-ipk.sh deploy.sh; do
        must "shell syntax: $f" bash -n "$f"
    done
}

check_lua_and_json() {
    for f in files/lib/blue-merle/*.lua files/usr/lib/oui-httpd/rpc/*; do
        must "Lua syntax: $f" lua -e "assert(loadfile('$f'))"
    done
    for f in files/usr/share/blue-merle/*.json files/usr/share/luci/menu.d/*.json \
        files/usr/share/rpcd/acl.d/*.json files/usr/share/oui/menu.d/*.json; do
        must "JSON: $f" lua -e "require('cjson').decode(io.open('$f'):read('*a'))"
    done
}

# The page ends with a top-level return, so it is parsed as a function body.
check_javascript() {
    for f in files/www/luci-static/resources/view/*.js files/www/views/*.js; do
        must "JavaScript syntax: $f" \
            node -e 'new Function(require("fs").readFileSync(process.argv[1], "utf8"))' "$f"
    done
}

run_tests() {
    for t in tests/*_test.sh; do
        echo "== $t"
        must "$t" sh "$t"
    done
    echo "== tests/e2e/run.sh"
    must "tests/e2e/run.sh" env BM_THROWAWAY_CONTAINER=1 sh tests/e2e/run.sh
}

check_shell
check_lua_and_json
check_javascript
run_tests
[ "$FAILS" = 0 ] && echo "== all checks passed" || echo "== checks FAILED"
exit "$FAILS"
