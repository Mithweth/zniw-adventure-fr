#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..
TEMP_DIR=$(mktemp -d)
REDIRECT_LOG=/dev/null
CLEANUP=1
BACKUP=false
WORKDIR="$ROOT_DIR/work"
PATCH_DIR="$ROOT_DIR"/patches
trap 'catch $?' EXIT

usage() {
	trap - EXIT
	echo "Usage: $(basename $0) [<options>] <ags file> <output file>" >&2
	echo
	echo "Options:" >&2
	echo -e "\t-d\t\tDebug run" >&2
	echo -e "\t-v\t\tVerbose" >&2
	echo -e "\t-b\t\tBackup" >&2
	echo -e "\t-C\t\tDo not cleanup files" >&2
	echo -e "\t-p <path>\tWorking directory (default: $WORKDIR)" >&2
	echo -e "\t-P <path>\tPatch directory (default: $PATCH_DIR)" >&2
	echo -e "\t-h\t\tThis help" >&2
	echo
	exit 1
}

info() {
	echo "$(date +%s) info: $1"
}

error() {
	echo "$(date +%s) error: $1"
	exit 1
}

skip() {
	echo "$(date +%s) skip: $1"
}

catch() {
	trap - EXIT
	if [ "$CLEANUP" == "1" ]; then
		rm -rf "$TEMP_DIR"
		rm -rf "$WORKDIR"
	fi
	if [ "$1" != "0" ]; then
		echo "exiting with errors"
	fi
	exit "$1"
}

[ "$#" -lt "2" ] && usage

while getopts 'vdhCbP:p:' opt; do
	case "$opt" in
		v) 	REDIRECT_LOG=/dev/stdout;;
		d)  set -x;;
		h)	usage;;
		C)	CLEANUP=0;;
		b)	BACKUP=true;;
		p) 	WORKDIR="$OPTARG/work";;
		P)	PATCH_DIR="$OPTARG";;
		*)	error "option $opt not implemented";;
	esac
done
shift $((OPTIND-1))

if ! command -v agstract &> /dev/null; then
	if [ -x "$ROOT_DIR"/.bin/agstract ]; then
		export PATH="$ROOT_DIR/.bin:$PATH"
	else
		info "agstract not found."
		pushd "$TEMP_DIR" &> /dev/null
		if command -v curl &> /dev/null; then
			info "curl found. downloading agsutils..."
			curl -SsL -O https://github.com/rofl0r/agsutils/releases/download/v1.0.2/agsutils-1.0.2-linux-x86_64.tar.xz
		elif command -v wget &> /dev/null; then
			info "wget found. downloading agsutils..."
			wget https://github.com/rofl0r/agsutils/releases/download/v1.0.2/agsutils-1.0.2-linux-x86_64.tar.xz 2>/dev/null
		else
			error "neither curl nor wget found. exiting"
		fi
		BIN_DIR="$ROOT_DIR/.bin"
		if ! mkdir -p "$BIN_DIR" 2>/dev/null; then
			BIN_DIR="$TEMP_DIR/.bin"
			if ! mkdir -p "$BIN_DIR" 2>/dev/null; then
				error "could not create $BIN_DIR directory"
			fi
		fi
		info "extracting agutils..."
		tar Jxf agsutils-1.0.2-linux-x86_64.tar.xz --strip-components=1 -C "$BIN_DIR"
		export PATH="$BIN_DIR:$PATH"
		info "agsutils installed in $BIN_DIR"
	fi
fi

OUTPUT_FILE="$2"
mkdir -p "$(cd "$(dirname "$OUTPUT_FILE")" && pwd)"
AGS_FILE="$1"
AGS_DIR="$(cd "$(dirname "$AGS_FILE")" && pwd)"
if [ ! -f "$AGS_FILE" ]; then
	error "input file $AGS_FILE not found"
fi

mkdir -p "$WORKDIR"

if [ -d "$WORKDIR/ags_in" ] && [ $(find "$WORKDIR/ags_in" -type f | wc -l) -gt 0 ]; then
	info "input file already extracted"
	EXTRACT_AGS_DIR="$WORKDIR/ags_in"
else
	if mkdir -p "$WORKDIR"/ags_in 2>/dev/null; then
		EXTRACT_AGS_DIR="$WORKDIR/ags_in"
	elif mkdir -p "$TEMP_DIR"/ags_in 2>/dev/null; then
		EXTRACT_AGS_DIR="$TEMP_DIR/ags_in"
	else
		error "could not create $TEMP_DIR/ags_in directory"
	fi

	info "extracting '$AGS_FILE'..."
	pushd "$AGS_DIR" &> /dev/null
	agstract "$(basename "$AGS_FILE")" "$EXTRACT_AGS_DIR" > "$REDIRECT_LOG"
	info "'$(basename "$AGS_FILE")' successfully extracted."
	popd &> /dev/null
fi

if mkdir -p "$WORKDIR"/ags_out 2>/dev/null; then
	AGS_FILE_OUT="$WORKDIR/ags_out"
elif mkdir -p "$TEMP_DIR"/ags_out 2>/dev/null; then
	AGS_FILE_OUT="$TEMP_DIR/ags_out"
else
	error "could not create $TEMP_DIR/ags_out directory"
fi

