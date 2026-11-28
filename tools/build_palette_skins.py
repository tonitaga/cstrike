"""Build both GoldSrc model variants and the case thumbnails for Palette."""
from bisect import bisect_right
from colorsys import hsv_to_rgb, rgb_to_hsv
from functools import lru_cache
from math import exp, sin
from struct import pack_into, unpack_from
from pathlib import Path

from build_newyear_skins import (MODELS, enlarge_atlases, isolate_player_awp_scope,
                                  nearest, painted_texture, texture_records, write_model)
from goldsrc_skin_geometry import bone_transforms, dot, print_projection, projection, studio_meshes, triangles
from newyear_surface_art import material_palette
from newyear_form_lighting import refine_normals
from preview_newyear_skins import png, render

OUTPUT = MODELS / "incom/palette"
CARDS = MODELS.parent / "motd/newyear/skins"
COLORS = ((92,150,212), (160,182,22), (255,219,106),
          (0,112,255), (0,240,219), (255,25,164),
          (255,26,77), (153,12,49), (159,255,0))
RAMP = ((24,162,195), (22,119,255), (129,42,246), (241,46,215),
        (255,45,123), (255,67,49), (255,163,27), (130,43,104))
AWP_STOPS = (0., .125, .23, .32, .40, .47, .55, .63, .71, .78, .90, 1.)
AWP_RAMP = ((48,197,241), (35,112,238), (88,56,222), (143,54,225),
            (195,44,206), (242,47,138), (246,51,74), (255,183,58),
            (226,56,147), (121,60,226), (45,116,232), (57,188,239))
BLADE_MATERIALS = {
    11: {"blade_inside.bmp", *(f"part_{i}.bmp" for i in range(6,14))},
    12: {*(f"part_{i}.bmp" for i in (1,2,9,10,11,12,13,14,15,16))},
}
RING_MATERIALS = {f"part_{i}.bmp" for i in (17,18,19,20,21,26)}
RETIRED = {1, 4, 6, 10}


def model_name(prefix, skin):
    revision = "gb" if skin == 9 else "g8" if skin in (11,12) else "s2"
    if prefix == "p" and skin == 12:
        revision = "g9"
    if skin == 5 or (prefix == "p" and skin < 9):
        revision = "s3"
    if skin == 7:
        revision = "s4"
    if skin <= 9:
        revision += "b1"
    return f"{prefix}_palette_{skin}{revision}.mdl"


STOCK_AWP_PARTS = {
    "scope.bmp", "scope_clamps.bmp", "awp_scope_stock.bmp", "newparts2.bmp",
    "magazine.bmp", "bolt_handle.bmp", "ejector_port.bmp", "awp_bipod_legs_stock.bmp",
    "barrel.bmp", "awp_barrel_stock_0.bmp", "awp_barrel_stock_12.bmp",
}


def solid_awp_source(prefix):
    reference = MODELS / f"incom/newyear/awp/legendary/{prefix}_awp_r13"
    return reference.with_name(reference.name + ("s1b2.mdl" if prefix == "v" else "p2s1b2.mdl")).read_bytes()


def paint_solid_awp(model, color, prefix):
    stock = enlarge_atlases((MODELS/f"{prefix}_awp.mdl").read_bytes())
    donors = {record[0]: record for record in texture_records(stock)}
    result = bytearray(model)
    for record in texture_records(model):
        name, _, width, height, offset = record
        end = offset + width * height
        if name == "newparts2.bmp":
            _, _, _, _, donor = donors[name]
            result[offset:end+768] = stock[donor:donor+width*height+768]
        if not painted_texture(record) or name in STOCK_AWP_PARTS:
            continue
        region = {
            "buttstock.bmp": ((294,132,330,156),),
            "base.bmp": ((290,98,460,127),),
            "newparts.bmp": ((0,0,511,84),(132,85,511,511),(0,231,131,511)),
            "w_awp.bmp": ((164,66,208,82),(166,36,236,46),(316,48,338,64)),
        }.get(name, ())
        result[offset:end] = bytes(width*height)
        if not region:
            result[end:end+768] = bytes(color)*256
            continue
        _, _, sw, sh, donor = donors[name]
        assert (width,height)==(sw,sh)
        palette_start = donor+width*height
        colors = {bytes(color): 0}
        for left, top, right, bottom in region:
            for y in range(top,bottom+1):
                for x in range(left,right+1):
                    point = y*width+x
                    index = stock[donor+point]
                    rgb = stock[palette_start+index*3:palette_start+index*3+3]
                    # The player atlas packs olive furniture next to the steel.
                    if name == "w_awp.bmp" and min(rgb[0], rgb[1]) - rgb[2] > 5:
                        continue
                    result[offset+point] = colors.setdefault(rgb,len(colors))
        palette = b"".join(colors).ljust(768,b"\0")
        assert len(palette)==768
        result[end:end+768] = palette
    return result


