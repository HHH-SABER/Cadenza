#!/usr/bin/env python3
"""Generates every platform asset for the selectable app icons.

!! NEVER REMOVE OR RENAME AN ID THAT HAS SHIPPED !!
An icon id is the Android activity-alias name and the iOS alternate icon name
stored on users' devices. Removing/renaming one leaves a device pointing at a
component that no longer exists (Android self-heals to the default icon on the
next start; iOS falls back to the primary icon), and may drop the user's
home-screen shortcut. Retire an icon by hiding it from the picker, not by
deleting its id. (Pre-release ids can change freely.)

SINGLE SOURCES OF TRUTH
  - tool/app_icons/App_Logo_1024.png        default icon master (opaque)
  - tool/app_icons/App_Logo_foreground.png  the mark cutout (RGBA), placed as
                                            in the master
  - tool/app_icons/App_Logo_background.png  default background without the mark
  - tool/app_icons/icons.json               registry (id, section, order)
The art of every other icon is painted here: a background recipe from VARIANTS
with the mark composited on top, so replacing the mark replaces all of them.

HOW TO ADD AN ICON VARIANT
  1. Add a background recipe to VARIANTS and {"id": "<id>", "section":
     "colors|textures|bold|fun"} to tool/app_icons/icons.json (order = order
     in the picker).
  2. Add `app_icon.names.<id>` to assets/translations/en.json and tr.json.
  3. Run:  python3 tool/app_icons/generate.py   (needs Pillow + numpy)
     It rewrites, idempotently:
       - assets/App_Logo.png (256px in-app logo) and the default iOS icon sizes
       - windows/runner/resources/app_icon.ico           Windows icon (16-256)
       - android .../mipmap-<dpi>/ic_launcher.png        pre-Android-8 icon
       - android .../drawable-<dpi>/ic_launcher_foreground.png and
         drawable-nodpi/ic_launcher_background.png       adaptive layers
       - android .../drawable-nodpi/ic_launcher_monochrome.png (themed icon)
         and mipmap-anydpi-v26/ic_launcher.xml
       - assets/app_icons/<id>.png                       picker preview
       - android .../drawable-nodpi/ic_alt_<id>.png      adaptive background
       - android .../mipmap-anydpi-v26/ic_alt_<id>.xml   adaptive icon
       - android .../mipmap-xxhdpi/ic_alt_<id>.png       pre-Android-8 icon
       - the block between the "app-icon-aliases" markers in
         AndroidManifest.xml (one <activity-alias> per icon; the default alias
         keeps the historical name .MainActivity)
       - ios/Runner/Assets.xcassets/AppIcon_<id>.appiconset
       - ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES in project.pbxproj
       - lib/models/app_icon_variants.dart               Dart registry
  4. `flutter test` and a device build. Do not edit generated outputs by hand.

Do not run flutter_launcher_icons after this without re-running the script: it
rewrites ic_launcher.xml with an inset foreground and no monochrome layer.
"""
import json
import random
import re
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / 'tool/app_icons'
MASTER = TOOL / 'App_Logo_1024.png'
FOREGROUND = TOOL / 'App_Logo_foreground.png'
BACKGROUND = TOOL / 'App_Logo_background.png'
RES = ROOT / 'android/app/src/main/res'
MANIFEST = ROOT / 'android/app/src/main/AndroidManifest.xml'
XCASSETS = ROOT / 'ios/Runner/Assets.xcassets'
DEFAULT_SET = XCASSETS / 'AppIcon.appiconset'
PBXPROJ = ROOT / 'ios/Runner.xcodeproj/project.pbxproj'
SECTIONS = ['colors', 'textures', 'bold', 'fun']
N = 1024
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def appiconset(i):
    return XCASSETS / f'AppIcon_{i}.appiconset'


def solid(c):
    return Image.new('RGB', (N, N), c)


def ramp(c0, c1, t):
    """Opaque image from two colours and a 0..1 ramp per pixel."""
    c0, c1, t = np.array(c0, float), np.array(c1, float), t[..., None]
    return Image.fromarray((c0 * (1 - t) + c1 * t).round().astype(np.uint8), 'RGB')


