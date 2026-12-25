#!/bin/sh
set -eu
: "${THEOS:?THEOS is required}"
: "${OUT:?OUT is required}"
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
rm -rf "$OUT"
mkdir -p "$OUT/stage/var/jb/Library/MobileSubstrate/DynamicLibraries"
make -C "$ROOT" THEOS="$THEOS" FINALPACKAGE=1 PACKAGE_BUILDNAME=chat-title-glass DESTDIR="$OUT/stage" package
cp "$ROOT/.theos/obj/ChatTitleGlass.dylib" "$OUT/stage/var/jb/Library/MobileSubstrate/DynamicLibraries/ChatTitleGlass.dylib"
cp "$ROOT/ChatTitleGlass.plist" "$OUT/stage/var/jb/Library/MobileSubstrate/DynamicLibraries/ChatTitleGlass.plist"
mkdir -p "$OUT/deb/DEBIAN"
cat > "$OUT/deb/DEBIAN/control" <<'EOF'
Package: com.huami.ChatTitleGlass
Name: ChatTitleGlass
Version: 0.1.0-1
Architecture: iphoneos-arm64e
Description: Adaptive liquid glass chat title for WeChat
Maintainer: 4501870-netizen
Section: Tweaks
EOF
cp -R "$OUT/stage/var" "$OUT/deb/"
dpkg-deb --build "$OUT/deb" "$OUT/com.huami.ChatTitleGlass_0.1.0-1_iphoneos-arm64e.deb" >/dev/null
