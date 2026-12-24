#!/usr/bin/env python3
"""Generate FedoraPI brand assets: Universal Blue mark + FedoraPI lockup.

Source mark: the monochrome ublue-logo-symbolic.svg shipped in the image
(single path, 296x296). Text: Comfortaa Bold rendered with PIL and traced
to SVG paths with potrace, so every surface is pixel-identical without
needing the font installed.

Outputs (into the repo tree paths passed on the command line):
  lockup light (flat UBlue blue) and dark (all white), mark-only variants,
  Chairlift wordmark SVGs, and the fastfetch ASCII art.
"""
import io
import os
import re
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

REPO = sys.argv[1] if len(sys.argv) > 1 else '.'
FONT = os.environ.get('COMFORTAA_TTF', '/tmp/opencode/comfortaa/Comfortaa.ttf')
MARK_SVG = '/usr/share/icons/hicolor/scalable/actions/ublue-logo-symbolic.svg'
WORK = '/tmp/opencode/brand'
os.makedirs(WORK, exist_ok=True)
if not os.path.exists(f'{WORK}/mark-black.png'):
    subprocess.run(['magick', '-background', 'none', '-density', '600', MARK_SVG,
                    f'{WORK}/mark-black.png'], check=True)
BLUE = (0x35, 0x50, 0xEC)
WHITE = (255, 255, 255)


def mark_rgba(size, color):
    """UBlue mark recolored flat: RGB = color, alpha from the source render."""
    src = Image.open('/tmp/opencode/brand/mark-black.png').convert('RGBA')
    src = src.resize((size, size), Image.LANCZOS)
    out = Image.new('RGBA', (size, size), (*color, 0))
    alpha = src.getchannel('A')
    out.putalpha(alpha)
    return out


