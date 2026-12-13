#!/usr/bin/env python3
"""Build the painted sheets the game loads from the approved stills.

Inputs live in art/approved/ (the locked paint pass). Outputs land on the
manifest paths under art/sheets/. A PNG at those paths overrides ProcArt.

  python3 tools/build_painted_sheets.py

What it writes:

- art/sheets/terrain.png — the approved 576x128 atlas, plus derived cells
  in the empty space and along the bottom: outer-corner shores, boulder
  overlays, the gold mine and quarry, and five wider tree sprites.
- Building idle / construct / damaged sheets (and red-channel masks) for
  every Human and Orc building listed in art/approved/buildings_2x.json.
  Walls, palisades, and gates are not in that pack. Construct keeps the
  bottom of the idle sprite (no painted construct frames exist yet);
  damaged is a darkened copy, with a few embers on frame 2.
- Fire, smoke, and glow strips for the lit buildings. Overlay strips in
  the pack are the flattened alternative and are not copied into the sheets.
- Unit sheets for the six painted unit types. Each direction and frame is
  the south-facing still. Workers also get carry_gold / carry_timber /
  carry_stone sheets from the carry stills.

Team-color masks are generated. Human cloth, banners, and roofs are the
blue pixels. Orc cloth, banners, and roofs are the vermilion pixels. Browns,
gold, skin, and outlines are left alone. The mask's red channel is the mix
amount (about 0.55 to 0.86) so a little of the painted shade survives.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
APPROVED = ROOT / "art" / "approved"
SHEETS = ROOT / "art" / "sheets"
TERRAIN_JSON = ROOT / "data" / "art" / "terrain.json"
PACK_JSON = APPROVED / "buildings_2x.json"
BUILDING_ART = ROOT / "data" / "art" / "buildings"

DIRS = 8
# Wider than a tile so neighboring crowns overlap. Taller than a tile so a
# tree to the south covers the trunk of the tree to its north.
TREE_W = 56
TREE_H = 64

BUILDINGS = [
    "human_town_hall",
    "human_barracks",
    "human_archery",
    "human_farm",
    "orc_town_hall",
    "orc_barracks",
    "orc_archery",
    "orc_farm",
]

# Still name -> (unit id, faction, animation, frame count).
UNITS = [
    ("human_peasant_idle_s.png", "human_peasant", "human", "idle", 4),
    ("human_peasant_idle_s.png", "human_peasant", "human", "walk", 6),
    ("human_peasant_idle_s.png", "human_peasant", "human", "attack", 4),
    ("human_peasant_idle_s.png", "human_peasant", "human", "death", 5),
    ("human_peasant_gold_s.png", "human_peasant", "human", "carry_gold", 6),
    ("human_peasant_timber_s.png", "human_peasant", "human", "carry_timber", 6),
    ("human_peasant_stone_s.png", "human_peasant", "human", "carry_stone", 6),
    ("human_shieldman_s.png", "human_shieldman", "human", "idle", 4),
    ("human_shieldman_s.png", "human_shieldman", "human", "walk", 6),
    ("human_shieldman_s.png", "human_shieldman", "human", "attack", 4),
    ("human_shieldman_s.png", "human_shieldman", "human", "death", 5),
    ("human_longbowman_s.png", "human_longbowman", "human", "idle", 4),
    ("human_longbowman_s.png", "human_longbowman", "human", "walk", 6),
    ("human_longbowman_s.png", "human_longbowman", "human", "attack", 4),
    ("human_longbowman_s.png", "human_longbowman", "human", "death", 5),
    ("orc_drudge_idle_s.png", "orc_drudge", "orc", "idle", 4),
    ("orc_drudge_idle_s.png", "orc_drudge", "orc", "walk", 6),
    ("orc_drudge_idle_s.png", "orc_drudge", "orc", "attack", 4),
    ("orc_drudge_idle_s.png", "orc_drudge", "orc", "death", 5),
    ("orc_drudge_gold_s.png", "orc_drudge", "orc", "carry_gold", 6),
    ("orc_drudge_timber_s.png", "orc_drudge", "orc", "carry_timber", 6),
    ("orc_drudge_stone_s.png", "orc_drudge", "orc", "carry_stone", 6),
    ("orc_ravager_s.png", "orc_ravager", "orc", "idle", 4),
    ("orc_ravager_s.png", "orc_ravager", "orc", "walk", 6),
    ("orc_ravager_s.png", "orc_ravager", "orc", "attack", 4),
    ("orc_ravager_s.png", "orc_ravager", "orc", "death", 5),
    ("orc_axe_thrower_s.png", "orc_axe_thrower", "orc", "idle", 4),
    ("orc_axe_thrower_s.png", "orc_axe_thrower", "orc", "walk", 6),
    ("orc_axe_thrower_s.png", "orc_axe_thrower", "orc", "attack", 4),
    ("orc_axe_thrower_s.png", "orc_axe_thrower", "orc", "death", 5),
]


def scale_nearest(src: Image.Image, tw: int, th: int) -> Image.Image:
    src = src.convert("RGBA")
    sw, sh = src.size
    dst = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    sp = src.load()
    dp = dst.load()
    for y in range(th):
        sy = min(sh - 1, (y * sh) // th)
        for x in range(tw):
            sx = min(sw - 1, (x * sw) // tw)
            dp[x, y] = sp[sx, sy]
    return dst


def mask_amount(r: int, g: int, b: int, faction: str) -> int:
    """Red-channel mix. 0 leaves the pixel. Higher replaces it with the team color."""
    mx = max(r, g, b)
    mn = min(r, g, b)
    sat = mx - mn
    if sat < 22 or mx < 28:
        return 0
    if faction == "human":
        # Royal blue cloth, banners, and roofs. Skip teal, gray, and skin.
        if b != mx or b < 45:
            return 0
        if g > b * 0.82:
            return 0
        if r > b * 0.62:
            return 0
        t = min(1.0, sat / 90.0)
        return int(140 + 80 * t)
    # Vermilion cloth, banners, and roofs. Skip timber browns and gold.
    if r != mx or r < 75:
        return 0
    if g > r * 0.42:
        return 0
    if b > r * 0.35:
        return 0
    t = min(1.0, sat / 100.0)
    return int(150 + 70 * t)


def make_mask(src: Image.Image, faction: str) -> Image.Image:
    src = src.convert("RGBA")
    mask = Image.new("RGBA", src.size, (0, 0, 0, 0))
    sp = src.load()
    mp = mask.load()
    for y in range(src.size[1]):
        for x in range(src.size[0]):
            r, g, b, a = sp[x, y]
            if a < 16:
                continue
            amount = mask_amount(r, g, b, faction)
            if amount <= 0:
                continue
            mp[x, y] = (amount, 0, 0, 255)
    return mask


def stamp(still: Image.Image, mask: Image.Image, frames: int) -> tuple[Image.Image, Image.Image]:
    fw, fh = still.size
    sheet = Image.new("RGBA", (fw * frames, fh * DIRS), (0, 0, 0, 0))
    msheet = Image.new("RGBA", (fw * frames, fh * DIRS), (0, 0, 0, 0))
    for row in range(DIRS):
        for col in range(frames):
            sheet.paste(still, (col * fw, row * fh), still)
            msheet.paste(mask, (col * fw, row * fh), mask)
    return sheet, msheet


def opaque_bbox(src: Image.Image) -> tuple[int, int, int, int]:
    sp = src.load()
    w, h = src.size
    min_x, min_y, max_x, max_y = w, h, 0, 0
    for y in range(h):
        for x in range(w):
            if sp[x, y][3] > 20:
                min_x = min(min_x, x)
                min_y = min(min_y, y)
                max_x = max(max_x, x)
                max_y = max(max_y, y)
    if max_x < min_x:
        return (0, 0, w - 1, h - 1)
    return (min_x, min_y, max_x, max_y)


def crop_bottom(src: Image.Image, keep: float, darken: float) -> Image.Image:
    src = src.convert("RGBA")
    out = Image.new("RGBA", src.size, (0, 0, 0, 0))
    sp = src.load()
    dp = out.load()
    _x0, y0, _x1, y1 = opaque_bbox(src)
    cut = y0 + int((y1 - y0 + 1) * (1.0 - keep))
    for y in range(src.size[1]):
        for x in range(src.size[0]):
            r, g, b, a = sp[x, y]
            if a < 16 or y < cut:
                continue
            dp[x, y] = (
                int(r * darken),
                int(g * darken),
                int(b * darken),
                a,
            )
    return out


def scorch(src: Image.Image, mul: tuple[float, float, float], embers: bool) -> Image.Image:
    src = src.convert("RGBA")
    out = src.copy()
    sp = out.load()
    _x0, y0, _x1, y1 = opaque_bbox(src)
    roof = y0 + int((y1 - y0 + 1) * 0.42)
    mr, mg, mb = mul
    for y in range(src.size[1]):
        for x in range(src.size[0]):
            r, g, b, a = sp[x, y]
            if a < 16:
                continue
            r = int(r * mr)
            g = int(g * mg)
            b = int(b * mb)
            if embers and y < roof and a > 200 and (x * 13 + y * 5) % 29 == 0 and r + g + b > 70:
                r, g, b = 230, 120, 36
            elif embers and y < roof and a > 200 and (x * 7 + y * 11) % 37 == 0 and r + g + b > 90:
                r, g, b = 255, 196, 64
            sp[x, y] = (r, g, b, a)
    return out


def hstack(frames: list[Image.Image]) -> Image.Image:
    w = sum(f.size[0] for f in frames)
    h = frames[0].size[1]
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    x = 0
    for frame in frames:
        out.paste(frame, (x, 0), frame)
        x += frame.size[0]
    return out


def mask_hstack(frames: list[Image.Image]) -> Image.Image:
    return hstack(frames)


def _save_building(name: str, src: Image.Image, faction: str) -> int:
    out_dir = SHEETS / "buildings"
    out_dir.mkdir(parents=True, exist_ok=True)
    idle_mask = make_mask(src, faction)
    src.save(out_dir / f"{name}_idle.png")
    idle_mask.save(out_dir / f"{name}_idle_mask.png")
    # No painted construct frames. Reveal the idle sprite from the ground up,
    # the same three steps the first eight buildings already used.
    parts = [
        crop_bottom(src, 0.38, 0.86),
        crop_bottom(src, 0.70, 0.94),
        src,
    ]
    hstack(parts).save(out_dir / f"{name}_construct.png")
    mask_hstack([make_mask(p, faction) for p in parts]).save(out_dir / f"{name}_construct_mask.png")
    scorched = scorch(src, (0.78, 0.68, 0.58), False)
    burning = scorch(src, (0.66, 0.54, 0.46), True)
    hstack([scorched, burning]).save(out_dir / f"{name}_damaged.png")
    mask_hstack([make_mask(scorched, faction), make_mask(burning, faction)]).save(
        out_dir / f"{name}_damaged_mask.png"
    )
    return sum(1 for p in idle_mask.getdata() if p[0] > 0)


def _fx_layers(entry: dict) -> list:
    fx = entry.get("fx")
    if not fx:
        return []
    anim = fx.get("animation") or {}
    order = list(anim.get("order") or [])
    fps = int(anim.get("fps") or 10)
    folder = APPROVED / fx["folder"]
    out = []
    # Flame and smoke are normal blends. Glow is additive. The pack's
    # overlay is a flattened stand-in and is not shipped as its own layer.
    for layer_name in ("flame", "smoke", "glow"):
        info = (fx.get("layers") or {}).get(layer_name)
        if not info:
            continue
        blend = str(info.get("blend") or "mix")
        if layer_name == "glow" and blend != "add":
            raise SystemExit(f"{entry['id']} glow blend is {blend}, expected add")
        if layer_name != "glow" and blend != "mix":
            raise SystemExit(f"{entry['id']} {layer_name} blend is {blend}, expected mix")
        frames = []
        for rel in info["files"]:
            frame = Image.open(folder / rel).convert("RGBA")
            if list(frame.size) != list(entry["canvas"]):
                raise SystemExit(f"{entry['id']} {rel} is {frame.size}, canvas is {entry['canvas']}")
            frames.append(frame)
        if len(frames) != int(info["frames"]):
            raise SystemExit(f"{entry['id']} {layer_name} frame count")
        dest_dir = SHEETS / "buildings" / "fx"
        dest_dir.mkdir(parents=True, exist_ok=True)
        hstack(frames).save(dest_dir / f"{entry['id']}_{layer_name}.png")
        out.append({
            "id": layer_name,
            "blend": blend,
            "frames": int(info["frames"]),
            "fps": fps,
            "order": order,
            "file": f"res://art/sheets/buildings/fx/{entry['id']}_{layer_name}.png",
            "frame_size": list(entry["canvas"]),
        })
    return out


def _patch_building_manifest(entry: dict, layers: list) -> None:
    path = BUILDING_ART / f"{entry['id']}.json"
    data = json.loads(path.read_text())
    data["footprint"] = list(entry["footprint"])
    data["frame_size"] = list(entry["canvas"])
    data["pivot"] = list(entry["pivot"])
    # Source pixels stay at 2x. The view scales the draw by this factor.
    data["render_scale"] = 0.5
    if layers:
        data["fx"] = layers
    elif "fx" in data:
        del data["fx"]
    path.write_text(json.dumps(data, indent=2) + "\n")


def build_buildings() -> None:
    if PACK_JSON.exists():
        pack = json.loads(PACK_JSON.read_text())
        entries = pack["buildings"]
    else:
        entries = [{"id": name, "file": f"buildings/{name}.png", "canvas": None, "footprint": None, "pivot": None, "fx": None} for name in BUILDINGS]
    for entry in entries:
        name = entry["id"]
        src = Image.open(APPROVED / entry["file"]).convert("RGBA")
        if entry.get("canvas") and list(src.size) != list(entry["canvas"]):
            raise SystemExit(f"{name} is {src.size}, manifest canvas is {entry['canvas']}")
        faction = "orc" if name.startswith("orc_") else "human"
        covered = _save_building(name, src, faction)
        layers = _fx_layers(entry) if entry.get("canvas") else []
        if entry.get("canvas"):
            _patch_building_manifest(entry, layers)
        print(f"building {name} {src.size} mask_px={covered} fx={','.join(layer['id'] for layer in layers) or '-'}")


def build_units() -> None:
    out_dir = SHEETS / "units"
    out_dir.mkdir(parents=True, exist_ok=True)
    cache: dict[tuple[str, str], Image.Image] = {}
    for filename, unit_id, faction, anim, frames in UNITS:
        key = (filename, faction)
        if key not in cache:
            still = Image.open(APPROVED / "units" / filename).convert("RGBA")
            if still.size != (48, 48):
                raise SystemExit(f"{filename} is {still.size}, expected 48x48")
            cache[key] = make_mask(still, faction)
        still = Image.open(APPROVED / "units" / filename).convert("RGBA")
        sheet, mask = stamp(still, cache[key], frames)
        sheet.save(out_dir / f"{unit_id}_{anim}.png")
        mask.save(out_dir / f"{unit_id}_{anim}_mask.png")
        covered = sum(1 for p in cache[key].getdata() if p[0] > 0)
        print(f"unit {unit_id} {anim} {sheet.size} mask_px={covered}")


def grass_like(r: int, g: int, b: int) -> bool:
    # Yellow-green ground. Teal shore water keeps its blue, so it is not grass.
    if b > g - 15:
        return False
    return g > 80 and g + 10 >= r and r > 70 and b < 140


def inward_profile(cell: Image.Image, edge: str) -> list:
    """Colors walking from the water edge inland, one pixel at a time."""
    px = cell.load()
    colors = []
    for dist in range(24):
        if edge == "s":
            x, y = 16, 31 - dist
        elif edge == "n":
            x, y = 16, dist
        elif edge == "e":
            x, y = 31 - dist, 16
        else:
            x, y = dist, 16
        colors.append(px[x, y])
    return colors


def _avg(a: tuple, b: tuple) -> tuple:
    return tuple(int((a[i] + b[i]) / 2) for i in range(4))


def outer_corner(profile: list, corner: str) -> Image.Image:
    """Round the beach around a diagonal-only water neighbor.

    The straight shores already paint sand, foam, and shallow water along a
    cardinal edge. This sweeps that same profile around the outer corner so
    the beach meets instead of stopping in a square step.
    """
    out = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    dp = out.load()
    # Just outside the tile corner that faces the diagonal water.
    origin = {"se": (32.0, 32.0), "sw": (-1.0, 32.0), "ne": (32.0, -1.0), "nw": (-1.0, -1.0)}[corner]
    ox, oy = origin
    limit = 0
    for i, (r, g, b, _a) in enumerate(profile):
        if grass_like(r, g, b):
            break
        limit = i + 1
    if limit < 4:
        limit = 10
    for y in range(32):
        for x in range(32):
            dist = math.hypot((x + 0.5) - ox, (y + 0.5) - oy)
            if dist >= limit + 1.5:
                continue
            i0 = min(int(dist), len(profile) - 1)
            i1 = min(i0 + 1, len(profile) - 1)
            t = dist - int(dist)
            c0 = profile[i0]
            c1 = profile[i1]
            r = int(c0[0] * (1 - t) + c1[0] * t)
            g = int(c0[1] * (1 - t) + c1[1] * t)
            b = int(c0[2] * (1 - t) + c1[2] * t)
            if dist >= limit - 1.0:
                alpha = int(255 * max(0.0, (limit + 1.5 - dist) / 2.5))
            else:
                alpha = 255
            if alpha < 8:
                continue
            dp[x, y] = (r, g, b, alpha)
    return out


def region_empty(img: Image.Image, x: int, y: int, w: int, h: int) -> bool:
    sp = img.load()
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            if sp[xx, yy][3] != 0:
                return False
    return True


def build_terrain() -> None:
    base = Image.open(APPROVED / "terrain" / "terrain.png").convert("RGBA")
    if base.size != (576, 128):
        raise SystemExit(f"terrain atlas is {base.size}, expected 576x128")
    # Mines are 80x92 and sit under the original atlas. Wide trees share that band.
    canvas = Image.new("RGBA", (576, 128 + 92), (0, 0, 0, 0))
    canvas.paste(base, (0, 0))

    shore_n = base.crop((320, 0, 352, 32))
    shore_e = base.crop((352, 0, 384, 32))
    shore_s = base.crop((384, 0, 416, 32))
    shore_w = base.crop((416, 0, 448, 32))
    profiles = {
        "ne": [_avg(a, b) for a, b in zip(inward_profile(shore_n, "n"), inward_profile(shore_e, "e"))],
        "nw": [_avg(a, b) for a, b in zip(inward_profile(shore_n, "n"), inward_profile(shore_w, "w"))],
        "se": [_avg(a, b) for a, b in zip(inward_profile(shore_s, "s"), inward_profile(shore_e, "e"))],
        "sw": [_avg(a, b) for a, b in zip(inward_profile(shore_s, "s"), inward_profile(shore_w, "w"))],
    }
    outer_slots = {"ne": (64, 32), "nw": (96, 32), "se": (128, 32), "sw": (160, 32)}
    for corner, (x, y) in outer_slots.items():
        if not region_empty(base, x, y, 32, 32):
            raise SystemExit(f"atlas is not empty at outer {corner}")
        piece = outer_corner(profiles[corner], corner)
        canvas.paste(piece, (x, y), piece)

    for i in range(4):
        x = 256 + i * 32
        if not region_empty(base, x, 32, 32, 48):
            raise SystemExit(f"atlas is not empty at boulder {i}")
        overlay = Image.open(APPROVED / "terrain" / "nodes" / f"boulder_overlay_{i}.png").convert("RGBA")
        if overlay.size != (32, 48):
            raise SystemExit(f"boulder {i} is {overlay.size}")
        canvas.paste(overlay, (x, 32), overlay)

    mine = Image.open(APPROVED / "terrain" / "nodes" / "gold_mine.png").convert("RGBA")
    quarry = Image.open(APPROVED / "terrain" / "nodes" / "quarry.png").convert("RGBA")
    if mine.size != (80, 92) or quarry.size != (80, 92):
        raise SystemExit(f"node size mine={mine.size} quarry={quarry.size}")
    canvas.paste(mine, (0, 128), mine)
    canvas.paste(quarry, (80, 128), quarry)

    trees = []
    for i in range(3):
        src = Image.open(APPROVED / "terrain" / "nodes" / f"tree_{i}.png").convert("RGBA")
        if src.size != (32, 48):
            raise SystemExit(f"tree_{i} is {src.size}")
        trees.append(scale_nearest(src, TREE_W, TREE_H))
    trees.append(trees[0].transpose(Image.Transpose.FLIP_LEFT_RIGHT))
    trees.append(trees[1].transpose(Image.Transpose.FLIP_LEFT_RIGHT))
    for i, tree in enumerate(trees):
        canvas.paste(tree, (160 + i * TREE_W, 128), tree)

    out = SHEETS / "terrain.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out)
    print(f"terrain {canvas.size} -> {out}")
    _patch_terrain_json()


def _derived_tiles() -> list:
    tiles = []
    for corner, x in (("ne", 64), ("nw", 96), ("se", 128), ("sw", 160)):
        tiles.append({"name": f"shore_outer_{corner}", "x": x, "y": 32, "w": 32, "h": 32, "anchor": "top"})
    for i in range(4):
        tiles.append({"name": f"boulder_{i}", "x": 256 + i * 32, "y": 32, "w": 32, "h": 48, "anchor": "bottom"})
    tiles.append({"name": "gold_mine", "x": 0, "y": 128, "w": 80, "h": 92, "anchor": "bottom", "pivot": [40, 86]})
    tiles.append({"name": "quarry", "x": 80, "y": 128, "w": 80, "h": 92, "anchor": "bottom", "pivot": [40, 86]})
    for i in range(5):
        tiles.append({
            "name": f"tree_wide_{i}",
            "x": 160 + i * TREE_W,
            "y": 128,
            "w": TREE_W,
            "h": TREE_H,
            "anchor": "bottom",
            "pivot": [TREE_W // 2, TREE_H],
        })
    return tiles


def _patch_terrain_json() -> None:
    data = json.loads(TERRAIN_JSON.read_text())
    owned = {tile["name"] for tile in _derived_tiles()}
    kept = [tile for tile in data.get("tiles", []) if tile.get("name") not in owned]
    data["tiles"] = kept + _derived_tiles()
    TERRAIN_JSON.write_text(json.dumps(data, indent=2) + "\n")
    print("patched data/art/terrain.json")


def main() -> None:
    # Optional names limit the pass: `buildings`, `terrain`, `units`.
    only = [arg for arg in sys.argv[1:] if not arg.startswith("-")]
    if not only or "terrain" in only:
        build_terrain()
    if not only or "buildings" in only:
        build_buildings()
    if not only or "units" in only:
        build_units()


if __name__ == "__main__":
    main()
