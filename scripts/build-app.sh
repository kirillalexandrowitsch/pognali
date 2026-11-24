#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

stockfish_url='https://github.com/official-stockfish/Stockfish/releases/download/sf_19/stockfish-macos-universal.tar.gz'
stockfish_sha='a1f0e3bcc5a6927a11fe6fc8e54a779754645f3c2bae2cf13420fd1957adaa77'
cache="$root/.build/engine-download"
archive="$cache/stockfish-macos-universal.tar.gz"
mkdir -p "$cache" "$root/dist"
stage="$(mktemp -d "$root/dist/.package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

verify_archive() {
  printf '%s  %s\n' "$stockfish_sha" "$1" | shasum -a 256 -c -s
}

if ! verify_archive "$archive" 2>/dev/null; then
  curl --fail --location --silent --show-error --retry 2 -o "$stage/stockfish.tar.gz" "$stockfish_url"
  verify_archive "$stage/stockfish.tar.gz"
  mv -f "$stage/stockfish.tar.gz" "$archive"
fi

swift build --configuration release
binary_dir="$(swift build --configuration release --show-bin-path)"
bundle="$stage/Pognali.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Helpers" "$bundle/Contents/Resources/Stockfish"
tar -xzf "$archive" -C "$stage" stockfish/stockfish-macos-universal stockfish/Copying.txt stockfish/AUTHORS stockfish/README.md
install -m 755 "$binary_dir/Pognali" "$bundle/Contents/MacOS/Pognali"
xcrun lipo -thin arm64 "$stage/stockfish/stockfish-macos-universal" -output "$bundle/Contents/Helpers/stockfish"
chmod 755 "$bundle/Contents/Helpers/stockfish"
cp packaging/Info.plist "$bundle/Contents/Info.plist"
iconset="$stage/Pognali.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  retina_size=$((size * 2))
  sips -z "$size" "$size" packaging/Pognali.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$retina_size" "$retina_size" packaging/Pognali.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/Pognali.icns"
cp "$stage/stockfish/"{Copying.txt,AUTHORS,README.md} "$bundle/Contents/Resources/Stockfish/"
cat > "$bundle/Contents/Resources/Stockfish/Source.txt" <<'NOTICE'
Stockfish 19 is copyright its authors and distributed under GPL-3.0.
Exact upstream release and corresponding source, build scripts and network references:
https://github.com/official-stockfish/Stockfish/releases/tag/sf_19
https://github.com/official-stockfish/Stockfish/archive/refs/tags/sf_19.tar.gz
The bundled executable is the arm64 slice of the official stockfish-macos-universal release.
NOTICE
codesign --force --sign - "$bundle/Contents/Helpers/stockfish"
codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle"

output="$root/dist/Pognali.app"
xcrun clang -Wall -Wextra -Werror "$root/scripts/install-app.c" -o "$stage/install-app"
"$stage/install-app" "$bundle" "$output"
printf '\n%s\n' "$output"
