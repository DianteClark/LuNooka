#!/usr/bin/env bash
# Builds LuNooka. Usage: tools/build.sh [love|windows|macos|linux|web|all]
# Needs: zip, curl, unzip. The web build needs Node (npx love.js).
set -euo pipefail
cd "$(dirname "$0")/.."
LOVE_VERSION=11.5
NAME=LuNooka
VERSION=$(sed -n 's/.*version = "\([^"]*\)".*/\1/p' src/version.lua)
OUT=build
CACHE=$OUT/cache
mkdir -p "$OUT" "$CACHE"

fetch() { # url file
  [ -f "$CACHE/$2" ] || curl -fsSL -o "$CACHE/$2" "$1"
}

love_file() {
  rm -f "$OUT/$NAME.love"
  (cd src && zip -9 -qr "../$OUT/$NAME.love" . -x 'tests/*')
  echo "made $OUT/$NAME.love"
}

windows() {
  fetch "https://github.com/love2d/love/releases/download/$LOVE_VERSION/love-$LOVE_VERSION-win64.zip" win64.zip
  local d=$OUT/windows; rm -rf "$d" "$CACHE/win"; mkdir -p "$d"
  unzip -q "$CACHE/win64.zip" -d "$CACHE/win"
  local src; src=$(find "$CACHE/win" -maxdepth 1 -mindepth 1 -type d | head -1)
  cp "$src"/*.dll "$src/license.txt" "$d/"
  cat "$src/love.exe" "$OUT/$NAME.love" > "$d/$NAME.exe"
  (cd "$OUT" && rm -f "$NAME-$VERSION-windows.zip" && zip -qr "$NAME-$VERSION-windows.zip" windows)
  echo "made $OUT/$NAME-$VERSION-windows.zip"
}

macos() {
  fetch "https://github.com/love2d/love/releases/download/$LOVE_VERSION/love-$LOVE_VERSION-macos.zip" macos.zip
  local d=$OUT/macos; rm -rf "$d"; mkdir -p "$d"
  unzip -q "$CACHE/macos.zip" -d "$d"
  mv "$d/love.app" "$d/$NAME.app"
  cp "$OUT/$NAME.love" "$d/$NAME.app/Contents/Resources/"
  local plist="$d/$NAME.app/Contents/Info.plist"
  sed -i.bak -e "s/org.love2d.love/com.dianteclark.lunooka/" -e "s/<string>LÖVE<\/string>/<string>$NAME<\/string>/" "$plist"
  rm -f "$plist.bak"
  (cd "$d" && rm -f "../$NAME-$VERSION-macos.zip" && zip -qry "../$NAME-$VERSION-macos.zip" "$NAME.app")
  echo "made $OUT/$NAME-$VERSION-macos.zip"
}

linux() {
  fetch "https://github.com/love2d/love/releases/download/$LOVE_VERSION/love-$LOVE_VERSION-x86_64.AppImage" love.AppImage
  fetch "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage" appimagetool
  chmod +x "$CACHE/love.AppImage" "$CACHE/appimagetool"
  local d=$OUT/linux; rm -rf "$d"; mkdir -p "$d"
  (cd "$d" && "../../$CACHE/love.AppImage" --appimage-extract >/dev/null)
  local root=$d/squashfs-root
  cat "$root/bin/love" "$OUT/$NAME.love" > "$root/bin/lunooka"
  chmod +x "$root/bin/lunooka"
  sed -i 's/bin\/love/bin\/lunooka/' "$root/AppRun" || true
  # LuNooka's own name, icon and desktop entry instead of LÖVE's.
  rm -f "$root"/*.desktop "$root"/love.svg "$root/.DirIcon"
  cp src/assets/icon.png "$root/lunooka.png"
  cp src/assets/icon.png "$root/.DirIcon"
  cat > "$root/lunooka.desktop" <<DESKTOP
[Desktop Entry]
Name=$NAME
Comment=A cozy, code-first 2D game maker
Exec=lunooka %f
Icon=lunooka
Type=Application
Categories=Development;Game;
Terminal=false
DESKTOP
  ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$CACHE/appimagetool" --no-appstream "$root" "$OUT/$NAME-$VERSION-x86_64.AppImage" >/dev/null
  echo "made $OUT/$NAME-$VERSION-x86_64.AppImage"
}

web() {
  local d=$OUT/web; rm -rf "$d"
  npx --yes love.js -c -t "$NAME" -m 67108864 "$OUT/$NAME.love" "$d"
  (cd "$OUT" && rm -f "$NAME-$VERSION-web.zip" && zip -qr "$NAME-$VERSION-web.zip" web)
  echo "made $OUT/$NAME-$VERSION-web.zip"
}

what=${1:-all}
love_file
case $what in
  love) ;;
  windows|macos|linux|web) $what ;;
  all) windows; macos; linux; web ;;
  *) echo "unknown target: $what"; exit 1 ;;
esac
