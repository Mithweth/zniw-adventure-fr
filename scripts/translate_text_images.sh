#!/bin/bash

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)/..

usage() {
    echo "Usage: $(basename $0) <input csv file> <output dir>" >&2
    echo
    exit 1
}

error() {
    echo "$(date +%s) error: $1"
    exit 1
}

[ "$#" -ne "2" ] && usage

if ! command -v python &> /dev/null; then
    error "python not found. cannot proceed"
fi

INPUT_CSV="$1"

[ ! -d "$2" ] && mkdir -p "$2"

OUTPUT_DIR=$(cd "$2" && pwd)

while IFS= read -r line; do
    id=$(cut -d, -f1 <<< "$line")
    name=$(cut -d, -f2 <<< "$line")
    text=$(cut -d, -f3- <<< "$line" | sed -e 's/^"//1' -e 's/"$//1')
    [ "$id" == "id" ] && continue
    [ "$(cut -c1 <<< "$id")" == "#" ] && continue
    python "$ROOT_DIR"/patches/text_images/render_bitmap.py --mode ags --text "$text" --output "$OUTPUT_DIR/$name"
done < "$INPUT_CSV"
