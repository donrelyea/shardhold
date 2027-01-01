#!/usr/bin/env python3
"""Derive a dwarf Tunnel Mouth sheet from the painted gate and farm sprites."""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance

ROOT = Path(__file__).resolve().parents[1]
SHEETS = ROOT / "art" / "sheets" / "buildings"
ICONS = ROOT / "art" / "ui" / "icons"

FW, FH = 192, 240


def load(name: str) -> Image.Image:
    return Image.open(SHEETS / name).convert("RGBA")


def blank(w: int = FW, h: int = FH) -> Image.Image:
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def paste(dst: Image.Image, src: Image.Image, xy: tuple[int, int]) -> None:
    dst.alpha_composite(src, xy)


def fade(img: Image.Image, amount: float) -> Image.Image:
    out = img.copy()
    px = out.load()
    w, h = out.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, int(a * amount))
    return out


def stone_platform() -> Image.Image:
    farm = load("dwarf_farm_idle.png")
    # Lowest stone courses only, so the mushroom glow stays off the pad.
    crop = farm.crop((28, 248, 228, 318))
    return crop.resize((176, 70), Image.Resampling.NEAREST)


def gate_arch() -> Image.Image:
    gate = load("dwarf_gate_idle.png")
    arch = gate.crop((4, 24, 156, 200)).resize((156, 176), Image.Resampling.NEAREST)
    px = arch.load()
    w, h = arch.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a < 16:
                continue
            # Turn the iron grate into a dark shaft.
            if 48 < x < 108 and 70 < y < 150 and r < 90 and g < 90 and b < 95:
                px[x, y] = (12, 10, 10, a)
            elif 52 < x < 104 and 78 < y < 146 and r < 120 and g < 110:
                px[x, y] = (18, 14, 12, a)
    return arch


def lamp_crop() -> Image.Image:
    gate = load("dwarf_gate_idle.png")
    return gate.crop((18, 8, 52, 58))


def paint_idle() -> Image.Image:
    img = blank()
    paste(img, stone_platform(), (8, 158))
    paste(img, gate_arch(), (18, 42))
    paste(img, lamp_crop(), (22, 28))
    # Right lamp from the gate's other chimney, mirrored by crop.
    gate = load("dwarf_gate_idle.png")
    right = gate.crop((112, 8, 148, 58))
    paste(img, right, (132, 28))
    return img


def mask_of(img: Image.Image) -> Image.Image:
    return Image.new("RGBA", img.size, (0, 0, 0, 0))


def scaffold(base: Image.Image, stage: int) -> Image.Image:
    if stage == 0:
        img = blank()
        paste(img, fade(stone_platform(), 0.9), (8, 158))
        return img
    if stage == 1:
        img = blank()
        paste(img, stone_platform(), (8, 158))
        paste(img, fade(gate_arch(), 0.55), (18, 62))
        return img
    if stage == 2:
        img = paint_idle()
        return ImageEnhance.Brightness(img).enhance(0.88)
    return base.copy()


def damaged(base: Image.Image, level: int) -> Image.Image:
    img = base.copy()
    draw = ImageDraw.Draw(img)
    cracks = [
        [(78, 108), (84, 138), (80, 168)],
        [(118, 104), (110, 142), (116, 180)],
        [(96, 96), (90, 128), (102, 158), (94, 190)],
    ]
    for i in range(level):
        draw.line(cracks[i], fill=(36, 28, 24, 230), width=2)
    if level >= 2:
        draw.ellipse((52, 204, 80, 220), fill=(78, 74, 70, 230))
        draw.ellipse((116, 206, 148, 222), fill=(70, 66, 62, 230))
    if level >= 3:
        img = ImageEnhance.Brightness(img).enhance(0.76)
        draw.polygon([(64, 124), (96, 112), (126, 128), (112, 154), (72, 150)], fill=(22, 18, 16, 190))
    return img


def rubble(base: Image.Image) -> Image.Image:
    img = blank()
    paste(img, ImageEnhance.Brightness(stone_platform()).enhance(0.72), (8, 164))
    bits = base.crop((36, 88, 156, 196)).resize((96, 52), Image.Resampling.NEAREST)
    paste(img, fade(bits, 0.9), (48, 168))
    draw = ImageDraw.Draw(img)
    draw.ellipse((46, 200, 80, 220), fill=(86, 82, 76, 240))
    draw.ellipse((110, 202, 150, 222), fill=(74, 70, 66, 240))
    draw.ellipse((78, 210, 114, 228), fill=(96, 90, 82, 240))
    return img


def sheet_row(frames: list[Image.Image]) -> Image.Image:
    out = blank(FW * len(frames), FH)
    for i, frame in enumerate(frames):
        paste(out, frame, (i * FW, 0))
    return out


def save_pair(img: Image.Image, stem: str) -> None:
    img.save(SHEETS / f"{stem}.png")
    mask_of(img).save(SHEETS / f"{stem}_mask.png")


def make_icon(idle: Image.Image) -> None:
    icon = idle.resize((64, 80), Image.Resampling.NEAREST)
    canvas = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    canvas.alpha_composite(icon.crop((0, 16, 64, 80)), (0, 0))
    canvas.save(ICONS / "icon_dwarf_tunnel.png")


def main() -> None:
    idle = paint_idle()
    save_pair(idle, "dwarf_tunnel_idle")
    save_pair(sheet_row([scaffold(idle, stage) for stage in range(4)]), "dwarf_tunnel_construct")
    save_pair(sheet_row([damaged(idle, level) for level in range(1, 4)]), "dwarf_tunnel_damaged")
    save_pair(rubble(idle), "dwarf_tunnel_rubble")
    make_icon(idle)
    print("wrote dwarf tunnel sheets", idle.size)


if __name__ == "__main__":
    main()
