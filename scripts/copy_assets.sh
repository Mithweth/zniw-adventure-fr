#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..
BACKUP=false
PATCH_DIR="$ROOT_DIR"/patches
REDIRECT_LOG=/dev/null

trap 'catch $?' EXIT

usage() {
	trap - EXIT
	echo "Usage: $(basename $0) [<options>] <ags directory>" >&2
	echo
	echo "Options:" >&2
	echo -e "\t-d\tDebug run" >&2
	echo -e "\t-v\t\tVerbose" >&2
	echo -e "\t-b\tBackup" >&2
	echo -e "\t-P <path>\tPatch directory (default: $PATCH_DIR)" >&2
	echo -e "\t-h\tThis help" >&2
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

skip() {
	echo "$(date +%s) skip: $1"
}


catch() {
	trap - EXIT
	if [ "$1" != "0" ]; then
		echo "exiting with errors"
	fi
	exit "$1"
}

while getopts 'vhdbP:' opt; do
	case "$opt" in
		d)  set -x;;
		h)	usage;;
		v)	REDIRECT_LOG=/dev/stdout;;
		b)	BACKUP=true;;
		P)	PATCH_DIR="$OPTARG";;
		*)	error "option $opt not implemented";;
	esac
done
shift $((OPTIND-1))

[ "$#" -ne "1" ] && usage

updated=0
AGS_DIRECTORY="$(cd "$1" && pwd)"

start_group "copying cdf files"

for cdf in "$PATCH_DIR"/dialog/*.cdf; do
	cdf_file=$(basename "$cdf")
	outfile="$AGS_DIRECTORY/$cdf_file"
	if [ ! -f "$outfile" ]; then
		error "file '$cdf_file' not found in $AGS_DIRECTORY. Ensure the directory is correct"
	fi
	if [ "$(md5sum "$cdf" | cut -d ' ' -f 1)" == "$(md5sum "$outfile" | cut -d ' ' -f 1)" ]; then
		skip "patching '$cdf_file'"
		continue
	fi
	if "$BACKUP"; then
		i=1
		while [ -f "${outfile}.backup_$i" ]; do
			i=$((i+1))
		done
		info "backing up to '$(basename "${outfile}.backup_$i")'"
		cp "$outfile" "${outfile}.backup_$i"
	fi
	info "patching '$cdf_file'"
	cp -fv "$cdf" "$outfile" >> "$REDIRECT_LOG"
	updated=$((updated+1))
done

start_group "copying tra files"

for tra in "$PATCH_DIR"/translations/*.tra; do
	tra_file=$(basename "$tra")
	outfile="$AGS_DIRECTORY/$tra_file"
	if [ ! -f "$outfile" ]; then
		error "file '$tra_file' not found in $AGS_DIRECTORY. Ensure the directory is correct"
	fi
	if [ "$(md5sum "$tra" | cut -d ' ' -f 1)" == "$(md5sum "$outfile" | cut -d ' ' -f 1)" ]; then
		skip "patching '$tra_file'"
		continue
	fi
	if "$BACKUP"; then
		i=1
		while [ -f "${outfile%.tra}.backup_$i.tra" ]; do
			i=$((i+1))
		done
		info "backing up to '$(basename "${outfile%.tra}.backup_$i.tra")'"
		cp "$outfile" "${outfile%.tra}.backup_$i.tra"
	fi
	info "patching '$tra_file'"
	cp -fv "$tra" "$outfile" >> "$REDIRECT_LOG"
	updated=$((updated+1))
done

info "$updated files were updated"
