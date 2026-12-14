#!/bin/zsh
set -eu
cd "$(dirname "$0")"
app="dist/进度簿.app"
mkdir -p .build/cache "$app/Contents/MacOS" "$app/Contents/Resources"
flags=(-module-cache-path "$PWD/.build/cache" -target "$(uname -m)-apple-macosx13.0")
swiftc "${flags[@]}" -O Sources/Language.swift Sources/SyncProtocol.swift Scripts/ProgressCLI.swift -o "$app/Contents/MacOS/progressbook-cli"
codesign --force --sign - "$app/Contents/MacOS/progressbook-cli"
swiftc "${flags[@]}" -O Sources/*.swift -o .build/ProgressBook
swiftc "${flags[@]}" Scripts/Icon.swift -o .build/Icon
.build/Icon .build/AppIcon.iconset "$app/Contents/Resources/AppIcon.icns"
cp -R Scripts/*.lproj "$app/Contents/Resources/"
cp Scripts/Guide*.html "$app/Contents/Resources/"
cp Scripts/Info.plist "$app/Contents/Info.plist"
cp .build/ProgressBook "$app/Contents/MacOS/ProgressBook"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
