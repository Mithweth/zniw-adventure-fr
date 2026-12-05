#!/usr/bin/env python3
"""Extract/replace backgrounds (including animated frames) of AGS CRM v33 rooms (32-bit).

Requires Pillow (pip install Pillow). Does not depend on Windows, .NET or AGS.

  python3 ags_crm_background_v4.py info room100.crm
  python3 ags_crm_background_v4.py extract-all room100.crm frames/
  python3 ags_crm_background_v4.py extract room100.crm polish.png --frame 1
  python3 ags_crm_background_v4.py replace room100.crm french.png room100_fr.crm --frame 1

The patcher preserves the original alpha bytes, palette, masks, scripts and
all blocks other than the compressed primary background. The input PNG must
have exactly the same dimensions as the original background.

Only CRM v33 / 32-bit primary backgrounds are currently supported.
Animated-background frames (CRM block 6) are decoded and can be replaced individually.
All unrelated blocks, room scripts, masks and other frames are preserved.
The file is rejected if its image structure cannot be verified; it is never modified in place.
"""
import argparse
import hashlib
from pathlib import Path
import struct

from PIL import Image

RING_SIZE = 4096


def u32(b, p):
    return struct.unpack_from('<I', b, p)[0]


def u64(b, p):
    return struct.unpack_from('<Q', b, p)[0]


def decode_lzss(src: bytes, expected_size: int) -> bytes:
    """Decode the AGS LZSS format (historically named LZW in AGS)."""
    if not 0 < expected_size <= 128 * 1024 * 1024:
        raise ValueError('Invalid decompressed size')
    out = bytearray(expected_size)
    ring = bytearray(RING_SIZE)
    r = RING_SIZE - 16
    s = 0
    d = 0
    while s < len(src) and d < expected_size:
        flags = src[s]
        s += 1
        for bit in range(8):
            if flags & (1 << bit):
                if s + 2 > len(src):
                    raise ValueError('Truncated LZSS reference')
                code = src[s] | (src[s + 1] << 8)
                s += 2
                count = (code >> 12) + 3
                ref = (r - code - 1) & (RING_SIZE - 1)
                if d + count > expected_size:
                    raise ValueError('LZSS reference exceeds output')
                for _ in range(count):
                    val = ring[ref]
                    out[d] = val
                    ring[r] = val
                    d += 1
                    r = (r + 1) & (RING_SIZE - 1)
                    ref = (ref + 1) & (RING_SIZE - 1)
            else:
                if s >= len(src):
                    raise ValueError('Truncated LZSS literal')
                val = src[s]
                s += 1
                out[d] = val
                ring[r] = val
                d += 1
                r = (r + 1) & (RING_SIZE - 1)
            if d == expected_size or s == len(src):
                break
    if d != expected_size or s != len(src):
        raise ValueError(f'LZSS size mismatch: decoded {d}/{expected_size}, consumed {s}/{len(src)}')
    return bytes(out)


def encode_lzss(data: bytes) -> bytes:
    """Greedy AGS-compatible LZSS encoder, with 4-KiB window and 18-byte matches."""
    out = bytearray()
    p = 0
    n = len(data)
    while p < n:
        flags_pos = len(out)
        out.append(0)
        flags = 0
        for bit in range(8):
            if p >= n:
                break
            # bytes.rfind runs in C and keeps this implementation fast even
            # for multi-megabyte backgrounds.
            previous = (data.rfind(data[p:p+3], max(0, p - RING_SIZE), p)
                        if p + 3 <= n else -1)
            if previous >= 0:
                limit = min(18, n - p)
                length = 3
                while length < limit and data[previous + length] == data[p + length]:
                    length += 1
                flags |= 1 << bit
                code = ((length - 3) << 12) | (p - previous - 1)
                out.extend(struct.pack('<H', code))
                p += length
            else:
                out.append(data[p])
                p += 1
        out[flags_pos] = flags
    return bytes(out)


def parse_blocks(data: bytes):
    if len(data) < 12:
        raise ValueError('CRM too small')
    version = struct.unpack_from('<H', data, 0)[0]
    if version != 33:
        raise ValueError(f'Unsupported CRM version {version}; expected 33')
    blocks = []
    p = 2
    while p < len(data):
        kind = data[p]
        if kind == 255:
            if p != len(data) - 1:
                raise ValueError('Unexpected bytes after CRM terminator')
            return blocks
        if kind == 0:
            raise ValueError('Extension blocks not yet supported')
        if p + 9 > len(data):
            raise ValueError('Truncated CRM block header')
        length = u64(data, p + 1)
        start = p + 9
        end = start + length
        if end > len(data):
            raise ValueError(f'CRM block {kind} exceeds file')
        blocks.append((kind, p, start, end))
        p = end
    raise ValueError('Missing CRM terminator')


