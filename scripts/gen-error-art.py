#!/usr/bin/env python3
# Licensed under GPL-3.0. See LICENSE.
"""Turns the error page artwork (assets/error-art) into animated SVG, in a small, medium and large size.

    python3 scripts/gen-error-art.py     (needs Pillow)

Each picture is the artwork itself: what moves is cut out into its own sprite and animated by CSS, the rest is
the still picture under it. All sizes share the artwork's coordinates. The files are raw-deflated."""
import base64
import io
import zlib
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/error-art"
ART = ROOT / "Nook/Resources/ErrorArt"
WIDTH, HEIGHT = 2000, 667   # the artwork's own size, and the coordinates of every box below
SIZES = {"s": 800, "m": 1334, "l": WIDTH}
GROUND = 17                 # the page colour, which the artwork's sky is flattened to
FLAT = 26                   # darker than this is sky
DARK = 34                   # up to here a cut-out counts as empty sky

# name: what moves. (class, box) is cut out of the picture; "glow" is a brightened copy laid over it.
SCENES = {
    "no-answer": [
        ("z z1", (588, 312, 618, 342)), ("z z2", (619, 283, 652, 320)), ("z z3", (653, 255, 690, 292)),
        ("comet", (1402, 116, 1558, 210)), ("glow", (292, 452, 342, 502)), ("glow", (418, 502, 476, 556)),
        ("shimmer", (1405, 478, 1575, 522)), ("shimmer late", (1405, 523, 1575, 578))],
    "offline": [
        ("arc a3", (880, 110, 1152, 190)), ("arc a2", (915, 168, 1122, 228)), ("arc a1", (945, 220, 1088, 264)),
        ("blink", (982, 266, 1055, 336)), ("steam", (1200, 334, 1262, 428))],
    "not-found": [
        ("glow", (1280, 118, 1352, 230)), ("drift", (1480, 62, 1775, 143)), ("drift late", (1618, 148, 1975, 248))],
    "certificate": [
        ("drift", (102, 146, 482, 264)), ("drift late", (1510, 136, 1870, 240)),
        ("pulse", (926, 138, 1152, 378)), ("swing", (994, 384, 1088, 496))],
    "other": [
        ("float", (1290, 48, 1502, 166)), ("bob", (1188, 192, 1312, 304))],
}

CSS = """
.star{animation:twinkle 2.8s steps(1) infinite}
@keyframes twinkle{0%,100%{opacity:1}55%{opacity:.45}75%{opacity:.12}}
.z{animation:rise 3.6s steps(14) infinite}.z2{animation-delay:-2.4s}.z3{animation-delay:-1.2s}
@keyframes rise{0%{opacity:0;transform:translate(-8px,12px)}25%,65%{opacity:1}100%{opacity:0;transform:translate(10px,-22px)}}
.comet{animation:fall 7s steps(48) infinite}
@keyframes fall{0%{opacity:0;transform:translate(130px,-62px)}6%{opacity:1}20%{opacity:1;transform:translate(-100px,48px)}26%,100%{opacity:0;transform:translate(-140px,68px)}}
.blink{animation:blink 1.6s steps(1) infinite}@keyframes blink{0%,100%{opacity:1}60%{opacity:.15}}
.glow{animation:glow 1.9s steps(1) infinite;filter:brightness(1.5) drop-shadow(0 0 7px #fff)}
@keyframes glow{0%,100%{opacity:0}20%{opacity:.5}35%{opacity:.15}55%{opacity:.7}80%{opacity:.25}}
.shimmer{animation:shimmer 2.4s steps(1) infinite}.late{animation-delay:-1.2s}
@keyframes shimmer{0%,50%,100%{transform:translate(0)}25%{transform:translate(8px)}75%{transform:translate(-8px)}}
.arc{animation:search 2.4s steps(1) infinite}.a2{animation-delay:-2s}.a3{animation-delay:-1.6s}
@keyframes search{0%,65%,100%{opacity:.3}20%,45%{opacity:1}}
.steam{animation:steam 2.8s steps(10) infinite}
@keyframes steam{0%{opacity:0;transform:translate(0,8px)}30%,60%{opacity:1}100%{opacity:0;transform:translate(0,-14px)}}
.drift{animation:drift 14s ease-in-out infinite alternate}.drift.late{animation-delay:-7s}
@keyframes drift{from{transform:translate(14px)}to{transform:translate(-14px)}}
.pulse{animation:pulse 2.2s ease-in-out infinite}@keyframes pulse{50%{opacity:.55}}
.swing{transform-box:fill-box;transform-origin:50% 0;animation:swing 3.2s ease-in-out infinite}
@keyframes swing{0%,100%{transform:rotate(-3deg)}50%{transform:rotate(3deg)}}
.float{transform-box:fill-box;transform-origin:50% 50%;animation:float 5s ease-in-out infinite alternate}
@keyframes float{to{transform:translate(-26px,20px) rotate(-5deg)}}
.bob{animation:bob 1.8s steps(1) infinite}@keyframes bob{50%{transform:translate(0,-7px)}}
@media (prefers-reduced-motion:reduce){*{animation:none!important}.glow{opacity:0}}
"""


def neighbours(x, y):
    return (x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)


def widen(points):
    """With the soft edge around them."""
    return {(x + dx, y + dy) for x, y in points for dx in (-1, 0, 1) for dy in (-1, 0, 1)
            if 0 <= x + dx < WIDTH and 0 <= y + dy < HEIGHT}


