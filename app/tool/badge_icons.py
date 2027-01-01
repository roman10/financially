#!/usr/bin/env python3
"""Makes the icons of the debug and the QA build from those of the release.

Run it in `app` after the release's icons have changed. It needs Pillow and NumPy:

    python3 tool/badge_icons.py

Each build has a colour of its own behind the purse, and its name on it. Below 48 pixels nobody could
read the name, so there is only the colour. Where the system chooses the colours, there is only the name.
"""

import json
import shutil
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

APP = Path(__file__).resolve().parent.parent
MAC = APP / 'macos/Runner/Assets.xcassets'
PHONE = APP / 'ios/Runner/Assets.xcassets'
ANDROID = APP / 'android/app/src'
LINUX = APP / 'linux/icons'
FONT = APP / 'fonts/Figtree.ttf'

PLUM, NIGHT, APRICOT, CREAM = (111, 29, 77), (24, 19, 21), (240, 138, 93), (255, 243, 234)

# The word on the purse, the colour behind it, the same for a dark home screen, the end of the name of
# the icon for Apple, and the folder for Android.
BUILDS = [
    ('DEBUG', (24, 84, 160), (10, 34, 66), 'Debug', 'debug'),
    ('QA', (0, 112, 100), (0, 46, 41), 'QA', 'profile'),
]
LEAST_FOR_WORD = 48


def body_of(image):
    """Where the pale part of the purse is: left, top, right, bottom."""
    pixels = np.asarray(image.convert('RGBA')).astype(int)
    pale = (pixels[..., :3].min(axis=2) > 215) & (pixels[..., 3] > 200)
    rows, columns = np.flatnonzero(pale.any(axis=1)), np.flatnonzero(pale.any(axis=0))
    return columns[0], rows[0], columns[-1] + 1, rows[-1] + 1


def recoloured(image, old, new):
    """[image] with [new] behind the purse. Its edges are mixed from the same parts as before."""
    pixels = np.asarray(image.convert('RGBA')).astype(float)
    parts = np.vstack([np.array([old, APRICOT, CREAM], float).T, np.full(3, 255.0)])
    flat = pixels[..., :3].reshape(-1, 3)
    wanted = np.hstack([flat, np.full((len(flat), 1), 255.0)])
    behind = np.clip(np.linalg.lstsq(parts, wanted.T, rcond=None)[0][0], 0, 1)
    flat = flat + behind[:, None] * (np.array(new, float) - np.array(old, float))
    pixels[..., :3] = np.clip(flat, 0, 255).reshape(pixels[..., :3].shape)
    return Image.fromarray(pixels.round().astype('uint8'), 'RGBA')


def word_mask(size, body, word):
    """How much of each pixel [word] covers, in the middle of the wide part of the purse."""
    scale = 4
    left, top, right, bottom = (value * scale for value in body)
    width, height = right - left, bottom - top
    font = ImageFont.truetype(str(FONT), 1000)
    font.set_variation_by_axes([900])
    box = font.getbbox(word)
    points = 1000 * min(0.80 * width / (box[2] - box[0]), 0.44 * height / (box[3] - box[1]))
    font = ImageFont.truetype(str(FONT), points)
    font.set_variation_by_axes([900])
    mask = Image.new('L', (size[0] * scale, size[1] * scale))
    ImageDraw.Draw(mask).text(
        ((left + right) / 2, top + 0.66 * height), word, font=font, fill=255, anchor='mm'
    )
    return mask.resize(size, Image.Resampling.LANCZOS)


def with_word(image, body, word, colour):
    image = image.convert('RGBA')
    if image.width >= LEAST_FOR_WORD:
        image.paste((*colour, 255), mask=word_mask(image.size, body, word))
    return image


def save(image, path, mode='RGBA'):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.convert(mode).save(path, optimize=True)


def apple(folder, word, colour, dark, name):
    """The icons in [folder], as another set beside it."""
    source, target = folder / 'AppIcon.appiconset', folder / f'AppIcon-{name}.appiconset'
    target.mkdir(exist_ok=True)
    shutil.copy(source / 'Contents.json', target)
    files = {entry['filename'] for entry in json.loads((source / 'Contents.json').read_text())['images']}
    for file in sorted(files):
        image = Image.open(source / file)
        body = body_of(image)
        if file == 'icon-tinted.png':
            made = with_word(image, body, word, (0, 0, 0))
        elif file == 'icon-dark.png':
            made = with_word(recoloured(image, NIGHT, dark), body, word, colour)
        else:
            made = with_word(recoloured(image, PLUM, colour), body, word, colour)
        # An iPhone takes no icon that can be seen through.
        save(made, target / file, image.mode)


def linux(word, colour, folder):
    for source in sorted((LINUX / 'release').glob('*.png')):
        image = Image.open(source)
        made = with_word(recoloured(image, PLUM, colour), body_of(image), word, colour)
        save(made, LINUX / folder / source.name)


def android(word, colour, folder):
    target = ANDROID / folder / 'res'
    for source in sorted((ANDROID / 'main/res').glob('mipmap-*dpi')):
        for name in ['ic_launcher', 'ic_launcher_round']:
            image = Image.open(source / f'{name}.png')
            made = with_word(recoloured(image, PLUM, colour), body_of(image), word, colour)
            save(made, target / source.name / f'{name}.png')
        front = Image.open(source / 'ic_launcher_foreground.png')
        body = body_of(front)
        save(with_word(front, body, word, colour), target / source.name / 'ic_launcher_foreground.png')
        # The system fills this one with a single colour, so the word is a hole in it.
        single = np.array(Image.open(source / 'ic_launcher_monochrome.png').convert('RGBA'))
        hole = np.asarray(word_mask(front.size, body, word)).astype(float) / 255
        single[..., 3] = (single[..., 3] * (1 - hole)).round().astype('uint8')
        save(Image.fromarray(single), target / source.name / 'ic_launcher_monochrome.png')
    values = target / 'values/ic_launcher_background.xml'
    values.parent.mkdir(parents=True, exist_ok=True)
    values.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        f'    <color name="ic_launcher_background">#{bytes(colour).hex().upper()}</color>\n</resources>\n'
    )


for word, colour, dark, name, folder in BUILDS:
    for system in [MAC, PHONE]:
        apple(system, word, colour, dark, name)
    android(word, colour, folder)
    linux(word, colour, folder)
