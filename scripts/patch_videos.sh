#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..
REDIRECT_LOG=/dev/null
CLEANUP=true
BACKUP=false
WORKDIR="$ROOT_DIR/work"
PATCH_DIR="$ROOT_DIR"/patches

trap 'catch $?' EXIT

usage() {
	echo "Usage: $(basename $0) [options] <video directory> <output dir>" >&2
	echo
	echo "Options:" >&2
	echo -e "\t-b\t\tBackup original videos" >&2
	echo -e "\t-d\t\tDebug mode" >&2
	echo -e "\t-v\t\tVerbose" >&2
	echo -e "\t-p <path>\tWorking directory (default: $WORKDIR)" >&2
	echo -e "\t-P <path>\tPatch directory (default: $PATCH_DIR)" >&2
	echo -e "\t-C\t\tDo not cleanup files" >&2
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
	if "$CLEANUP"; then
		rm -rf "$WORKDIR"
	fi
	if [ "$1" != "0" ]; then
		echo "exiting with errors"
	fi
	exit "$1"
}

while getopts 'bdhp:P:Cv' opt; do
	case "$opt" in
		d)  set -x;;
		h)	usage;;
		v) 	REDIRECT_LOG=/dev/stdout;;
		C)	CLEANUP=false;;
		b)	BACKUP=true;;
		p) 	WORKDIR="$OPTARG/work";;
		P)	PATCH_DIR="$OPTARG";;
		*)	error "option $opt not implemented";;
	esac
done
shift $((OPTIND-1))

[ $# -ne 2 ] && usage

VIDEO_DIR=$(cd "$1" && pwd)
OUTPUT_DIR=$(cd "$2" && pwd)

if ! command -v ffmpeg &>/dev/null; then
	error "ffmpeg not found in PATH"
fi

if ! command -v ffprobe &>/dev/null; then
	error "ffprobe not found in PATH"
fi

for patch in "$PATCH_DIR"/movies/*; do
	[ -d "$patch" ] || continue
	input="$VIDEO_DIR/$(basename "$patch").ogv"
	output="$OUTPUT_DIR/$(basename "$patch").ogv"
	if [ ! -f "$input" ]; then
		skip "file $input not found"
		continue
	fi
	fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of default=noprint_wrappers=1:nokey=1 "$input")
	if [[ -z "$fps" || "$fps" == '0/0' ]]; then
		error "Could not determine frame rate for $input"
	fi
	frames=$(mktemp -d -u "$WORKDIR/$(basename "$input").XXXXXX")
	mkdir -p "$frames"
	info "Extracting $(basename "$input")"
	ffmpeg -i "$input" -map 0:v:0 -vf "fps=$fps" -start_number 1 "$frames/frame_%06d.png" &> "$REDIRECT_LOG"
	info "Copying frames"
	cp -v "$patch"/*.png "$frames" &> "$REDIRECT_LOG"
	if "$BACKUP"; then
		i=1
		while [ -f "${output}.backup_$i" ]; do
			i=$((i+1))
		done
		info "backing up to '$(basename "${output}.backup_$i")'"
		cp "$output" "${output}.backup_$i"
	fi
	patched="${frames}$(basename "$patch").patched.ogv"
	info "Re-encoding $(basename "$input")"
	ffmpeg -framerate "$fps" -start_number 1 -i "$frames/frame_%06d.png" \
		-i "$input" \
		-map 0:v:0 -map 1:a? -map_metadata 1 \
		-c:v libtheora -q:v 10 -pix_fmt yuv420p -c:a copy \
		"$patched" &> "$REDIRECT_LOG"
	mv -f "$patched" "$output"
done