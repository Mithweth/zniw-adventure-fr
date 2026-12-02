#!/usr/bin/env python3
"""Remove AGS Translation Editor extended options for the AGS 3.5 runtime."""
import argparse
from pathlib import Path

END = b'\xff\xff\xff\xff\x00\x00\x00\x00'
MARKER = b'\x00\x00\x00\x00ext_sopts\x00'


def fix(data: bytes) -> bytes:
    if not data.startswith(b'AGSTranslation\x00'):
        raise ValueError('Not an AGS translation file (invalid signature)')
    if data.endswith(END):
        return data  # Already compatible
    pos = data.rfind(MARKER)
    if pos < 0 or not data.endswith(b'\xff\xff\xff\xff'):
        raise ValueError('Unrecognized TRA ending; refusing to modify it')
    # The marker must follow the classic 12-byte block 3 payload.
    block3 = b'\x03\x00\x00\x00\x0c\x00\x00\x00' + b'\xff' * 12
    if data[pos - len(block3):pos] != block3:
        raise ValueError('Expected AGS block 3 not found before ext_sopts')
    return data[:pos] + END


def main():
    parser = argparse.ArgumentParser(description='Fix an AGS TRA extended ending for AGS 3.5')
    parser.add_argument('input', type=Path, help='Compiled .tra file')
    parser.add_argument('-o', '--output', type=Path, help='Output path (default: <stem>_AGS35.tra)')
    args = parser.parse_args()
    source = args.input
    target = args.output or source.with_name(source.stem + '_AGS35.tra')
    if source.resolve() == target.resolve():
        parser.error('Output must differ from input to preserve the original')
    data = source.read_bytes()
    result = fix(data)
    target.write_bytes(result)
    print(f'{source.name}: {len(data)} bytes -> {target.name}: {len(result)} bytes')
    print('Already compatible.' if result == data else 'Extended options removed; AGS 3.5 ending restored.')


if __name__ == '__main__':
    main()
