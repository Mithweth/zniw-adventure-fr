#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..

usage() {
	trap - EXIT
	echo "Usage: $(basename $0) <ags file> [<output directory>]" >&2
	echo
	exit 1
}

start_group() {
	echo "* $1"	
}

[ "$#" -lt 1 ] && usage

AGS_DIR=$(cd "$(dirname "$1")" && pwd)
AGS_FILE="$(basename "$1")"

if [ "$#" -lt 2 ]; then
	OUTPUT_DIR="$AGS_DIR"
else
	OUTPUT_DIR="$2"
fi

start_group "building ags file"

"$ROOT_DIR"/scripts/build_ags.sh -b -p ~/Documents/work "$AGS_DIR/$AGS_FILE" "$OUTPUT_DIR/$AGS_FILE"

start_group "copying assets"

"$ROOT_DIR"/scripts/copy_assets.sh -b "$OUTPUT_DIR"

start_group "patching videos"

"$ROOT_DIR"/scripts/patch_videos.sh -b -p ~/Documents/work "$AGS_DIR" "$OUTPUT_DIR"
