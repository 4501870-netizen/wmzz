#!/bin/sh
set -eu
: "${THEOS:?THEOS is required}"
: "${OUT:?OUT is required}"
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
rm -rf "$OUT"
mkdir -p "$OUT/stage"
make -C "$ROOT" THEOS="$THEOS" FINALPACKAGE=1 package
set -- "$ROOT"/packages/*.deb
[ -f "$1" ] || { echo 'Theos did not create a deb package' >&2; exit 1; }
cp "$1" "$OUT/ChatTitleGlass.deb"
dpkg-deb -x "$OUT/ChatTitleGlass.deb" "$OUT/stage"
