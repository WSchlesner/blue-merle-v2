#!/bin/sh
# Both packages must hold the same files. Builds the script package, and runs the
# Makefile's install step with stand-ins for the OpenWrt SDK. Needs bash, make,
# ar and file.
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
T=$(mktemp -d)
FAILS=0

check() {
    _name=$1; shift
    if "$@" >/dev/null 2>&1; then echo "PASS $_name"; else echo "FAIL $_name"; FAILS=1; fi
}

mkdir -p "$T/copy" "$T/ipk" "$T/control" "$T/sdk/include" "$T/built" "$T/dest"
cp -r build-ipk.sh Makefile files src "$T/copy/"
(cd "$T/copy" && bash build-ipk.sh >"$T/build.log" 2>&1) || { cat "$T/build.log"; exit 1; }
tar xzf "$T"/copy/build/data.tar.gz -C "$T/ipk"
tar xzf "$T"/copy/build/control.tar.gz -C "$T/control"

: > "$T/sdk/rules.mk"
cat > "$T/sdk/include/package.mk" <<'STUB'
INSTALL_DIR := install -d -m0755
INSTALL_DATA := install -m0644
INSTALL_BIN := install -m0755
CP := cp -r
PKG_BUILD_DIR := $(BUILT)
.PHONY: stage
stage:
	$(call Package/blue-merle-v2/install,$(DEST))
STUB
cp files/usr/bin/blue-merle-touch "$T/built/"
(cd "$T/copy" && make -s stage TOPDIR="$T/sdk" INCLUDE_DIR="$T/sdk/include" \
    BUILT="$T/built" DEST="$T/dest") || exit 1

list() { (cd "$1" && find . -type f -exec ls -l {} \; | awk '{print substr($1,1,10), $NF}' | sort -k2); }
list "$T/ipk" > "$T/ipk.list"
list "$T/dest" > "$T/dest.list"
check "both packages install the same files with the same modes" diff "$T/ipk.list" "$T/dest.list"

for f in $(cd "$REPO/files" && find . -type f); do
    [ -f "$T/ipk/$f" ] || { echo "  missing: $f"; MISSING=1; }
done
check "every file under files/ is packaged" test -z "$MISSING"

view=www/views/gl-sdk4-ui-bluemerle.common.js
gzip -dc "$T/ipk/$view.gz" > "$T/view.js"
cat src/gl-page/identity.js src/gl-page/page.js > "$T/joined.js"
check "the page is shipped gzipped and intact" cmp "$T/view.js" "$T/joined.js"

RELOAD='nginx -c /etc/nginx/nginx.conf -s reload'
for script in postinst postrm; do
    check "$script reloads the web server (script build)" grep -qF -e "$RELOAD" "$T/control/$script"
    sed -n "/^define Package\/blue-merle-v2\/$script\$/,/^endef/p" Makefile > "$T/$script.mk"
    check "$script reloads the web server (SDK build)" grep -qF -e "$RELOAD" "$T/$script.mk"
done

rm -rf "$T"
exit $FAILS
