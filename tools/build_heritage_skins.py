"""Prepare the existing INCOM models for the Heritage case and render its cards."""

import argparse
from collections import Counter
from pathlib import Path
from struct import pack_into, unpack_from

from build_newyear_player_knives import bone_index, third_person
from build_newyear_skins import (
    MODELS, ROOT, checked_model, enlarge_atlases, nearest, texture_records, visible_texture,
)
from build_palette_skins import BUTTERFLY_GRADIENT_RAMP
from goldsrc_skin_geometry import bone_transforms, dot, print_projection, scale_texture_uvs, studio_meshes, triangles
from newyear_stock_parts import clustered_colors, use_stock
from preview_newyear_skins import png, render


SOURCES = (
    ("m4a1_incom", "m4a1/incom"),
    ("ak47_incom", "ak47/incom"),
    None,  # Retired slot. Preserve the stored reward codes that follow it.
    ("awp_fever_dream", "awp/fever_dream"),
    ("ak47_elite_build", "ak47/elite_build"),
    ("m4a1_golden_coil", "m4a1/golden_coil"),
    ("awp_lightning_strike", "awp/lightning_strike"),
    ("deagle_blaze", "deagle/blaze"),
    ("m4a1_asiimov", "m4a1/asiimov"),
    ("ak47_bloodsport", "ak47/bloodsport"),
    ("awp_dragon_lore", "awp/dragon_lore"),
    ("glock_fade", None),
    ("ak47_fire_serpent", "ak47/fire_serpent"),
    ("m4a1_chanticos_fire", "m4a1/chanticos_fire"),
    ("usp_kill_confirmed", "usp/kill_confirmed"),
    ("karambit_emerald", "knife/karambit/doppler_emerald_v2"),
    ("butterfly_crimson_web", "knife/butterfly/crimson_web"),
    ("skeleton_case_hardened", "knife/skeleton/case_hardened"),
)
FIRST_CARD = 123
ORDERED_DITHER = ((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))


