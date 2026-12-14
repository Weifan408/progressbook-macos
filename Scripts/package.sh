#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
app=dist/进度簿.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
base="dist/进度簿-$version"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$base.zip"
unzip -tq "$base.zip"
stage=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
ditto "$app" "$stage/进度簿.app"
cp Scripts/Guide*.html "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "进度簿 $version" -srcfolder "$stage" -format UDZO -fs HFS+ -ov "$base.dmg"
hdiutil verify "$base.dmg"
shasum -a 256 "$base.zip" "$base.dmg"