def saturated_color(color):
    hue, saturation, value = rgb_to_hsv(*(c / 255 for c in color))
    saturation = min(1., saturation + (1-saturation)*.77*saturation**.56)
    return tuple(round(c*255) for c in hsv_to_rgb(hue,saturation,value))


def continuous_awp_color(position):
    last = len(AWP_STOPS)-1
    segment = max(0,min(last-1,bisect_right(AWP_STOPS,position)-1))
    left,right = AWP_STOPS[segment:segment+2]
    t = max(0.,min(1.,(position-left)/(right-left)))
    stops = [AWP_RAMP[i] for i in (max(0,segment-1),segment,segment+1,min(segment+2,last))]
    return tuple(max(0.,min(255.,b+.5*t*(c-a+t*(2*a-5*b+4*c-d+t*(3*(b-c)+d-a)))))
                 for a,b,c,d in zip(*stops))


@lru_cache(maxsize=16)
def smooth_awp_atlas(width, height):
    columns = []
    for x in range(width):
        u = x/(width-1)
        columns.append((continuous_awp_color(u), .39+.045*sin(u*7.1)))
    values = []
    for y in range(height):
        v = y/(height-1)
        for base,crest in columns:
            d = v-crest
            shine = min(.80,.84*(.19*exp(-(d/.085)**2)+.41*exp(-((d+.05)/.035)**2)))
            values.append(tuple(round(c*.94+(255-c*.94)*shine) for c in base))
    samples = values[::max(1,len(values)//16000)]
    if len(samples)<256:
        samples=(samples*256)[:256]
    palette = material_palette(samples,256)
    @lru_cache(maxsize=None)
    def index(color):
        return nearest(color,palette)
    pixels = bytes(index(tuple((c//2)*2 for c in color)) for color in values)
    return pixels + bytes(c for rgb in palette for c in saturated_color(rgb))


def paint_smooth_awp(model, records, maps):
    result = bytearray(model)
    for i in maps:
        _,_,width,height,offset = records[i]
        result[offset:offset+width*height+768] = smooth_awp_atlas(width,height)
    return result


BUTTERFLY_GRADIENT_RAMP = ((255,167,25),(255,102,29),(255,55,52),(245,35,100),
                           (255,48,151),(240,58,194),(207,39,224),(156,54,193))


def paint(model, records, maps, skin):
    result = bytearray(model)
    colored = set()
    for i, (xs, ys, valid, lighting) in maps.items():
        name, _, width, height, offset = records[i]
        blade = skin in BLADE_MATERIALS and name in BLADE_MATERIALS[skin]
        ring = skin == 12 and name in RING_MATERIALS
        if skin == 12 and not (blade or ring):
            continue
        colored.add(i)
        end = offset + width * height
        stock = model[offset:end]
        tones = [sum(model[k:k+3])/765 for k in range(end,end+768,3)]
        colors = []
        for at, pixel in enumerate(stock):
            x, y = at % width, at // width
            u, v = (xs[at], ys[at]) if valid[at] else (x/width,y/height)
            if skin == 12 and blade and (not valid[at] or u < .53):
                colors.append(tuple(model[end+pixel*3:end+pixel*3+3]))
                continue
            neutral_handle = skin == 11 and not blade
            gloss = skin >= 11 and not neutral_handle
            if neutral_handle:
                # Dark plum titanium and graphite inserts; both are solid finishes.
                base = (38,34,49) if name in {"part_17.bmp","part_21.bmp"} else (69,55,76)
                relief = 0.
            elif skin < len(COLORS):
                base = COLORS[skin]
                strokes = (sin(u*150+v*25+sin(v*8)),
                           sin(u*104+v*35)*sin(u*47-v*28),
                           sin(u*120+abs((v*18)%2-1)*2.4))
                relief = (.095,.16,.205)[skin//3] * (max(0.,strokes[skin%3])**9-.24)
                relief += (((x*103+y*197)^(x*y*17))%29-14)/560
            else:
                ramp = RAMP
                if skin == 9:
                    # Warm metal sits directly beneath the scope. Both ends are cold.
                    ramp = AWP_RAMP
                    position = u + .017*(.5-v) + .005*sin(v*24 + u*9)
                elif skin == 11:
                    position = u/.48
                    ramp = BUTTERFLY_GRADIENT_RAMP
                elif ring:
                    position = .45 * (u / .22) + .55 * (1-v)
                    ramp = ((111,51,206),(182,48,236),(234,51,187),(255,58,138),
                            (252,58,93),(254,86,43),(255,147,33),(255,174,43))
                else:
                    position = (u-.53)/.47
                    ramp = ((123,55,203),(203,47,227),(254,42,190),(255,61,143),
                            (255,47,65),(255,93,25),(255,176,24),(255,116,32))
                if skin == 9:
                    k = next((i for i in range(len(AWP_STOPS)-1) if position <= AWP_STOPS[i+1]), len(AWP_STOPS)-2)
                    f = (position-AWP_STOPS[k])/(AWP_STOPS[k+1]-AWP_STOPS[k])
                else:
                    q = max(0.,min(6.999,position*7))
                    k = int(q)
                    f = q-k
                f = max(0., min(1., f))
                f *= f*(3-2*f)
                base = tuple(a+(b-a)*f for a,b in zip(ramp[k],ramp[k+1]))
                grain = (((x*103+y*197)^(x*y*17))%31-15)/620
                brushed = .023*sin(v*370+u*16) + .012*sin(v*587-u*12)
                relief = grain + brushed
                if skin == 9:
                    # Multiscale rubbed steel: fine machining marks and soft changes in sheen.
                    pits = max(0., sin(x*1.91+y*.83)*sin(x*.73-y*1.67))**6
                    relief = 1.35 * relief - .09*pits + .047*sin(u*103+sin(v*38))*sin(v*46-u*22)
            face = lighting[at]/255
            gain = ((.68+.48*face+.11*tones[pixel])*(1+relief) if skin >= 9
                    else (.71+.25*face+.14*tones[pixel])*(1+relief))
            if neutral_handle:
                gain = .71 + .57*face + .15*tones[pixel]
            shine = 0.
            if skin == 9 or gloss:
                # Bake a soft reflected band and a narrower polished highlight.
                # Preserve studio UVs and normal shading at run time.
                crest = .32 + .032*sin(u*7.5)
                broad = exp(-((v-crest)/.091)**2)
                specular = exp(-((v-crest+.038)/.023)**2)
                shine = (.15*broad + .30*specular)*(.37+face)
            if skin >= 9 and not neutral_handle:
                shine *= 1 + 4*relief
            colors.append(tuple(max(0,min(255,round(c*gain+(255-c)*shine))) for c in base))
        stride = max(1,len(colors)//8192)
        samples = colors[::stride]
        palette = material_palette((samples*256)[:256] if len(samples)<256 else samples,256)
        cache = {}
        for at, color in enumerate(colors):
            key = tuple(c//3*3+1 for c in color)
            if key not in cache:
                cache[key] = nearest(key,palette)
            result[offset+at] = cache[key]
        result[end:end+768] = bytes(c for color in palette for c in color)
    return refine_normals(result, colored) if skin >= 9 else result


def project_awp_atlases(model, records, paintable, view):
    """Give the gradient a common physical coordinate across separate AWP materials."""
    mesh = list(triangles(model, paintable, idle=view))
    project, _, _ = projection(mesh, invert_horizontal=view)
    frames = bone_transforms(model, idle=view)
    result = bytearray(model)
    visited = set()
    for _, material, cursor, count, bone_offset, vertex_offset in studio_meshes(model):
        if material not in paintable or cursor in visited:
            continue
        visited.add(cursor)
        _, _, width, height, _ = records[material]
        coords = []
        for i in range(count):
            xyz = unpack_from("<3f", model, vertex_offset + i*12)
            basis, origin = frames[model[bone_offset+i]]
            point = tuple(dot(row, xyz)+shift for row,shift in zip(basis,origin))
            u, v, _ = project(point)
            coords.append((round(max(0.,min(1.,u))*(width-1)),
                           round(max(0.,min(1.,v))*(height-1))))
        while (amount := unpack_from("<h", model, cursor)[0]):
            cursor += 2
            for i in range(abs(amount)):
                corner = cursor+8*i
                vertex = unpack_from("<h",model,corner)[0]
                pack_into("<2h",result,corner+4,*coords[vertex])
            cursor += 8*abs(amount)
    return result


def geometry(path, view, optic=False, projected=False):
    model = path.read_bytes()
    if optic:
        model = enlarge_atlases(model)
        if not view:
            model = isolate_player_awp_scope(model)
    records = tuple(texture_records(model))
    paintable = {i for i,r in enumerate(records) if painted_texture(r)}
    if projected:
        model = project_awp_atlases(model, records, paintable, view)
    maps,_ = print_projection(model,records,paintable,idle=view,continuous=True)
    return model,records,maps


def main():
    OUTPUT.mkdir(parents=True,exist_ok=True)
    for prefix in ("v","p"):
        view = prefix == "v"
        stock = solid_awp_source(prefix)
        for skin in range(11):
            if skin in RETIRED:
                continue
            target = OUTPUT/model_name(prefix,skin)
            if skin == 9:
                # The approved gradient uses a custom mesh split for the stock bipod.
                model = target.read_bytes()
            else:
                model = paint_solid_awp(stock, COLORS[skin], prefix)
                model[8:72] = target.name.encode().ljust(64, b"\0")
                write_model(target,model)
            if view:
                png(CARDS/f"{110+skin}.png",480,224,render(model,480,224,idle=True))
            print(prefix,skin,flush=True)
    for skin in (11,12):
        # The approved gradient knife models carry matching hand fits and grip materials.
        view = (OUTPUT/model_name("v",skin)).read_bytes()
        (OUTPUT/model_name("p",skin)).read_bytes()
        png(CARDS/f"{110+skin}.png",480,224,render(view,480,224,idle=True))



if __name__ == "__main__":
    main()