def grid():
    """x and y coordinates in 0..1 for every pixel."""
    a = np.linspace(0, 1, N)
    return np.tile(a, (N, 1)), np.tile(a[:, None], (1, N))


def across(c0, c1):
    """c0 on the left edge, c1 on the right."""
    x, _ = grid()
    return ramp(c0, c1, x)


def crosswise(c0, c1):
    """c0 in the top-left and bottom-right corners, c1 in the other two."""
    x, y = grid()
    return ramp(c0, c1, np.abs(x - y))


def glow(base, light, cx, cy, radius):
    """base colour with a radial light around (cx, cy), in 0..1 coordinates."""
    x, y = grid()
    return ramp(base, light, np.clip(1 - np.hypot(x - cx, y - cy) / radius, 0, 1) ** 2)


def dotted(base, dot, step=64, r=9):
    img = solid(base)
    d = ImageDraw.Draw(img)
    for y in range(step // 2, N, step):
        for x in range(step // 2, N, step):
            d.ellipse([x - r, y - r, x + r, y + r], fill=dot)
    return img


def striped(a, b, step=96):
    img = solid(a)
    d = ImageDraw.Draw(img)
    for k in range(-N, N * 2, step * 2):
        d.polygon([(k, 0), (k + step, 0), (k + step - N, N), (k - N, N)], fill=b)
    return img


def checked(a, b, step=128):
    img = solid(a)
    d = ImageDraw.Draw(img)
    for j in range(N // step):
        for i in range(N // step):
            if (i + j) % 2:
                d.rectangle([i * step, j * step, (i + 1) * step - 1, (j + 1) * step - 1], fill=b)
    return img


VARIANTS = {
    'midnight': lambda: solid((21, 42, 82)),
    'charcoal': lambda: solid((34, 36, 40)),
    'forest': lambda: solid((30, 77, 58)),
    'lilac': lambda: solid((184, 164, 230)),
    'dots': lambda: dotted((75, 41, 88), (97, 59, 114)),
    'stripes': lambda: striped((79, 45, 93), (89, 53, 105)),
    'checker': lambda: checked((89, 54, 104), (73, 40, 86)),
    'crimson': lambda: across((12, 12, 14), (142, 18, 32)),
    'dusk': lambda: crosswise((142, 35, 168), (94, 41, 136)),
    'neon': lambda: glow((8, 19, 12), (25, 157, 71), 1.0, 0.0, 0.85),
    'ocean': lambda: solid((21, 72, 224)),
    'sunshine': lambda: solid((255, 194, 26)),
    'disco': lambda: solid((8, 6, 10)),
    'melting': lambda: solid((68, 37, 80)),
}


def scale_mark(mark, factor):
    """The mark resized by `factor` around the centre of the canvas."""
    box = mark.getchannel('A').getbbox()
    crop = mark.crop(box)
    crop = crop.resize((round(crop.width * factor), round(crop.height * factor)), Image.LANCZOS)
    out = Image.new('RGBA', mark.size, (0, 0, 0, 0))
    out.paste(crop, ((N - crop.width) // 2, (N - crop.height) // 2))
    return out


def monochrome(adaptive):
    """White silhouette for Android 13+ themed icons (alpha = shape)."""
    out = Image.new('RGBA', adaptive.size, (255, 255, 255, 0))
    out.putalpha(adaptive.getchannel('A'))
    return out.resize((432, 432), Image.LANCZOS)


def android_background(img):
    """432px adaptive layer: art fills the visible 72dp, edges extended."""
    inner = img.resize((288, 288), Image.LANCZOS)
    pad = (432 - 288) // 2
    arr = np.pad(np.array(inner), ((pad, pad), (pad, pad), (0, 0)), mode='edge')
    return Image.fromarray(arr)


def mosaic(mark, tiles=22):
    """Mirror-ball tiles for the disco icon."""
    box = mark.getchannel('A').getbbox()
    w, h = box[2] - box[0], box[3] - box[1]
    small = mark.crop(box).resize((tiles, tiles), Image.BOX).resize((w, h), Image.NEAREST)
    out = Image.new('RGBA', mark.size, (0, 0, 0, 0))
    out.paste(small, box[:2])
    lines = Image.new('RGBA', mark.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(lines)
    for k in range(tiles + 1):
        x = round(box[0] + k * w / tiles)
        y = round(box[1] + k * h / tiles)
        d.line([(x, box[1]), (x, box[3])], fill=(255, 255, 255, 70), width=2)
        d.line([(box[0], y), (box[2], y)], fill=(255, 255, 255, 70), width=2)
    lines.putalpha(ImageChops.multiply(lines.getchannel('A'), out.getchannel('A')))
    return Image.alpha_composite(out, lines)


def sparkles(img, points):
    d = ImageDraw.Draw(img)
    for cx, cy, r in points:
        k = r * 0.2
        d.polygon([(cx, cy - r), (cx + k, cy - k), (cx + r, cy), (cx + k, cy + k),
                   (cx, cy + r), (cx - k, cy + k), (cx - r, cy), (cx - k, cy - k)],
                  fill=(255, 255, 255))
    return img


def melt(mark, seed=11):
    """Drips running down from the bottom edge of the mark."""
    rng = random.Random(seed)
    arr = np.array(mark)
    alpha = arr[..., 3]
    layer = Image.new('RGBA', mark.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    band = 18
    for x0 in range(0, N, band):
        x1 = x0 + band - 3
        rows = np.nonzero(alpha[:, x0:x1].max(axis=1) > 128)[0]
        if not len(rows):
            continue
        y = int(rows.max())
        length = rng.choice([0] * 7 + [34, 60, 92, 128])
        if not length or y + length > N - 6:
            continue
        row = arr[y, x0:x1]
        colour = tuple(int(v) for v in row[row[:, 3] > 128][:, :3].mean(axis=0))
        d.rounded_rectangle([x0, y - band, x1, y + length], radius=(x1 - x0) // 2,
                            fill=colour + (255,))
    return Image.alpha_composite(layer, mark)


def art_for(entry, mark):
    """1024 art for [entry]: its background recipe with the mark on top."""
    i = entry['id']
    if i == 'default':
        return Image.open(MASTER).convert('RGB')
    img = VARIANTS[i]()
    if i == 'disco':
        mark = mosaic(mark)
    elif i == 'melting':
        mark = melt(mark)
    img.paste(mark, (0, 0), mark)
    if i == 'disco':
        sparkles(img, [(150, 170, 44), (892, 150, 30), (872, 884, 24)])
    return img


def alias_xml(entry):
    i, default = entry['id'], entry['id'] == 'default'
    name = '.MainActivity' if default else f'.AppIcon_{i}'
    icon = '@mipmap/ic_launcher' if default else f'@mipmap/ic_alt_{i}'
    return f'''        <activity-alias
            android:name="{name}"
            android:targetActivity=".MainActivityImpl"
            android:enabled="{'true' if default else 'false'}"
            android:exported="true"
            android:icon="{icon}">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity-alias>
'''


def main():
    icons = json.loads((TOOL / 'icons.json').read_text())['icons']
    ids = [e['id'] for e in icons]
    assert ids[0] == 'default' and len(set(ids)) == len(ids)
    assert set(ids) <= set(VARIANTS) | {'default'}, set(ids) - set(VARIANTS) - {'default'}
    (ROOT / 'assets/app_icons').mkdir(exist_ok=True)
    (RES / 'drawable-nodpi').mkdir(exist_ok=True)

    master = Image.open(MASTER).convert('RGB')
    mark = Image.open(FOREGROUND).convert('RGBA')
    background = Image.open(BACKGROUND).convert('RGB')
    assert master.size == mark.size == background.size == (N, N)
    master.resize((256, 256), Image.LANCZOS).save(ROOT / 'assets/App_Logo.png', optimize=True)
    master.save(ROOT / 'windows/runner/resources/app_icon.ico', sizes=ICO_SIZES)
    for f in DEFAULT_SET.glob('*.png'):
        n = Image.open(f).size[0]
        master.resize((n, n), Image.LANCZOS).save(f)

    # Adaptive icons show the middle 72dp of a 108dp layer, so the mark is
    # scaled down to cover the same share of the visible icon as in the master.
    adaptive = scale_mark(mark, 72 / 108)
    background.resize((432, 432), Image.LANCZOS).save(
        RES / 'drawable-nodpi/ic_launcher_background.png', optimize=True)
    monochrome(adaptive).save(RES / 'drawable-nodpi/ic_launcher_monochrome.png', optimize=True)
    for name, s in DENSITIES.items():
        (RES / f'mipmap-{name}').mkdir(exist_ok=True)
        (RES / f'drawable-{name}').mkdir(exist_ok=True)
        master.resize((round(48 * s),) * 2, Image.LANCZOS).save(
            RES / f'mipmap-{name}/ic_launcher.png', optimize=True)
        adaptive.resize((round(108 * s),) * 2, Image.LANCZOS).save(
            RES / f'drawable-{name}/ic_launcher_foreground.png', optimize=True)
    (RES / 'mipmap-anydpi-v26/ic_launcher.xml').write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '  <background android:drawable="@drawable/ic_launcher_background"/>\n'
        '  <foreground android:drawable="@drawable/ic_launcher_foreground"/>\n'
        '  <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>\n'
        '</adaptive-icon>\n')

    for e in icons:
        i = e['id']
        assert re.fullmatch(r'[a-z][a-z0-9]*', i), i
        assert e['section'] in SECTIONS, e
        img = art_for(e, mark)
        assert img.size == (N, N), (i, img.size)
        img.resize((192, 192), Image.LANCZOS).save(ROOT / f'assets/app_icons/{i}.png', optimize=True)
        if i == 'default':
            continue
        android_background(img).save(RES / f'drawable-nodpi/ic_alt_{i}.png', optimize=True)
        img.resize((144, 144), Image.LANCZOS).save(RES / f'mipmap-xxhdpi/ic_alt_{i}.png', optimize=True)
        (RES / f'mipmap-anydpi-v26/ic_alt_{i}.xml').write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            f'  <background android:drawable="@drawable/ic_alt_{i}"/>\n'
            '  <foreground android:drawable="@android:color/transparent"/>\n'
            '  <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>\n'
            '</adaptive-icon>\n')
        d = appiconset(i)
        d.mkdir(exist_ok=True)
        img.save(d / 'icon.png', optimize=True)
        (d / 'Contents.json').write_text(json.dumps({
            'images': [{'filename': 'icon.png', 'idiom': 'universal',
                        'platform': 'ios', 'size': '1024x1024'}],
            'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')

    # Stale outputs of ids removed from icons.json (pre-release only, see top).
    for f in RES.glob('*/ic_alt_*'):
        if f.stem[len('ic_alt_'):] not in ids:
            f.unlink()
    for f in (ROOT / 'assets/app_icons').glob('*.png'):
        if f.stem not in ids:
            f.unlink()
    for d in XCASSETS.glob('AppIcon_*.appiconset'):
        if d.name[len('AppIcon_'):-len('.appiconset')] not in ids:
            for f in d.iterdir():
                f.unlink()
            d.rmdir()

    m = MANIFEST.read_text()
    block = ''.join(alias_xml(e) for e in icons)
    m = re.sub(
        r'(<!-- app-icon-aliases:start[^\n]*-->\n).*?([ \t]*<!-- app-icon-aliases:end -->)',
        lambda g: g.group(1) + block + g.group(2), m, flags=re.S)
    MANIFEST.write_text(m)

    names = ' '.join(f'AppIcon_{i}' for i in ids if i != 'default')
    p = PBXPROJ.read_text()
    p = re.sub(r'\t+ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = [^\n]*\n', '', p)
    p = re.sub(r'(\t+)(ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n)',
               lambda g: f'{g.group(1)}{g.group(2)}{g.group(1)}ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "{names}";\n', p)
    PBXPROJ.write_text(p)

    rows = ''.join(f"  AppIconVariant('{e['id']}', AppIconSection.{e['section']}),\n" for e in icons)
    (ROOT / 'lib/models/app_icon_variants.dart').write_text(
        '// GENERATED by tool/app_icons/generate.py from tool/app_icons/icons.json.\n'
        '// Do not edit by hand.\n'
        "import 'app_icon.dart';\n\n"
        f'const appIconVariants = <AppIconVariant>[\n{rows}];\n')
    print(f'{len(icons)} icons')


if __name__ == '__main__':
    main()
