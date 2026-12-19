"""Render the Miyuvo Dock icon with Pillow. The sidebar waveform is native SwiftUI."""
from math import cos, pi, radians, sin
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path("Resources")
SCALE = 3
SIDE = 1024 * SCALE
TILE = 832
RESAMPLE = Image.Resampling.LANCZOS


def tile():
    """A continuous corner with straight sides and a neutral porcelain finish."""
    image = Image.new("RGBA", (SIDE, SIDE))
    mask = Image.new("L", image.size)
    edge = ImageDraw.Draw(mask)
    paint = ImageDraw.Draw(image)
    extent = 390 * SCALE
    power = 3.25
    for x in range(SIDE // 2):
        t = max(0, 1 - x / extent)
        inset = round(extent * (1 - (1 - t**power) ** (1 / power)))
        for column in (x, SIDE - 1 - x):
            edge.line((column, inset, column, SIDE - 1 - inset), 255)
    for y in range(SIDE):
        level = round(255 - 11 * y / SIDE)
        paint.line((0, y, SIDE - 1, y), fill=(level,) * 3)
    image.putalpha(mask)
    return image


def scaled(*values):
    return tuple(round(v * SCALE) for v in values)


def bounds(x, y, radius):
    return scaled(x - radius, y - radius, x + radius, y + radius)


def arcs(pen):
    """Two open arcs with round tips leave space around the note."""
    radius, stroke = 357, 15
    gray = (168, 170, 174)
    for start, end in ((155, 262), (-25, 82)):
        pen.arc(bounds(512, 512, radius), start, end, fill=gray, width=stroke * SCALE)
        for angle in (start, end):
            r = radius - stroke / 2
            x = 512 + r * cos(radians(angle))
            y = 512 + r * sin(radians(angle))
            pen.ellipse(bounds(x, y, stroke / 2), fill=gray)


def monogram():
    """Two rising eighth notes share an M-shaped beam."""
    mask = Image.new("L", (SIDE, SIDE))
    pen = ImageDraw.Draw(mask)
    stem, beam = 45, 63
    width, height = 147, 105
    left, valley, right = (416, 383), (528, 487), (670, 326)
    for x, top in (left, right):
        edge = x + stem / 2
        bottom = top + 275
        cx = edge - width / 2
        head = []
        for i in range(400):
            angle = i * pi / 200
            head.append(scaled(
                cx + width / 2 * cos(angle),
                bottom + height / 2 * sin(angle) - 24 * cos(angle),
            ))
        pen.polygon(head, fill=255)
        pen.rectangle(scaled(edge - stem, top, edge, bottom - 24), fill=255)

    # Two cubic curves with horizontal tangents. Thicken the beam at the valley.
    steps = 300
    for half, (start, end) in enumerate(((left, valley), (valley, right))):
        x0, y0 = start
        x1, y1 = end
        handle = 45
        for i in range(steps + 1):
            t = i / steps
            u = 1 - t
            x = (u**3 * x0 + 3*u*u*t * (x0 + handle)
                 + 3*u*t*t * (x1 - handle) + t**3 * x1)
            y = u**3 * y0 + 3*u*u*t * y0 + 3*u*t*t * y1 + t**3 * y1
            progress = (half * (steps + 1) + i) / (2 * steps + 1)
            weight = stem + (beam - stem) * sin(progress * pi)**1.45
            pen.ellipse(bounds(x, y, weight / 2), fill=255)

    return mask.crop(mask.getbbox())


def main():
    surface = tile()
    arcs(ImageDraw.Draw(surface))
    note = monogram()
    surface.paste((55, 57, 61, 255), ((SIDE - note.width) // 2, (SIDE - note.height) // 2), note)

    icon = Image.new("RGBA", (1024, 1024))
    margin = (icon.width - TILE) // 2
    icon.paste(surface.resize((TILE, TILE), RESAMPLE), (margin, margin))
    icon.save(OUT / "Icon.png")
    for size in (64, 32, 16):
        icon.resize((size, size), RESAMPLE).save(OUT / f"Icon-{size}.png")


if __name__ == "__main__":
    main()
