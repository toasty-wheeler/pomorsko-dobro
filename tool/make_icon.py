"""Build the app icon PNGs in assets/icon/ from the painting.

assets/icon/painting.png is a painted Croatia (sand on a brush-stroke sea,
with a beach umbrella) on a white page, its corners rounded. CROP is a
rectangle inside the painted area that keeps clear of the rounded corners;
it is squeezed to a square. Outputs, all 1024 x 1024:
  icon.png          the squared painting (iOS, legacy Android)
  adaptive_bg.png   Android adaptive background: the squared painting shrunk
                    so Croatia fits the launcher's round mask, surrounded
                    by its own mirror images
  adaptive_fg.png   Android adaptive foreground: empty (transparent)

Needs Pillow (run with `py -P`, not `-I`), then `dart run flutter_launcher_icons`:
  py -P tool/make_icon.py
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageStat

DIR = Path(__file__).resolve().parent.parent / "assets" / "icon"
SIZE = 1024
CROP = (64, 182, 722, 958)       # left, top, right, bottom in painting.png
FG_SCALE = 0.56                  # painting size within the adaptive layer


def cover_land(img: Image.Image, keep: Image.Image) -> Image.Image:
    """Inpaint sand and the light shallows outside `keep` with nearby sea."""
    px = img.load()
    land = Image.new("L", img.size, 0)
    lp = land.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b = px[x, y]
            if r > b - 40 or (r + g + b) > 560:   # sand, plants, pale surf
                lp[x, y] = 255
    land = land.filter(ImageFilter.MaxFilter(15)).filter(ImageFilter.GaussianBlur(6))
    land = ImageChops.subtract(land, keep)
    hard = land.point(lambda v: 255 if v > 0 else 0)
    sea = ImageStat.Stat(img, ImageChops.invert(hard)).mean
    filled = Image.composite(Image.new("RGB", img.size, tuple(round(c) for c in sea)), img, hard)
    for radius in (30, 30, 20, 20, 12, 12, 6):
        blurred = filled.filter(ImageFilter.GaussianBlur(radius))
        filled = Image.composite(blurred, img, hard)
    filled = Image.composite(filled, img, land)
    return filled


def main() -> None:
    src = Image.open(DIR / "painting.png").convert("RGB")
    icon = src.crop(CROP).resize((SIZE, SIZE), Image.LANCZOS)
    icon.save(DIR / "icon.png")

    # Adaptive: the painting shrunk so all of Croatia fits the launcher's
    # round mask, the space around it filled with the painting mirrored at
    # each edge (sea meets sea, no seam), on the background layer; the
    # foreground layer is left empty.
    side = round(SIZE * FG_SCALE)
    small = icon.resize((side, side), Image.LANCZOS)
    tile = Image.new("RGB", (side * 3, side * 3))
    for i in range(3):
        for j in range(3):
            part = small
            if i != 1:
                part = part.transpose(Image.FLIP_LEFT_RIGHT)
            if j != 1:
                part = part.transpose(Image.FLIP_TOP_BOTTOM)
            tile.paste(part, (i * side, j * side))
    off = side + side // 2 - SIZE // 2
    bg = tile.crop((off, off, off + SIZE, off + SIZE))
    # Mirrored coast pokes into the margin where Croatia touches the edge;
    # paint those bits over with the surrounding sea.
    centre = Image.new("L", (SIZE, SIZE), 0)
    m = (SIZE - side) // 2
    ImageDraw.Draw(centre).rectangle((m, m, m + side - 1, m + side - 1), fill=255)
    bg = cover_land(bg, centre)
    bg.save(DIR / "adaptive_bg.png")
    Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0)).save(DIR / "adaptive_fg.png")


if __name__ == "__main__":
    main()
