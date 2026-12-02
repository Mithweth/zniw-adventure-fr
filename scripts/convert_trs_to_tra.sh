#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..

trap 'catch $?' EXIT

usage() {
	trap - EXIT
	echo "Usage: $(basename $0) <game file> <trs file> <tra file>" >&2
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

[ "$#" -ne "3" ] && usage

if ! command -v AGSTranslate &> /dev/null; then
	error "AGSTranslate is not in PATH"
fi

start_group "convert trs to tra file"

AGSTranslate trs2tra "$1" "$2" "$3.tmp"

start_group "fix tra termination"

python "$ROOT_DIR"/scripts/fix_ags35_tra.py -o "$(sed 's/\.tmp$/.tra/1' <<< "$3")" "$3.tmp"
rm -f "$3.tmp"
