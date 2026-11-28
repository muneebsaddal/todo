#!/bin/sh
# Builds and installs to /Applications. Signs locally because this Mac has no Apple developer identity.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project todo.xcodeproj -scheme todo -configuration Release -derivedDataPath build CODE_SIGNING_ALLOWED=NO build -quiet
P=build/Build/Products/Release/todo.app
codesign -f -s - --entitlements todoWidget.entitlements "$P/Contents/PlugIns/todoWidget.appex"
codesign -f -s - --entitlements todo.entitlements "$P"
pkill -x todo || true
rm -rf /Applications/todo.app
ditto "$P" /Applications/todo.app
# A second copy with the same bundle ID can hide the app from the Apps list.
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LS" -u "$PWD/$P" || true
rm -rf build
"$LS" -f /Applications/todo.app
open /Applications/todo.app