def skip_mask(data: bytes, start: int) -> int:
    if start + 4 > len(data):
        raise ValueError('Truncated mask dimensions')
    w, h = struct.unpack_from('<HH', data, start)
    if not 1 <= w <= 8192 or not 1 <= h <= 8192:
        raise ValueError('Implausible mask dimensions')
    pixels = w * h
    p = start + 4
    written = 0
    while written < pixels:
        if p >= len(data):
            raise ValueError('Truncated RLE mask')
        control = struct.unpack_from('<b', data, p)[0]
        p += 1
        if control < 0:
            p += 1
            written += 1 - control
        else:
            p += control + 1
            written += control + 1
        if p > len(data) or written > pixels:
            raise ValueError('Invalid RLE mask')
    p += 768  # RLE mask's 256-entry RGB palette
    if p > len(data):
        raise ValueError('Truncated mask palette')
    return p


def locate_primary_background(main: bytes, bpp: int):
    """Find the image by its 4 trailing RLE masks; no hard-coded offsets."""
    matches = []
    # The LZSS bitmap consists of a 1024-byte palette, two 32-bit lengths,
    # compressed image, then region/walkarea/walkbehind/hotspot RLE masks.
    for p in range(1024, len(main) - 12):
        size = u32(main, p)
        compressed_size = u32(main, p + 4)
        if size < 8 + 32 * 32 * bpp or size > 128 * 1024 * 1024:
            continue
        if (size - 8) % bpp or compressed_size < 16:
            continue
        end = p + 8 + compressed_size
        if end + 4 > len(main):
            continue
        try:
            q = end
            for _ in range(4):
                q = skip_mask(main, q)
            if q != len(main):
                continue
            raw = decode_lzss(main[p + 8:end], size)
            stride, height = struct.unpack_from('<II', raw)
            if (stride % bpp == 0 and stride >= bpp * 32 and
                    32 <= height <= 8192 and stride * height + 8 == size):
                matches.append((p, end, stride // bpp, height, raw))
        except (ValueError, struct.error):
            continue
    if len(matches) != 1:
        raise ValueError(f'Expected exactly one verified background, found {len(matches)}')
    return matches[0]


def load_room(path):
    data = Path(path).read_bytes()
    blocks = parse_blocks(data)
    primary = [block for block in blocks if block[0] == 1]
    if len(primary) != 1:
        raise ValueError('Expected one main block')
    # Animation frames live in separate CRM block(s), type 6. We do not
    # parse or modify them when editing the primary background (frame 0).
    # Their bytes are validated as unchanged during the replacement.
    _, hdr, begin, end = primary[0]
    main = data[begin:end]
    bpp = u32(main, 0)
    if bpp != 4:
        raise ValueError(f'Only 32-bit backgrounds supported (got {bpp * 8}-bit)')
    image_pos, image_end, width, height, raw = locate_primary_background(main, bpp)
    return data, blocks, (hdr, begin, end, main, image_pos, image_end, width, height, raw)


def background_image(width, height, raw):
    # AGS stores 32-bit pixels as BGRA, often with a *zero* alpha channel.
    # Room backgrounds are opaque; drop alpha when exporting for editing.
    return Image.frombytes('RGBA', (width, height), raw[8:], 'raw', 'BGRA').convert('RGB')


def replace_background(input_crm, input_image, output_crm):
    data, blocks, (hdr, begin, end, main, pos, image_end, width, height, raw) = load_room(input_crm)
    with Image.open(input_image) as source:
        if source.size != (width, height):
            raise ValueError(f'PNG dimensions {source.size} differ from CRM {(width, height)}')
        rgb = source.convert('RGB')
    # Preserve original alpha bytes, including the all-zero alpha commonly
    # present in AGS 32-bit backgrounds.
    old_rgba = Image.frombytes('RGBA', (width, height), raw[8:], 'raw', 'BGRA')
    r, g, b = rgb.split()
    a = old_rgba.getchannel('A')
    new_rgba = Image.merge('RGBA', (r, g, b, a))
    new_raw = raw[:8] + new_rgba.tobytes('raw', 'BGRA')
    packed = encode_lzss(new_raw)
    new_main = (main[:pos] + struct.pack('<II', len(new_raw), len(packed)) +
                packed + main[image_end:])
    patched = (data[:hdr+1] + struct.pack('<Q', len(new_main)) +
               new_main + data[end:])
    # In-memory round-trip and non-image byte preservation checks.
    if decode_lzss(packed, len(new_raw)) != new_raw:
        raise ValueError('Compressed image failed round-trip')
    new_blocks = parse_blocks(patched)
    if [(k, patched[s:e]) for k, _, s, e in new_blocks if k != 1] != [
            (k, data[s:e]) for k, _, s, e in blocks if k != 1]:
        raise ValueError('Non-main blocks changed unexpectedly')
    if new_main[:pos] != main[:pos] or new_main[pos+8+len(packed):] != main[image_end:]:
        raise ValueError('Non-image bytes in main block changed')
    if Path(input_crm).resolve() == Path(output_crm).resolve():
        raise ValueError('Refusing to overwrite original CRM')
    Path(output_crm).write_bytes(patched)
    # Read the generated file back and validate its primary background.
    _, _, (_, _, _, _, _, _, check_w, check_h, check_raw) = load_room(output_crm)
    if (check_w, check_h, check_raw) != (width, height, new_raw):
        Path(output_crm).unlink(missing_ok=True)
        raise ValueError('Generated CRM failed full verification')
    return len(packed), len(patched)



def animated_frames(data: bytes, blocks, width: int, height: int):
    """Return [(image header offset, image end offset, decompressed BGRA)] for frames 1+.

    For CRM v33 the animated-background block starts with a frame-count byte,
    a speed byte and *frame_count* bytes of palette-sharing flags.
    It is followed by one 1024-byte palette and one LZSS bitmap per
    additional frame. Therefore the header is 2 + frame_count bytes long,
    NOT always 4 bytes (as incorrectly assumed in v3).
    """
    matches = [(hdr, start, end) for kind, hdr, start, end in blocks if kind == 6]
    if not matches:
        return None, []
    if len(matches) != 1:
        raise ValueError('Expected one animated-background block')
    hdr, start, end = matches[0]
    chunk = data[start:end]
    if len(chunk) < 4:
        raise ValueError('Truncated animated-background header')
    frame_count, speed = chunk[0], chunk[1]
    if frame_count < 2 or frame_count > 64:
        raise ValueError(f'Implausible animated background frame count: {frame_count}')
    pos = 2 + frame_count  # one palette-sharing flag per frame, including frame 0
    if pos > len(chunk):
        raise ValueError('Truncated palette-sharing flags')
    palette_sharing = chunk[2:pos]  # retained verbatim on replacement
    if any(flag not in (0, 1) for flag in palette_sharing):
        raise ValueError(f'Unexpected palette-sharing flags: {palette_sharing.hex()}')
    frames = []
    for frame_number in range(1, frame_count):
        if pos + 1024 + 8 > len(chunk):
            raise ValueError(f'Truncated animated frame {frame_number}')
        pos += 1024  # palette, retained verbatim
        image_header = pos
        raw_size, compressed_size = struct.unpack_from('<II', chunk, pos)
        pos += 8
        image_end = pos + compressed_size
        if image_end > len(chunk):
            raise ValueError(f'Frame {frame_number} exceeds animated block')
        raw = decode_lzss(chunk[pos:image_end], raw_size)
        stride, h = struct.unpack_from('<II', raw)
        if (stride, h) != (width * 4, height) or raw_size != 8 + width * height * 4:
            raise ValueError(f'Frame {frame_number} dimensions do not match primary background')
        frames.append((image_header, image_end, raw))
        pos = image_end
    if pos != len(chunk):
        raise ValueError(f'Unexpected trailing data in animated-background block ({len(chunk)-pos} bytes)')
    return (hdr, start, end, chunk, speed), frames


def room_frames(path):
    data, blocks, primary = load_room(path)
    _, _, _, _, _, _, width, height, raw0 = primary
    animation, others = animated_frames(data, blocks, width, height)
    return data, blocks, primary, animation, [raw0] + [raw for _, _, raw in others]


def replace_animated_frame(input_crm, input_image, output_crm, frame_number):
    data, blocks, primary, animation, raw_frames = room_frames(input_crm)
    if not 1 <= frame_number < len(raw_frames):
        raise ValueError(f'Frame {frame_number} unavailable (0..{len(raw_frames)-1})')
    _, _, _, _, _, _, width, height, _ = primary
    hdr, begin, end, chunk, speed = animation
    _, frames = animated_frames(data, blocks, width, height)
    pos, image_end, old_raw = frames[frame_number - 1]
    with Image.open(input_image) as source:
        if source.size != (width, height):
            raise ValueError(f'PNG dimensions {source.size} differ from CRM {(width, height)}')
        rgb = source.convert('RGB')
    old_rgba = Image.frombytes('RGBA', (width, height), old_raw[8:], 'raw', 'BGRA')
    r, g, b = rgb.split()
    new_rgba = Image.merge('RGBA', (r, g, b, old_rgba.getchannel('A')))
    new_raw = old_raw[:8] + new_rgba.tobytes('raw', 'BGRA')
    packed = encode_lzss(new_raw)
    new_chunk = (chunk[:pos] + struct.pack('<II', len(new_raw), len(packed)) +
                 packed + chunk[image_end:])
    patched = data[:hdr+1] + struct.pack('<Q', len(new_chunk)) + new_chunk + data[end:]
    if decode_lzss(packed, len(new_raw)) != new_raw:
        raise ValueError('Compressed image failed round-trip')
    if new_chunk[:pos] != chunk[:pos] or new_chunk[pos+8+len(packed):] != chunk[image_end:]:
        raise ValueError('Unexpected non-image change inside animated block')
    new_blocks = parse_blocks(patched)
    if [(k, patched[s:e]) for k, _, s, e in new_blocks if k != 6] != [
            (k, data[s:e]) for k, _, s, e in blocks if k != 6]:
        raise ValueError('Unrelated CRM blocks changed')
    if Path(input_crm).resolve() == Path(output_crm).resolve():
        raise ValueError('Refusing to overwrite original CRM')
    Path(output_crm).write_bytes(patched)
    try:
        _, _, _, _, check_frames = room_frames(output_crm)
        if len(check_frames) != len(raw_frames) or any(
                check != (new_raw if i == frame_number else raw_frames[i])
                for i, check in enumerate(check_frames)):
            raise ValueError('Generated CRM failed complete frame verification')
    except Exception:
        Path(output_crm).unlink(missing_ok=True)
        raise
    return len(packed), len(patched)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest='action', required=True)
    p = sub.add_parser('info', help='List all backgrounds in the CRM')
    p.add_argument('crm')
    p = sub.add_parser('extract', help='Extract one background as PNG')
    p.add_argument('crm')
    p.add_argument('png')
    p.add_argument('--frame', type=int, default=0, help='Background frame number (default: 0)')
    p = sub.add_parser('extract-all', help='Extract every background into a directory')
    p.add_argument('crm')
    p.add_argument('directory')
    p = sub.add_parser('replace', help='Replace one background with a PNG')
    p.add_argument('crm')
    p.add_argument('png')
    p.add_argument('output_crm')
    p.add_argument('--frame', type=int, default=0, help='Background frame number (default: 0)')
    args = parser.parse_args()
    if args.action == 'replace':
        if args.frame == 0:
            packed_size, file_size = replace_background(args.crm, args.png, args.output_crm)
        else:
            packed_size, file_size = replace_animated_frame(args.crm, args.png, args.output_crm, args.frame)
        print(f'Written {args.output_crm} ({file_size:,} bytes; compressed frame {packed_size:,} bytes)')
        return
    data, blocks, primary, animation, frames = room_frames(args.crm)
    width, height = primary[6], primary[7]
    if args.action == 'info':
        print(f'CRM version 33; {len(data):,} bytes; blocks: ' +
              ', '.join(f'{kind} ({stop-start:,} bytes)' for kind, _, start, stop in blocks))
        print(f'{len(frames)} background(s): {width}x{height}, 32-bit BGRA')
        if animation:
            print(f'Animated background speed: {animation[4]}')
        for i, raw in enumerate(frames):
            print(f'  frame {i}: SHA256 {hashlib.sha256(raw).hexdigest()}')
    elif args.action == 'extract':
        if not 0 <= args.frame < len(frames):
            raise ValueError(f'Frame {args.frame} unavailable (0..{len(frames)-1})')
        background_image(width, height, frames[args.frame]).save(args.png)
        print(f'Extracted frame {args.frame} -> {args.png} ({width}x{height})')
    else:
        out = Path(args.directory)
        out.mkdir(parents=True, exist_ok=True)
        for i, raw in enumerate(frames):
            filename = out / f'{Path(args.crm).stem}_frame{i}.png'
            background_image(width, height, raw).save(filename)
            print(f'Extracted frame {i} -> {filename}')


if __name__ == '__main__':
    main()
