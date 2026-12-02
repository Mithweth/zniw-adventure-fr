#!/usr/bin/env python3
"""Rebuild an AGS v11/RLE sprite cache in its original sprite order.

Keep the original v11 sprite records for every unpatched ID, and replace only
selected records with their v6/RLE equivalents. Unlike the append-only version,
this produces a physically ordered cache and rewrites ALL 64-bit SPRINDEX offsets.

The v6 cache is a *donor*, not the basis for the output. No sprites are decoded
or recompressed, and any bytes between original records are preserved.

Drop-in replacement for the earlier ags_v11_splice.py:

    python3 ags_v11_splice.py --original ags_in --rebuilt ags_v6 \\
        --output ags_v11 --patch-dir patches/sprites

Or patch one sprite for testing:

    python3 ags_v11_splice.py --original ags_in --rebuilt ags_v6 \\
        --output ags_v11 --sprite 14167

EXPERIMENTAL: verify the translated images AND the missing vine in game.
"""

import argparse
import re
import struct
from pathlib import Path

MAGIC = b"SPRINDEX"
SPR_MAGIC = b" Sprite File "
TGA_PATTERN = re.compile(r"^sprite0*(\d+)_\d+_\d+x\d+\.tga$", re.I)
COPY_CHUNK = 4 * 1024 * 1024


def index_read(path: Path, expected_version: int):
    data = path.read_bytes()
    if len(data) < 24 or data[:8] != MAGIC:
        raise ValueError(f"{path}: invalid SPRINDEX header")
    version, file_id, last_id, count = struct.unpack_from("<IIII", data, 8)
    if version != expected_version:
        raise ValueError(f"{path}: expected index version {expected_version}, got {version}")
    if count != last_id + 1:
        raise ValueError(f"{path}: unexpected index count ({count} vs last ID {last_id})")
    width_offset = 24
    height_offset = width_offset + count * 2
    offsets_offset = height_offset + count * 2
    entry_size = 8 if version >= 11 else 4
    expected_size = offsets_offset + count * entry_size
    if len(data) != expected_size:
        raise ValueError(f"{path}: index size {len(data)} != expected {expected_size}")
    widths = struct.unpack_from(f"<{count}H", data, width_offset)
    heights = struct.unpack_from(f"<{count}H", data, height_offset)
    offsets = struct.unpack_from(f"<{count}{'Q' if entry_size == 8 else 'I'}", data, offsets_offset)
    return {
        "data": bytearray(data), "version": version, "file_id": file_id,
        "count": count, "widths": widths, "heights": heights,
        "offsets": offsets, "offsets_offset": offsets_offset,
    }


def sprite_header(path: Path, expected_version: int):
    with path.open("rb") as stream:
        head = stream.read(24)
    if len(head) < 22 or head[2:15] != SPR_MAGIC:
        raise ValueError(f"{path}: invalid AGS sprite file header")
    version = struct.unpack_from("<H", head, 0)[0]
    if version != expected_version:
        raise ValueError(f"{path}: expected sprite file version {expected_version}, got {version}")
    compression = head[15]
    if compression != 1:
        raise ValueError(f"{path}: expected RLE compression (1), got {compression}")
    file_id = struct.unpack_from("<I", head, 16)[0]
    count_minus_one = struct.unpack_from("<I" if version >= 11 else "<H", head, 20)[0]
    return file_id, count_minus_one + 1


def sprite_record(stream, path: Path, offset: int, file_size: int):
    if not offset:
        raise ValueError(f"{path}: sprite slot has no data")
    if offset + 10 > file_size:
        raise ValueError(f"{path}: sprite offset {offset} outside file")
    stream.seek(offset)
    header = stream.read(10)
    bpp, width, height, compressed_size = struct.unpack("<HHHI", header)
    if bpp not in (1, 2, 3, 4) or width == 0 or height == 0:
        raise ValueError(f"{path}: invalid sprite record at {offset} ({bpp=} {width=} {height=})")
    record_end = offset + 10 + compressed_size
    if record_end > file_size:
        raise ValueError(f"{path}: truncated sprite record at {offset}")
    return bpp, width, height, record_end