def text_image(w_target, color):
    """FedoraPI in Comfortaa Bold, rendered and trimmed to its bbox."""
    font = ImageFont.truetype(FONT, 400)
    font.set_variation_by_name('Bold')
    probe = Image.new('RGBA', (10, 10))
    d = ImageDraw.Draw(probe)
    bbox = d.textbbox((0, 0), 'FedoraPI', font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    scale = w_target / tw
    big = Image.new('RGBA', (int(tw * scale) + 8, int(th * scale) + 8), (0, 0, 0, 0))
    bd = ImageDraw.Draw(big)
    f2 = ImageFont.truetype(FONT, int(400 * scale))
    f2.set_variation_by_name('Bold')
    # Slight stroke: a touch heavier letters (owner request 2026-12-24,
    # the thin strokes read fragile at About/GDM sizes).
    bd.text((4 - bbox[0] * scale, 4 - bbox[1] * scale), 'FedoraPI', font=f2,
            fill=(*color, 255), stroke_width=max(1, int(f2.size * 0.02)),
            stroke_fill=(*color, 255))
    return big.crop(big.getbbox())


def lockup(canvas_w, canvas_h, color):
    """Icon left + FedoraPI text, centered composition on a transparent canvas."""
    img = Image.new('RGBA', (canvas_w, canvas_h), (0, 0, 0, 0))
    icon_h = int(canvas_h * 0.84)
    icon = mark_rgba(icon_h, color)
    gap = int(canvas_h * 0.14)
    margin = int(canvas_h * 0.10)
    text_w = canvas_w - icon_h - gap - 2 * margin
    text = text_image(text_w, color)
    # Fit text INSIDE its box (width-bound): an earlier version scaled by
    # height only, overflowed the canvas and clipped the final "I" (and
    # pushed the icon off the left edge) in About/GDM.
    th_target = int(canvas_h * 0.52)
    scale = min(text_w / text.width, th_target / text.height)
    if scale != 1.0:
        text = text.resize((max(1, int(text.width * scale)), max(1, int(text.height * scale))), Image.LANCZOS)
    total_w = icon.width + gap + text.width
    x0 = (canvas_w - total_w) // 2
    y_icon = (canvas_h - icon.height) // 2
    y_text = (canvas_h - text.height) // 2 + int(canvas_h * 0.03)
    img.alpha_composite(icon, (x0, y_icon))
    img.alpha_composite(text, (x0 + icon.width + gap, y_text))
    return img


def save(img, path):
    img.save(path)
    print('wrote', path, img.size)


def main():
    pix = f'{REPO}/iso/files/usr/share/pixmaps'
    icons512 = f'{REPO}/iso/files/usr/share/icons/hicolor/512x512/apps'
    share = f'{REPO}/iso/files/usr/share/fedorapi'

    light = lockup(279 * 4, 80 * 4, BLUE)
    dark = lockup(279 * 4, 80 * 4, WHITE)
    save(light.resize((279, 80), Image.LANCZOS), f'{pix}/fedora_logo_med.png')
    save(dark.resize((279, 80), Image.LANCZOS), f'{pix}/fedora_whitelogo_med.png')
    save(light.resize((521, 164), Image.LANCZOS), f'{pix}/fedora-logo.png')
    save(light.resize((150, 47), Image.LANCZOS), f'{pix}/fedora-logo-small.png')
    save(light.resize((279, 80), Image.LANCZOS), f'{pix}/fedorapi.png')
    save(light.resize((279, 80), Image.LANCZOS), f'{icons512}/fedorapi.png')
    save(dark.resize((149, 43), Image.LANCZOS), f'{pix}/fedora-gdm-logo.png')

    save(mark_rgba(252, BLUE), f'{pix}/fedora-logo-icon.png')
    save(mark_rgba(252, WHITE), f'{pix}/system-logo-white.png')
    save(mark_rgba(252, BLUE), f'{pix}/fedora-logo-sprite.png')

    # --- Chairlift wordmarks: SVG with the mark path + traced text paths ---
    svg = io.open(MARK_SVG, encoding='utf-8').read()
    vb = re.search(r'viewBox="([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+)"', svg)
    mark_tag = re.search(r'<path\b[^>]*>', svg, re.S).group(0)
    mark_tag = re.sub(r'fill="[^"]*"', 'fill="{FILL}"', mark_tag)
    mw = float(vb.group(3))

    # traced text (on white: potrace ignores alpha)
    txt = text_image(1600, (0, 0, 0))
    txt_path = '/tmp/opencode/brand/text-black.bmp'
    bg = Image.new('RGBA', txt.size, (255, 255, 255, 255))
    bg.alpha_composite(txt)
    bg.convert('RGB').save(txt_path)
    subprocess.run(['potrace', '--svg', '-o', '/tmp/opencode/brand/text.svg', txt_path], check=True)
    tsvg = io.open('/tmp/opencode/brand/text.svg', encoding='utf-8').read()
    tvb = re.search(r'viewBox="([\d.\-]+) ([\d.\-]+) ([\d.]+) ([\d.]+)"', tsvg)
    # potrace wraps paths in <g transform="scale(0.1,-0.1) ..."> (pixel
    # coords, y-flipped): keep that group verbatim, nested transforms compose.
    # Its own fill="#000000" would override ours, so templatize it.
    text_group = re.search(r'<g transform="[^"]*"[^>]*>.*?</g>', tsvg, re.S).group(0)
    text_group = text_group.replace('fill="#000000"', 'fill="{FILL}"')
    tw0, th0 = float(tvb.group(3)), float(tvb.group(4))

    TW, TH = 132.291, 63.499
    # Bigger presence in the Chairlift header (owner request 2026-12-24):
    # fill ~98% of the width and ~94% of the height of the viewBox.
    icon_h = TH * 0.90
    gap = TH * 0.16
    text_h = TH * 0.48
    text_w = tw0 * (text_h / th0)
    total = icon_h + gap + text_w
    scale = min((TW * 0.98) / total, (TH * 0.94) / icon_h)
    icon_h, gap, text_h, text_w = icon_h * scale, gap * scale, text_h * scale, text_w * scale
    x0 = (TW - (icon_h + gap + text_w)) / 2
    y_icon = (TH - icon_h) / 2
    y_text = (TH - text_h) / 2 + TH * 0.04
    iscale = icon_h / mw
    tscale = text_h / th0

    def build(fill):
        mt = f'translate({x0:.4f} {y_icon:.4f}) scale({iscale:.6f})'
        tt = f'translate({x0 + icon_h + gap:.4f} {y_text:.4f}) scale({tscale:.6f})'
        icon_tag = mark_tag.replace('{FILL}', fill)
        icon_tag = icon_tag[:-2] + f' transform="{mt}"/>' if icon_tag.endswith('/>') else icon_tag
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="500" height="240" '
                f'viewBox="0 0 {TW} {TH}">\n'
                f'{icon_tag}\n'
                f'<g transform="{tt}">{text_group.replace("{FILL}", fill)}</g>\n</svg>\n')

    io.open(f'{share}/chairlift-wordmark-light.svg', 'w', encoding='utf-8').write(build('#3550EC'))
    io.open(f'{share}/chairlift-wordmark-dark.svg', 'w', encoding='utf-8').write(build('#ffffff'))
    print('wrote chairlift wordmarks')

    # --- fastfetch ASCII: blue block cells from the mark mask ---
    mark = mark_rgba(400, BLUE).convert('RGBA')
    cols, rows = 20, 10
    small = mark.resize((cols, rows), Image.BOX)
    px = small.load()
    lines = []
    for y in range(rows):
        row = ''
        for x in range(cols):
            r, g, b, a = px[x, y]
            row += '\x1b[1;34m██\x1b[m' if a > 110 else '  '
        lines.append(row.rstrip())
    while lines and not lines[0].strip().strip('\x1b[m '):
        lines.pop(0)
    while lines and not lines[-1].strip().strip('\x1b[m '):
        lines.pop()
    io.open(f'{share}/fastfetch-ublue.txt', 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('wrote fastfetch-ublue.txt (%d rows)' % len(lines))


if __name__ == '__main__':
    main()
