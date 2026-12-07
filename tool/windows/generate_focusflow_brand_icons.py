"""Build existing FocusFlow brand marks into its Windows runtime resources.

Development helper only; Python/Pillow are not runtime requirements.
"""
from pathlib import Path
from PIL import Image, ImageDraw

REPO = Path(__file__).resolve().parents[2]
ASSETS = REPO / "assets" / "branding"
RUNTIME = REPO / "windows" / "runner" / "resources"
SIZES = [(size, size) for size in (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)]


def write_icon(asset, output, backing, glyph_size):
    canvas = Image.new("RGBA", (512, 512))
    draw = ImageDraw.Draw(canvas)
    draw.rounded_rectangle((21, 21, 490, 490), radius=100, fill=backing)
    with Image.open(ASSETS / asset) as source:
        mark = source.convert("RGBA")
    box = mark.getbbox()
    if box is None:
        raise ValueError(f"Blank brand mark: {asset}")
    mark = mark.crop(box)
    mark.thumbnail((glyph_size, glyph_size), Image.Resampling.LANCZOS)
    canvas.alpha_composite(mark, ((512 - mark.width) // 2, (512 - mark.height) // 2))
    canvas.save(RUNTIME / output, format="ICO", sizes=SIZES)
    with Image.open(RUNTIME / output) as icon:
        if sorted(icon.ico.sizes()) != SIZES:
            raise ValueError(f"Incorrect ICO resolution coverage: {output}")


if __name__ == "__main__":
    write_icon("app_icon_serene_mark.png", "app_icon.ico", "#E3EDF8", 346)
    write_icon("app_icon_mark.png", "app_icon_lazy.ico", "#FFF1E9", 380)