def lift(pix, box):
    """The pixels in `box` that are not sky reaching in from its edge: an object with its dark details."""
    x0, y0, x1, y1 = box
    sky, todo = set(), [(x, y) for x in range(x0, x1) for y in (y0, y1 - 1)]
    todo += [(x, y) for y in range(y0, y1) for x in (x0, x1 - 1)]
    while todo:
        x, y = todo.pop()
        if (x, y) in sky or not (x0 <= x < x1 and y0 <= y < y1) or pix[x, y] > DARK:
            continue
        sky.add((x, y))
        todo += neighbours(x, y)
    solid = {(x, y) for x in range(x0, x1) for y in range(y0, y1) if (x, y) not in sky and pix[x, y] > DARK}
    return {p for p in widen(solid) if pix[p] > GROUND}


def stars(pix, taken):
    """Small bright specks alone in the sky."""
    seen, found = set(), []
    for sy in range(int(HEIGHT * 0.72)):
        for sx in range(WIDTH):
            if (sx, sy) in seen or (sx, sy) in taken or pix[sx, sy] <= 90:
                continue
            blob, todo = [], [(sx, sy)]
            seen.add((sx, sy))
            while todo and len(blob) <= 320:
                x, y = todo.pop()
                blob.append((x, y))
                for n in neighbours(x, y):
                    if 0 <= n[0] < WIDTH and 0 <= n[1] < HEIGHT and n not in seen and pix[n] > 90:
                        seen.add(n)
                        todo.append(n)
            if not 6 <= len(blob) <= 300:
                continue
            xs, ys = [p[0] for p in blob], [p[1] for p in blob]
            left, right, top, bottom = min(xs) - 7, max(xs) + 7, min(ys) - 7, max(ys) + 7
            ring = [(x, y) for x in range(left, right + 1) for y in range(top, bottom + 1)
                    if (x in (left, right) or y in (top, bottom)) and 0 <= x < WIDTH and 0 <= y < HEIGHT]
            if ring and sum(pix[p] <= DARK for p in ring) / len(ring) > 0.97:
                found.append({p for p in widen(widen(set(blob))) if pix[p] > FLAT} - taken)
    return found


def sprite(picture, points):
    """The pixels at `points` on their own, with the box they sit in."""
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    box = (min(xs), min(ys), max(xs) + 1, max(ys) + 1)
    mask = Image.new("L", picture.size, 0)
    shown = mask.load()
    for p in points:
        shown[p] = 255
    return Image.merge("RGBA", (picture, picture, picture, mask)).crop(box), box


def image(picture, box, scale):
    """An <image> of `picture` at `scale` of the artwork, placed in the artwork's coordinates."""
    x0, y0, x1, y1 = box
    size = (max(1, round((x1 - x0) * scale)), max(1, round((y1 - y0) * scale)))
    if size != picture.size:
        if picture.mode == "RGBA":      # colours weighted by their cover, so clear pixels leave no dark rim
            picture = picture.convert("RGBa").resize(size, Image.LANCZOS).convert("RGBA")
        else:
            picture = picture.resize(size, Image.LANCZOS).point(lambda v: GROUND if v < FLAT - 4 else v)
    out = io.BytesIO()
    picture.save(out, "WEBP", lossless=True, quality=100, method=6)
    data = base64.b64encode(out.getvalue()).decode()
    return (f'<image x="{x0}" y="{y0}" width="{x1 - x0}" height="{y1 - y0}" preserveAspectRatio="none" '
            f'href="data:image/webp;base64,{data}"/>')


def scene(name):
    picture = Image.open(SOURCE / f"{name}.webp").convert("L")
    assert picture.size == (WIDTH, HEIGHT), f"{name}: {picture.size}"
    picture = picture.point(lambda v: GROUND if v < FLAT else v)
    pix = picture.load()
    layers, taken, cut = [], set(), set()
    for kind, box in SCENES[name]:
        if kind == "glow":
            points = {(x, y) for x in range(box[0], box[2]) for y in range(box[1], box[3]) if pix[x, y] > 150}
        else:
            points = lift(pix, box) - taken
            cut |= points
        assert points, f"{name}: nothing to move in {box}"
        taken |= points
        layers.append((f'class="{kind}"', sprite(picture, points)))
    twinkling = [star for star in stars(pix, taken) if star]
    for i, star in enumerate(twinkling):
        cut |= star
        layers.append((f'class="star" style="animation-delay:-{(i * 0.67) % 2.8:.2f}s"', sprite(picture, star)))
    still = picture.copy()
    under = still.load()
    for p in cut:
        under[p] = GROUND
    for size, width in SIZES.items():
        scale = width / WIDTH
        parts = "".join(f"<g {attributes}>{image(*drawn, scale)}</g>" for attributes, drawn in layers)
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {HEIGHT}"><style>{CSS}</style>'
               f"{image(still, (0, 0, WIDTH, HEIGHT), scale)}{parts}</svg>")
        packer = zlib.compressobj(9, zlib.DEFLATED, -15)     # raw deflate, what NSData reads
        data = packer.compress(svg.encode()) + packer.flush()
        (ART / f"error-{name}-{size}.svgz").write_bytes(data)
        print(f"error-{name}-{size}.svgz {len(data) // 1024} KB")
    print(f"{name}: {len(SCENES[name])} moving parts, {len(twinkling)} stars")


if __name__ == "__main__":
    for name in SCENES:
        scene(name)
