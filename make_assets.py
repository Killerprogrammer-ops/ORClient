#!/usr/bin/env python3
"""Regenerates the flat PNG assets (icon + launch images) without Xcode."""
import os
from PIL import Image, ImageDraw, ImageFont

RES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Resources")
os.makedirs(RES, exist_ok=True)


def font(size):
    for path in (
        "/usr/share/fonts/liberation/LiberationSans-Bold.ttf",
        "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    ):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def icon(size, name):
    img = Image.new("RGB", (size, size), (24, 32, 44))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([size * 0.14, size * 0.22, size * 0.86, size * 0.66],
                        radius=size * 0.08, fill=(80, 170, 235))
    d.polygon([(size * 0.28, size * 0.66), (size * 0.28, size * 0.84), (size * 0.46, size * 0.66)],
              fill=(80, 170, 235))
    f = font(int(size * 0.30))
    text = "OR"
    box = d.textbbox((0, 0), text, font=f)
    d.text(((size - (box[2] - box[0])) / 2 - box[0], size * 0.30), text, font=f, fill=(16, 24, 34))
    img.save(os.path.join(RES, name))


def launch(w, h, name):
    Image.new("RGB", (w, h), (255, 255, 255)).save(os.path.join(RES, name))


icon(120, "Icon-60@2x.png")
icon(180, "Icon-60@3x.png")
launch(750, 1334, "LaunchImage-800-667h@2x.png")
launch(1242, 2208, "LaunchImage-800-Portrait-736h@3x.png")
print("assets written to", RES)
