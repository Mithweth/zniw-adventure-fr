#!/usr/bin/env python3
"""Render Zniw bitmap font glyphs without resampling.

Examples:
  python render_bitmap.py --text 'Who are you?' --output who.png
  python render_bitmap.py --text 'Hello\nworld!' --output hello.png --width 220 --height 140
  python render_bitmap.py --text 'Impasse !' --output sprite.tga --mode ags

The font is an independent set of transparent PNG glyphs + font.json.
"""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import math
from PIL import Image

class BitmapFont:
    def __init__(self, directory: str | Path):
        self.directory = Path(directory)
        self.meta = json.loads((self.directory / 'font.json').read_text(encoding='utf-8'))
        self.glyphs = self.meta['glyphs']
        self._images = {}

    def glyph(self, char):
        if char not in self.glyphs:
            raise ValueError(f'Character not found in font: {char!r} (U+{ord(char):04X})')
        if char not in self._images:
            self._images[char] = Image.open(self.directory / self.glyphs[char]['file']).convert('RGBA')
        return self._images[char]

    def positions(self, line):
        x = 0.0
        out = []
        for char in line:
            if char == ' ':
                x += self.meta['space_advance']
                continue
            glyph = self.glyphs.get(char)
            if glyph is None:
                raise ValueError(f'Character not found in font: {char!r} (U+{ord(char):04X})')
            out.append((char, round(x + glyph['x_offset']), glyph['y_offset']))
            x += glyph['advance']
        return out

    def render(self, text, width=220, height=140, align='center', color=(0, 0, 0, 255)):
        lines = text.split('\n')
        n = len(lines)
        # Baselines measured in the supplied original 220x140 dialogue sprites.
        first_baseline = {1:67, 2:51, 3:39}.get(n, 67-14*(n-1))
        line_height = self.meta['line_height']
        canvas = Image.new('RGBA',(width,height),(0,0,0,0))
        for li,line in enumerate(lines):
            positions = self.positions(line)
            if not positions:
                continue
            left = min(x for char,x,y in positions)
            right = max(x + self.glyphs[char]['width'] for char,x,y in positions)
            if align == 'center': shift = math.floor((width-(right-left))/2-left+0.5)
            elif align == 'right': shift = width-right
            else: shift = -left
            baseline = first_baseline + li*line_height
            for char,x,y in positions:
                glyph = self.glyph(char)
                mask = glyph.getchannel('A')
                patch = Image.new('RGBA',glyph.size,color)
                patch.putalpha(mask.point(lambda a: round(a*color[3]/255)))
                canvas.alpha_composite(patch,(x+shift,baseline+y))
        return canvas


def save_ags_tga(image: Image.Image, path: str | Path) -> None:
    """Save 32-bit RLE TGA with magenta transparent RGB and AGS-style header.

    This matches the characteristics of the tested 19546.fixed.tga:
    top-left origin and zero alpha bits declared in the TGA descriptor.
    """
    image = image.convert('RGBA')
    image.putdata([
        (255, 0, 255, 0) if a == 0 else (r, g, b, a)
        for r, g, b, a in image.get_flattened_data()
    ])
    image.save(path, format='TGA', compression='tga_rle', orientation=-1)
    # Pillow declares 8 alpha bits (0x28); the original AGS TGA declares 0 (0x20).
    with open(path, 'r+b') as file:
        file.seek(17)
        file.write(b'\x00')

if __name__ == '__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--text',required=True,help='Texte to write; use \\n for multi-lines')
    parser.add_argument('--output',required=True)
    parser.add_argument('--width',type=int,default=220)
    parser.add_argument('--height',type=int,default=140)
    parser.add_argument('--align',choices=['left','center','right'],default='center')
    parser.add_argument('--mode', choices=['alpha', 'ags'], default='alpha',
                        help='alpha: usual render; ags: TGA RLE with transparent magenta')
    args=parser.parse_args()
    font=BitmapFont(Path(__file__).resolve().parent)
    im=font.render(args.text.replace('\\n','\n'),args.width,args.height,args.align)
    if args.mode == 'ags':
        if Path(args.output).suffix.lower() != '.tga':
            parser.error('AGS mode needs a .tga file')
        save_ags_tga(im, args.output)
    else:
        im.save(args.output)
    print(f'Created : {args.output} ({im.width}x{im.height})')