def indexed_atlas(model, record, width, height):
    _, _, w, h, offset = record
    columns = [min(w - 1, (2*x + 1)*w//(2*width)) for x in range(width)]
    source = memoryview(model)[offset:offset + w*h]
    pixels = bytearray()
    for y in range(height):
        row = min(h - 1, (2*y + 1)*h//(2*height))*w
        pixels.extend(source[row + x] for x in columns)
    return pixels + model[offset + w*h:offset + w*h + 768]


def write_atlases(model, stem, atlases):
    """Replace the embedded texture block and keep all geometry and animations."""
    _, table, start = unpack_from("<3i", model, 180)
    assert table + 80*len(atlases) <= start <= len(model)
    result = bytearray(model[:start])
    result[8:72] = (stem + ".mdl").encode().ljust(64, b"\0")
    for i, (width, height, pixels) in enumerate(atlases):
        pack_into("<3i", result, table + 80*i + 68, width, height, len(result))
        result.extend(pixels)
    pack_into("<i", result, 72, len(result))
    return result


def normalize(model, stem):
    atlases, scales = [], {}
    for i, record in enumerate(texture_records(model)):
        _, _, w, h, _ = record
        ratio = min(1, 512/max(w, h))
        width = max(4, (round(w*ratio) + 3) & ~3)
        height = max(4, (round(h*ratio) + 3) & ~3)
        pixels = indexed_atlas(model, record, min(width, w), min(height, h))
        native_w, native_h = min(width, w), min(height, h)
        if (width, height) != (native_w, native_h):
            # Extend padding pixels without changing the coordinates of unscaled faces.
            source = pixels
            pixels = bytearray()
            for y in range(height):
                start = min(y, native_h - 1)*native_w
                row = source[start:start + native_w]
                pixels.extend(row + row[-1:]*(width - native_w))
            pixels.extend(source[native_w*native_h:])
        if (native_w, native_h) != (w, h):
            scales[i] = native_w/w, native_h/h
        atlases.append((width, height, pixels))
    result = write_atlases(model, stem, atlases)
    visited = set()
    for _, material, offset, *_ in studio_meshes(result):
        if material not in scales or offset in visited:
            continue
        visited.add(offset)
        sx, sy = scales[material]
        while count := unpack_from("<h", result, offset)[0]:
            offset += 2
            for j in range(abs(count)):
                cursor = offset + 8*j + 4
                u, v = unpack_from("<2h", result, cursor)
                pack_into("<2h", result, cursor, round(u*sx), round(v*sy))
            offset += 8*abs(count)
    return result


def lightning_view(donor, stock, stem):
    """Put the original finish on the stock AWP animations and grip."""
    materials = {record[0]: record for record in texture_records(donor)}
    atlases, scales = [], {}
    for i, record in enumerate(texture_records(stock)):
        name, _, w, h, _ = record
        custom = materials[name]
        factor = min(512 // max(w, h), max(1, round(custom[2] / w)))
        width, height = w*factor, h*factor
        source = stock if name.startswith("view_") else donor
        atlases.append((width, height, indexed_atlas(source, record if source is stock else custom, width, height)))
        scales[i] = (factor, factor)
    result = write_atlases(stock, stem, atlases)
    scale_texture_uvs(result, scales)
    return result


def lightning_player(donor, stock):
    """Align the existing third-person rifle to the stock shoulder and muzzle length."""
    def x_range(model):
        allowed = {i for i, tx in enumerate(texture_records(model)) if visible_texture(tx)}
        values = [p[0] for _, tri in triangles(model, allowed) for p, _, _ in tri]
        return min(values), max(values)

    frames = bone_transforms(donor)
    hand = frames[bone_index(donor, b"Bip01 R Hand")][1][0]
    old_min, old_max = x_range(donor)
    new_min, new_max = x_range(stock)
    front_scale = (new_min - hand)/(old_min - hand)
    back_scale = (new_max - hand)/(old_max - hand)
    result = bytearray(donor)
    updated = set()
    for _, _, _, count, bones, verts in studio_meshes(donor):
        if verts in updated:
            continue
        updated.add(verts)
        for i in range(count):
            offset = verts + 12*i
            local = unpack_from("<3f", donor, offset)
            basis, origin = frames[donor[bones + i]]
            x = dot(basis[0], local) + origin[0]
            correction = (x - hand)*((front_scale if x < hand else back_scale) - 1)
            pack_into("<3f", result, offset, *(value + correction*axis for value, axis in zip(local, basis[0])))
    return result


def fade_color(position, tone):
    index = max(0, min(6.9999, position*7))
    left = int(index)
    ratio = index - left
    ratio = ratio*ratio*(3 - 2*ratio)
    a, b = BUTTERFLY_GRADIENT_RAMP[left:left + 2]
    gain = .82 + .23*tone
    return tuple(min(255, round((x + (y - x)*ratio)*gain)) for x, y in zip(a, b))


def glock_fade(stock, player):
    model = enlarge_atlases(stock)
    result = bytearray(model)
    records = tuple(texture_records(model))
    slot = 0 if player else next(i for i, record in enumerate(records) if record[0] == "glock_slide.bmp")
    _, _, w, h, offset = records[slot]
    end = offset + w*h
    palette = [tuple(model[i:i + 3]) for i in range(end, end + 768, 3)]
    maps, _ = print_projection(model, records, {slot}, idle=not player, continuous=True)
    axis, _, used, _ = maps[slot]
    donor_palette = Counter()
    colors, unpainted = [], bytearray()
    for i, pixel in enumerate(model[offset:end]):
        u, v = i % w, i//w
        red, green, blue = palette[pixel]
        stock_part = player and use_stock("glock18", 128*u/w, 64*v/h)
        unpainted.append(stock_part)
        if stock_part:
            color = (red, green, blue)
            donor_palette[color] += 1
        else:
            along = axis[i] if used[i] else u/w
            dither = (ORDERED_DITHER[v % 4][u % 4] - 7.5)/900
            color = fade_color(along + dither, (.25*red + .6*green + .15*blue)/255 + dither)
        colors.append(color)
    protected = clustered_colors(donor_palette, 64) if player else []
    indices = (256-len(protected))//4
    ramp_palette = [fade_color(u/(indices - 1), value/3) for u in range(indices) for value in range(4)]
    new_palette = protected + ramp_palette
    lookup = {rgb: nearest(rgb, protected) for rgb in donor_palette}
    paint_lookup = {rgb: len(protected) + nearest(rgb, ramp_palette)
                    for rgb in {rgb for rgb, keep in zip(colors, unpainted) if not keep}}
    result[offset:end] = bytes(lookup[rgb] if keep else paint_lookup[rgb] for rgb, keep in zip(colors, unpainted))
    result[end:end + 768] = bytes(v for rgb in new_palette for v in rgb).ljust(768, b"\0")
    return result


def build(output):
    model_dir = output/"models/incom/heritage"
    card_dir = output/"motd/newyear/skins"
    model_dir.mkdir(parents=True, exist_ok=True)
    card_dir.mkdir(parents=True, exist_ok=True)
    knife_template = (MODELS/"p_knife.mdl").read_bytes()
    for slot, entry in enumerate(SOURCES):
        if entry is None:
            continue
        stem, source = entry
        if source is None:
            view = glock_fade((MODELS/"v_glock18.mdl").read_bytes(), False)
            player = glock_fade((MODELS/"p_glock18.mdl").read_bytes(), True)
        else:
            weapon = source.split("/")[0]
            folder = MODELS/"incom"/source
            view = (folder/f"v_{weapon}.mdl").read_bytes()
            if weapon == "knife":
                player = third_person(view, knife_template, "p_" + stem, source.split("/")[1])
            else:
                player = (folder/f"p_{weapon}.mdl").read_bytes()
            if stem == "awp_lightning_strike":
                view = lightning_view(view, (MODELS/"v_awp.mdl").read_bytes(), "v_"+stem)
                player = lightning_player(player, (MODELS/"p_awp.mdl").read_bytes())
        for prefix, model in (("v", view), ("p", player)):
            name = f"{prefix}_{stem}"
            model = checked_model(normalize(model, name))
            assert all(w % 4 == h % 4 == 0 and max(w, h) <= 512 for _, _, w, h, _ in texture_records(model))
            (model_dir/f"{name}.mdl").write_bytes(model)
            if prefix == "v":
                png(card_dir/f"{FIRST_CARD + slot}.png", 480, 224, render(model, 480, 224, idle=True))
        print(f"Built {stem}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", nargs="?", type=Path, default=ROOT/"cstrike")
    build(parser.parse_args().output)
