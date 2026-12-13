#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
build_dir="${SPACEFLOW_PACKAGE_BUILD_DIR:-$root/build/Phase5}"
dist_dir="$build_dir/dist"
mkdir -p "$dist_dir"

xcodebuild -project "$root/SpaceFlow.xcodeproj" -scheme SpaceFlow \
    -configuration Release -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$build_dir" -quiet build

app="$build_dir/Build/Products/Release/SpaceFlow.app"
executable="$app/Contents/MacOS/SpaceFlow"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
archive="SpaceFlow-$version-macos-arm64.zip"

test "$(xcrun lipo -archs "$executable")" = arm64
codesign --verify --strict "$app"

stage=$(mktemp -d "$build_dir/package.XXXXXX")
trap 'find "$stage" -depth -delete' EXIT

ditto -c -k --norsrc --keepParent "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/extracted"
codesign --verify --strict "$stage/extracted/SpaceFlow.app"
cmp "$root/THIRD-PARTY-NOTICES.txt" "$stage/extracted/SpaceFlow.app/Contents/Resources/THIRD-PARTY-NOTICES.txt"
(cd "$stage" && shasum -a 256 "$archive" > "$archive.sha256")
mv "$stage/$archive" "$stage/$archive.sha256" "$dist_dir/"
printf '%s\n' "$dist_dir/$archive" "$dist_dir/$archive.sha256"
