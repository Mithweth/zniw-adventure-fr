#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)

error() {
	echo "$(date +%s) error: $1"
	exit 1
}

info() {
	echo "$(date +%s) info: $1"
}

if [ $# -ne 1 ]; then
	echo "Usage: $(basename "$0") <game folder>" >&2
	echo
	exit 1
fi

INPUT_DIR="$1"

info "patching AGS binary"

if [ $(find "$INPUT_DIR" -name "*.ags" | wc -l) -eq 0 ]; then
	error "cannot found AGS file in $INPUT_DIR"
fi

AGS_FILE=$(find "$INPUT_DIR" -name "*.ags" | head -n 1)

info "found AGS file: $AGS_FILE"

DATA_DIR=$(dirname "$AGS_FILE")
AGS_FILE_PREFIX=$(basename "$AGS_FILE" .ags)

info "prepare original binary"
rm -f "$DATA_DIR/original.bin"
for f in "$AGS_FILE" "$DATA_DIR/$AGS_FILE_PREFIX".0*; do
	cat "$f" >> "$DATA_DIR/original.bin"
done

info "detecting game version"

SOURCE_CHECKSUM=$(sha256sum "$DATA_DIR/original.bin" | cut -d' ' -f 1)

case "$SOURCE_CHECKSUM" in
    "2ab04134bc2ce3777df55258bf2d746eaf625a3faf539b29d06cab21d9252152")
        info "Steam version detected"
        PATCH_VERSION="steam"
        ;;
    "f859633199dad582db3bdb9a9cba222a052ebcc62e7f434c0284b1672ccdc7b9")
        info "GOG version detected"
        PATCH_VERSION="gog"
        ;;
    *)
        error "unsupported game version"
        ;;
esac
info "apply patch on AGS binary"
"$ROOT_DIR"/bin/xdelta3 -d -s "$DATA_DIR/original.bin" "$ROOT_DIR/patches/CTGAME.$PATCH_VERSION-linux.xdelta" "$DATA_DIR/$AGS_FILE_PREFIX.ags.new"

info "check sha256 sum"

CHECKSUM=$(sha256sum "$DATA_DIR/$AGS_FILE_PREFIX.ags.new" | cut -d' ' -f 1)

if [ "$CHECKSUM" != "$(grep $PATCH_VERSION.ags "$ROOT_DIR"/checksums.sha256 | cut -d' ' -f 1)" ]; then
	error "checksum does not match"
fi

info "backup initial binary"
for f in "$AGS_FILE" "$DATA_DIR/$AGS_FILE_PREFIX".0*; do
	mv "$f" "$f.bak"
done
mv "$DATA_DIR/$AGS_FILE_PREFIX.ags.new" "$DATA_DIR/$AGS_FILE_PREFIX.ags"
rm -f "$DATA_DIR/original.bin"

for video in cavefire_pl endcut_pl intro_a_pl; do
	info "patching video $video"
	"$ROOT_DIR"/bin/xdelta3 -d -s "$DATA_DIR/$video.ogv" "$ROOT_DIR/patches/$video.xdelta" "$DATA_DIR/$video.ogv.new"
	info "check sha256 sum"

	CHECKSUM=$(sha256sum "$DATA_DIR/$video.ogv.new" | cut -d' ' -f 1)

	if [ "$CHECKSUM" != "$(grep "$video.ogv" "$ROOT_DIR"/checksums.sha256 | cut -d' ' -f 1)" ]; then
		error "checksum does not match"
	fi

	mv "$DATA_DIR/$video.ogv" "$DATA_DIR/$video.ogv.bak"
	mv "$DATA_DIR/$video.ogv.new" "$DATA_DIR/$video.ogv"
done

info "copying assets"
for f in "$ROOT_DIR"/assets/*; do
	mv "$DATA_DIR/$(basename "$f")" "$DATA_DIR/$(basename "$f").bak"
	cp -f "$f" "$DATA_DIR/$(basename "$f")"
done

info "patch successfully applied"