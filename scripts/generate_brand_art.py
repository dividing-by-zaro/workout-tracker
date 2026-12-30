"""Draws the app icon and the README banner from the Melt theme's font, photo and grain.

uv run --no-project --with pillow --with numpy scripts/generate_brand_art.py
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "Kiln" / "Assets.xcassets"
FONT = ROOT / "Kiln" / "Resources" / "Fonts" / "YoungSerif-Regular.ttf"
ICON = ASSETS / "AppIcon.appiconset" / "kiln_icon.png"
BANNER = ROOT / "screenshots" / "banner.png"

CHARCOAL = (43, 41, 42)
BONE = (217, 208, 205)


def melt(mask: Image.Image, radius: float, threshold: float = 0.42) -> Image.Image:
    """Blur, then cut off, so neighbouring shapes flow together. Like GooText in the app."""
    field = np.asarray(mask.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32) / 255
    return Image.fromarray((np.clip((field - threshold) * radius * 1.6 + 0.5, 0, 1) * 255).astype(np.uint8))


def lettering(text: str, size: int, tracking: float = -0.08) -> Image.Image:
    """Melted text as a mask, cropped to its ink."""
    font = ImageFont.truetype(str(FONT), size)
    mask = Image.new("L", (int(font.getlength(text)) + size, size * 2), 0)
    draw = ImageDraw.Draw(mask)
    x = size / 2
    for letter in text:
        draw.text((x, size * 1.4), letter, font=font, fill=255, anchor="ls")
        x += font.getlength(letter) + tracking * size
    melted = melt(mask, size * 0.028)
    return melted.crop(melted.getbbox())


def grain(size: tuple[int, int], strength: float) -> np.ndarray:
    noise = np.random.default_rng(7).normal(0, strength, (size[1], size[0], 1))
    return noise.astype(np.float32)


def finish(image: Image.Image, strength: float) -> Image.Image:
    pixels = np.asarray(image.convert("RGB"), dtype=np.float32) + grain(image.size, strength)
    return Image.fromarray(pixels.clip(0, 255).astype(np.uint8))


def icon() -> Image.Image:
    """A dumbbell whose plates have melted into the bar."""
    side = 1024
    mask = Image.new("L", (side, side), 0)
    draw = ImageDraw.Draw(mask)
    for x, half_width, half_height in [(125, 48, 125), (250, 82, 215), (774, 82, 215), (899, 48, 125)]:
        box = (x - half_width, 512 - half_height, x + half_width, 512 + half_height)
        draw.rounded_rectangle(box, half_width, fill=255)
    draw.rectangle((300, 468, 724, 556), fill=255)
    for left in (120, 774):
        draw.rectangle((left, 470, left + 130, 554), fill=255)

    image = Image.new("RGB", (side, side), CHARCOAL)
    image.paste(BONE, (0, 0), melt(mask.rotate(35, Image.BICUBIC), 26))
    return finish(image, 3)


def banner() -> Image.Image:
    width, height = 1280, 400
    photo = Image.open(next((ASSETS / "melt_strength.imageset").glob("*.jp*g"))).convert("RGB")
    photo = photo.resize((width, photo.height * width // photo.width), Image.LANCZOS)
    top = int(photo.height * 0.26)
    image = Image.blend(photo.crop((0, top, width, top + height)), Image.new("RGB", (width, height), CHARCOAL), 0.35)
    word = lettering("kiln", 330)
    image.paste(BONE, ((width - word.width) // 2, (height - word.height) // 2), word)
    return finish(image, 2)


if __name__ == "__main__":
    icon().save(ICON, optimize=True)
    banner().save(BANNER, optimize=True)