def selected_ids(args):
    if args.sprite:
        return sorted(set(args.sprite))
    if args.patch_dir is None:
        raise ValueError("specify --sprite ID (repeatable) or --patch-dir DIR")
    if not args.patch_dir.is_dir():
        raise ValueError(f"patch directory does not exist: {args.patch_dir}")
    selected = set()
    unknown = []
    for path in args.patch_dir.glob("*.tga"):
        match = TGA_PATTERN.fullmatch(path.name)
        if match:
            selected.add(int(match.group(1)))
        else:
            unknown.append(path.name)
    if unknown:
        raise ValueError(f"unrecognized patch filename(s): {', '.join(unknown[:5])}")
    if not selected:
        raise ValueError(f"no spriteNNNN_...tga patches found in {args.patch_dir}")
    return sorted(selected)


def copy_range(stream, dest, start: int, length: int):
    """Copy exactly [start, start + length) without loading the file into RAM."""
    stream.seek(start)
    while length:
        chunk = stream.read(min(length, COPY_CHUNK))
        if not chunk:
            raise ValueError(f"unexpected EOF while copying from offset {start}")
        dest.write(chunk)
        length -= len(chunk)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--original", type=Path, required=True, help="directory containing original v11 acsprset.spr and sprindex.dat")
    parser.add_argument("--rebuilt", type=Path, required=True, help="directory containing agsprite-rebuilt v6 acsprset.spr and sprindex.dat")
    parser.add_argument("--output", type=Path, required=True, help="NEW output directory; originals are never overwritten")
    parser.add_argument("--sprite", type=int, action="append", help="sprite ID to replace; repeat as needed (overrides --patch-dir)")
    parser.add_argument("--patch-dir", type=Path, help="select IDs from spriteNNNN_...tga filenames")
    parser.add_argument("--keep-original", type=int, action="append", default=[],
                        help="keep the original v11 record for this selected sprite ID (diagnostic)")
    args = parser.parse_args()

    orig_spr = args.original / "acsprset.spr"
    orig_idx = args.original / "sprindex.dat"
    donor_spr = args.rebuilt / "acsprset.spr"
    donor_idx = args.rebuilt / "sprindex.dat"
    out_spr = args.output / "acsprset.spr"
    out_idx = args.output / "sprindex.dat"

    ids = selected_ids(args)
    if any(i < 0 for i in ids):
        raise ValueError("sprite IDs must be nonnegative")
    keep_original = set(args.keep_original)
    if keep_original - set(ids):
        raise ValueError("--keep-original IDs must also be selected with --sprite or --patch-dir")
    orig = index_read(orig_idx, 11)
    donor = index_read(donor_idx, 2)
    if orig["count"] != donor["count"] or orig["file_id"] != donor["file_id"]:
        raise ValueError("index sprite counts or IDs differ")
    if orig["widths"] != donor["widths"] or orig["heights"] != donor["heights"]:
        raise ValueError("sprite dimensions differ between indexes; refusing to rebuild")
    if ids[-1] >= orig["count"]:
        raise ValueError(f"sprite {ids[-1]} exceeds maximum ID {orig['count'] - 1}")
    for path, version, index in [(orig_spr, 11, orig), (donor_spr, 6, donor)]:
        file_id, count = sprite_header(path, version)
        if (file_id, count) != (index["file_id"], index["count"]):
            raise ValueError(f"{path}: header and index ID/count mismatch")

    if args.output.resolve() in (args.original.resolve(), args.rebuilt.resolve()):
        raise ValueError("output directory must differ from input directories")
    if out_spr.exists() or out_idx.exists():
        raise FileExistsError(f"output already exists in {args.output}; choose a new directory")

    orig_size = orig_spr.stat().st_size
    donor_size = donor_spr.stat().st_size
    # This algorithm is safe only if the original cache stores its records
    # in increasing sprite-ID order. Zniw's original v11 index does.
    entries = [(i, offset) for i, offset in enumerate(orig["offsets"]) if offset]
    if not entries:
        raise ValueError("original cache has no sprite records")
    if entries[0][1] < 24 or entries[-1][1] >= orig_size:
        raise ValueError("original cache has invalid sprite record offsets")
    if any(b[1] <= a[1] for a, b in zip(entries, entries[1:])):
        raise ValueError("original cache offsets are not strictly increasing in sprite-ID order")
    if any(orig["offsets"][i] == 0 for i in ids):
        raise ValueError("a selected sprite has no original record")

    args.output.mkdir(parents=True, exist_ok=True)
    selected = set(ids)
    print(f"Original: v11 RLE, {orig['count']} sprites, {orig_size:,} bytes")
    print(f"Donor:    v6 RLE, {donor['count']} sprites, {donor_size:,} bytes")
    print(f"Rebuilding in sprite-ID order; replacing {len(ids)} sprite(s): "
          f"{', '.join(map(str, ids[:15]))}{' ...' if len(ids) > 15 else ''}")

    try:
        with orig_spr.open("rb") as source, donor_spr.open("rb") as donor_file, out_spr.open("xb") as dest:
            # Preserve the complete v11 header and any bytes before sprite 0.
            copy_range(source, dest, 0, entries[0][1])

            for position, (sprite_id, start) in enumerate(entries):
                end = entries[position + 1][1] if position + 1 < len(entries) else orig_size
                new_offset = dest.tell()
                struct.pack_into("<Q", orig["data"], orig["offsets_offset"] + 8 * sprite_id, new_offset)

                if sprite_id not in selected or sprite_id in keep_original:
                    # Preserve all bytes of this original sprite, including any padding.
                    copy_range(source, dest, start, end - start)
                    continue

                old_bpp, old_w, old_h, old_record_end = sprite_record(source, orig_spr, start, orig_size)
                if old_record_end > end:
                    raise ValueError(f"sprite {sprite_id}: original record overlaps the next sprite")
                donor_offset = donor["offsets"][sprite_id]
                new_bpp, new_w, new_h, donor_record_end = sprite_record(
                    donor_file, donor_spr, donor_offset, donor_size
                )
                if (old_bpp, old_w, old_h) != (new_bpp, new_w, new_h):
                    raise ValueError(f"sprite {sprite_id}: color depth/dimensions changed: "
                                     f"{(old_bpp, old_w, old_h)} -> {(new_bpp, new_w, new_h)}")
                if (new_w, new_h) != (orig["widths"][sprite_id], orig["heights"][sprite_id]):
                    raise ValueError(f"sprite {sprite_id}: record dimensions disagree with SPRINDEX")

                # Put the translated record at its *logical* position in the file.
                copy_range(donor_file, dest, donor_offset, donor_record_end - donor_offset)
                # Preserve any unknown bytes/padding following the original record.
                copy_range(source, dest, old_record_end, end - old_record_end)

        with out_idx.open("xb") as dest:
            dest.write(orig["data"])
    except Exception:
        out_spr.unlink(missing_ok=True)
        out_idx.unlink(missing_ok=True)
        raise

    print(f"Output:   v11 RLE, {out_spr.stat().st_size:,} bytes")
    replaced_count = len(ids) - len(keep_original)
    print(f"Recomputed {len(entries)} 64-bit offsets; kept {len(entries) - replaced_count} "
          f"original sprite records and replaced {replaced_count}.")
    if keep_original:
        print(f"Diagnostic: original v11 records kept for: {', '.join(map(str, sorted(keep_original)))}")
    print(f"Files written: {out_spr} and {out_idx}")
    print("EXPERIMENTAL: verify sprite 14167 and the missing vine in game.")


if __name__ == "__main__":
    main()