info "preparing new package in '$AGS_FILE_OUT'"
cp -av "$EXTRACT_AGS_DIR"/* "$AGS_FILE_OUT" > "$REDIRECT_LOG"

if [ ! -d "$PATCH_DIR"/sprites ] || [ "$(find "$PATCH_DIR"/sprites -name "*.tga" | wc -l)" == "0" ]; then
	skip "patching images"
else
	if [ -d "$WORKDIR/acsprset_out" ] && [ $(find "$WORKDIR/acsprset_out" -type f | wc -l) -gt 0 ]; then
		info "sprite file already extracted"
		EXTRACT_SPRITE_DIR="$WORKDIR/acsprset_out"
	else
		if [ ! -f "$EXTRACT_AGS_DIR"/acsprset.spr ]; then
			error "file acsprset.spr not found in ags file"
		fi
		if mkdir -p "$WORKDIR"/acsprset_out 2>/dev/null; then
			EXTRACT_SPRITE_DIR="$WORKDIR/acsprset_out"
		elif mkdir -p "$TEMP_DIR"/acsprset_out 2>/dev/null; then
			EXTRACT_SPRITE_DIR="$TEMP_DIR/acsprset_out"
		else
			error "could not create $TEMP_DIR/acsprset_out directory"
		fi

		info "extracting 'acsprset.spr'..."
		agsprite xv "$EXTRACT_AGS_DIR"/acsprset.spr "$EXTRACT_SPRITE_DIR" > "$REDIRECT_LOG"
		info "'acsprset.spr' successfully extracted."
	fi
	for patch in "$PATCH_DIR"/sprites/*.tga; do
		destname="$EXTRACT_SPRITE_DIR/$(basename "$patch")"
		if [ ! -f "$destname" ]; then
			error "$destname not found"
		elif [ "$(md5sum "$patch" | cut -d ' ' -f 1)" != "$(md5sum "$destname" | cut -d ' ' -f 1)" ]; then
			info "patching '$(basename "$patch")'"
			cp -f "$patch" "$destname"
		else
			skip "patching '$(basename "$patch")'"
		fi
	done
	rm -fv  "$AGS_FILE_OUT"/acsprset.spr "$AGS_FILE_OUT"/sprindex.dat &> "$REDIRECT_LOG"
	rm -rf "$WORKDIR/ags_v6" "$WORKDIR/ags_v11"
	mkdir -p "$WORKDIR/ags_v6" "$WORKDIR/ags_v11"
	info "creating 'acsprset.spr'..."
	agsprite cv "$WORKDIR/ags_v6/acsprset.spr" "$EXTRACT_SPRITE_DIR" &> "$REDIRECT_LOG"
	info "creating 'sprindex.dat'..."
	agsprite i "$WORKDIR/ags_v6/acsprset.spr" "$WORKDIR/ags_v6/sprindex.dat" &> "$REDIRECT_LOG"
	PYTHON=
	if command -v python &> /dev/null; then
		PYTHON=python
	elif command -v python3 &> /dev/null; then
		PYTHON=python3
	else
		error "cannot convert 'acsprset.spr' to v11 (python not found)"
	fi
	info "converting 'acsprset.spr' to v11..."
	"$PYTHON" "$ROOT_DIR/scripts/ags_v11_splice.py" --original "$EXTRACT_AGS_DIR" \
		--rebuilt "$WORKDIR/ags_v6" --output "$WORKDIR/ags_v11" \
		--patch-dir "$PATCH_DIR/sprites" &> "$REDIRECT_LOG"
	cp "$WORKDIR/ags_v11/acsprset.spr" "$AGS_FILE_OUT/"
	cp "$WORKDIR/ags_v11/sprindex.dat" "$AGS_FILE_OUT/"
fi

info "copying fonts"
for patch in "$ROOT_DIR"/patches/fonts/*.ttf; do
	destname="$AGS_FILE_OUT/$(basename "$patch")"
	if [ ! -f "$destname" ]; then
		error "file '$(basename "$patch")' not found in directory $AGS_FILE_OUT"
	elif [ "$(md5sum "$patch" | cut -d ' ' -f 1)" != "$(md5sum "$destname" | cut -d ' ' -f 1)" ]; then
		info "patching '$(basename "$patch")'"
		cp -f "$patch" "$destname"
	else
		skip "patching '$(basename "$patch")'"
	fi
done

info "copying rooms"
for patch in "$ROOT_DIR"/patches/rooms/*.crm; do
	destname="$AGS_FILE_OUT/$(basename "$patch")"
	if [ ! -f "$destname" ]; then
		error "file '$(basename "$patch")' not found in directory $AGS_FILE_OUT"
	elif [ "$(md5sum "$patch" | cut -d ' ' -f 1)" != "$(md5sum "$destname" | cut -d ' ' -f 1)" ]; then
		info "patching '$(basename "$patch")'"
		cp -f "$patch" "$destname"
	else
		skip "patching '$(basename "$patch")'"
	fi
done

if "$BACKUP"; then
	i=1
	while [ -f "${OUTPUT_FILE}.backup_$i" ]; do
		i=$((i+1))
	done
	info "backing up to '$(basename "${OUTPUT_FILE}.backup_$i")'"
	cp "$OUTPUT_FILE" "${OUTPUT_FILE}.backup_$i"
fi
rm -f "$OUTPUT_FILE"
info "repacking ags file"
AGSPACK_ARGS=()
if [ "${OUTPUT_FILE##*.}" == "exe" ]; then
	AGSPACK_ARGS+=("-e")
fi
agspack ${AGSPACK_ARGS[@]} "$AGS_FILE_OUT" "$OUTPUT_FILE"
info "file '$(basename "$OUTPUT_FILE")' successfully generated."
if [ "$CLEANUP" == "1" ]; then
	rm -rf "$EXTRACT_AGS_DIR" "$EXTRACT_AGS_DIR" "$AGS_FILE_OUT" "$ROOT_DIR/acsprset_out"
fi

if [ -n "$PYTHON" ]; then
	info "patching ags language selection"
	if "$PYTHON" "$ROOT_DIR"/scripts/patch_ags.py "$OUTPUT_FILE"; then
		info "patched successfully"
	else
		error "could not patch the AGS. It may work though"
	fi
fi
