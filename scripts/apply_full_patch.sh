#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..
WORKDIR=/tmp/work
PATCHDIR="$ROOT_DIR"/patches
DEBUG=false
VERBOSE=false

usage() {
	trap - EXIT
	echo "Usage: $(basename $0) <input directory> <output directory>" >&2
	echo
	echo
	echo "Options:" >&2
	echo -e "\t-d\t\tDebug run" >&2
	echo -e "\t-v\t\tVerbose" >&2
	echo -e "\t-p <path>\tWorking directory (default: $WORKDIR)" >&2
	echo -e "\t-P <path>\tPatch directory (default: $PATCHDIR)" >&2
	echo -e "\t-h\t\tThis help" >&2
	echo
	exit 1
}

start_group() {
	echo "* $1"	
}

info() {
	echo "$(date +%s) info: $1"
}

error() {
	echo "$(date +%s) error: $1"
	exit 1
}

while getopts 'dhvP:p:' opt; do
	case "$opt" in
		d)  DEBUG=true;;
		h)	usage;;
		v)	VERBOSE=true;;
		p) 	WORKDIR="$OPTARG";;
		P)	PATCHDIR="$OPTARG";;
		*)	error "option $opt not implemented";;
	esac
done
shift $((OPTIND-1))

[ "$#" -lt 2 ] && usage

mkdir -p "$2"
INPUT_DIR=$(cd "$1" && pwd)
OUTPUT_DIR=$(cd "$2" && pwd)

if [ $(find "$INPUT_DIR" -name "*.ags" | wc -l) -eq 0 ]; then
	error "cannot found AGS file in $INPUT_DIR"
fi

AGS_FILE=$(cd "$INPUT_DIR" && find . -name "*.ags" | head -n 1)
info "found AGS file: $AGS_FILE"

start_group "copying resources"
cp -rv "$INPUT_DIR"/* "$OUTPUT_DIR"

OUTPUT_DATA_DIR=$(cd "$(dirname "$OUTPUT_DIR/$AGS_FILE")" && pwd)
INPUT_DATA_DIR=$(cd "$(dirname "$INPUT_DIR/$AGS_FILE")" && pwd)
AGS_FILE_NAME=$(basename "$AGS_FILE")

rm -f "$OUTPUT_DATA_DIR/${AGS_FILE_NAME%.ags}".*

start_group "building ags file"

ARGS=("-P" "$PATCHDIR")
if "$DEBUG"; then
	ARGS+=("-d")
fi
if "$VERBOSE"; then
	ARGS+=("-v")
fi

"$ROOT_DIR"/scripts/build_ags.sh ${ARGS[@]} -p "$WORKDIR" "$INPUT_DATA_DIR/$AGS_FILE_NAME" "$OUTPUT_DATA_DIR/$AGS_FILE_NAME"

start_group "copying assets"

"$ROOT_DIR"/scripts/copy_assets.sh ${ARGS[@]} "$OUTPUT_DATA_DIR"

start_group "patching videos"

"$ROOT_DIR"/scripts/patch_videos.sh ${ARGS[@]} -p "$WORKDIR" "$INPUT_DATA_DIR" "$OUTPUT_DATA_DIR"
