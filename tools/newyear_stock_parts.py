"""Restore the stock hardware on the winter M4A1, AK-47, and Glock models."""
from collections import Counter
from heapq import heappop, heappush
from struct import pack, pack_into, unpack_from

from build_newyear_skins import checked_model, texture_records, visible_texture

STOCK_PART_WEAPONS = {"m4a1", "ak47", "glock18"}


def parts(model):
    skins, families, skin_table, body_count, body_table = unpack_from('<5i', model, 192)
    assert families == 1
    lookup = unpack_from(f'<{skins}h', model, skin_table)
    for body in range(body_count):
        n, _, table=unpack_from('<3i', model, body_table+76*body+64)
        for variant in range(n):
            offset=table+112*variant
            count, meshes, verts, bones, positions=unpack_from('<5i', model, offset+72)
            entries=[]
            for i in range(count):
                mesh=meshes+20*i
                face_count, cursor, skin, _, _ = unpack_from('<5i', model, mesh)
                entries.append((mesh, face_count, cursor, lookup[skin]))
            yield body, variant, offset, verts, bones, positions, entries

def faces(model, cursor):
    result=[]
    while n:=unpack_from('<h', model, cursor)[0]:
        corners=[unpack_from('<4h', model, cursor+2+8*i) for i in range(abs(n))]
        cursor+=2+8*abs(n)
        for i in range(2, len(corners)):
            a, b=(0, i-1) if n<0 else (i-2, i-1)
            if n>0 and i%2:
                a, b=b, a
            result.append((corners[a], corners[b], corners[i]))
    return result

STOCK_VIEW_ATLASES = {
    'ak47': {'reticle.bmp','magazine.bmp','handle.bmp'},
    'm4a1': {'barrel.bmp','handle.bmp','silencer.bmp'},
    'glock18': {'glock_base.bmp','glock_barrel.bmp','glock_mag.bmp'},
}


def all_between(triangle, left, right):
    return all(left<=v<=right for v,*_ in triangle)

def stock_face(weapon, name, triangle):
    if name in STOCK_VIEW_ATLASES[weapon]:
        return True
    if weapon=='ak47' and name=='barrel.bmp':
        return not all_between(triangle, 82, 93)
    if weapon=='ak47' and name=='lower_body.bmp':
        return all_between(triangle, 151, 158) or all_between(triangle, 227, 232)
    # The M4A1 magazine atlas also carries two sections of the handguard.
    if weapon=='m4a1' and name=='magazine.bmp':
        return all_between(triangle, 69, 80)
    return False

def atlas_bytes(model, record):
    _, _, w, h, offset=record
    return model[offset:offset+w*h+768]

def faces_to_commands(tris):
    commands=bytearray()
    for tri in tris:
        commands.extend(pack('<h', 3))
        for corner in tri:
            commands.extend(pack('<4h',*corner))
    commands.extend(b'\0\0')
    return commands

def restore_view_model(weapon, stock, original):
    """Use stock UVs on the hardware and retain painted UVs on adjacent surfaces."""
    result=bytearray(original)
    records=list(texture_records(original))
    donors=list(texture_records(stock))
    assert [r[0] for r in records]==[r[0] for r in donors]
    output_records = records.copy()
    stock_slots={}
    for reference, painted in zip(parts(stock), parts(original), strict=True):
        body, variant, offset, verts, bones, pos, entries=painted
        assert reference[:2]==painted[:2] and reference[3]==verts
        if not any(visible_texture(records[m[3]]) for m in entries):
            continue
        replacements=[]
        for raw, paint in zip(reference[6], entries, strict=True):
            mesh, count, cursor, index=paint
            assert (count, index)==(raw[1], raw[3])
            native=faces(stock, raw[2])
            scaled=faces(original, cursor)
            assert len(native)==len(scaled)==count
            assert all(tuple(c[:2] for c in src)==tuple(c[:2] for c in dst) for src, dst in zip(native, scaled, strict=True))
            name=records[index][0]
            selected=[stock_face(weapon, name, triangle) for triangle in native]
            if not any(selected):
                replacements.append((index, scaled))
                continue
            label, flags, w, h, _=donors[index]
            if all(selected):
                pixels=len(result)
                result.extend(atlas_bytes(stock, donors[index]))
                output_records[index]=(label, flags, w, h, pixels)
                replacements.append((index, native))
            else:
                if index not in stock_slots:
                    stock_slots[index]=len(output_records)
                    pixels=len(result)
                    result.extend(atlas_bytes(stock, donors[index]))
                    output_records.append((label.replace('.bmp','_stock.bmp'), flags, w, h, pixels))
                for choice, material, triangles in ((False, index, scaled),(True, stock_slots[index], native)):
                    group=[t for t, keep in zip(triangles, selected, strict=True) if keep==choice]
                    replacements.append((material, group))
        # GoldSrc lights normals in mesh order; each mesh needs a contiguous range.
        old_count, old_bones, old_normals=unpack_from('<3i', original, offset+92)
        normal_bones=bytearray()
        normal_vectors=bytearray()
        draw_meshes=[]
        for material, group in replacements:
            order=sorted({n for tri in group for _, n, _, _ in tri})
            assert all(0<=n<old_count for n in order)
            remap={n:len(normal_bones)+i for i, n in enumerate(order)}
            normal_bones.extend(original[old_bones+n] for n in order)
            normal_vectors.extend(b''.join(original[old_normals+12*n:old_normals+12*(n+1)] for n in order))
            cursor=len(result)
            result.extend(faces_to_commands([tuple((v, remap[n], u, t) for v, n, u, t in triangle) for triangle in group]))
            draw_meshes.append((len(group), cursor, material, len(order), 0))
        result.extend(bytes(-len(result)%4))
        bones_index=len(result)
        result.extend(normal_bones)
        result.extend(bytes(-len(result)%4))
        normals_index=len(result)
        result.extend(normal_vectors)
        assert 0 < len(normal_bones) < 2048
        pack_into('<3i', result, offset+92, len(normal_bones), bones_index, normals_index)
        pack_into('<2i', result, offset+72, len(draw_meshes), len(result))
        for mesh in draw_meshes:
            result.extend(pack('<5i',*mesh))
    result.extend(bytes(-len(result)%4))
    skin_table=len(result)
    result.extend(pack(f'<{len(output_records)}h',*range(len(output_records))))
    result.extend(bytes(-len(result)%4))
    records_table=len(result)
    texture_start=records_table+80*len(output_records)
    texture_block=bytearray()
    for name, flags, w, h, off in output_records:
        result.extend(pack('<64s4i', name.encode(), flags, w, h, texture_start+len(texture_block)))
        texture_block.extend(result[off:off+w*h+768])
    result.extend(texture_block)
    pack_into('<3i', result, 180, len(output_records), records_table, texture_start)
    pack_into('<3i', result, 192, len(output_records), 1, skin_table)
    pack_into('<i', result, 72, len(result))
    return result


def polygon(x, y, verts):
    return sum((y0>y)!=(y1>y) and x<(x1-x0)*(y-y0)/(y1-y0)+x0
               for (x0, y0),(x1, y1) in zip(verts, verts[1:]+verts[:1]))%2==1

# Masks use the coordinate system of the original player atlases.
AK_MAGAZINE=((109, 49),(132, 47),(139, 75),(155, 103),(147, 124),(118, 87))
AK_GRIP=((70, 54),(87, 54),(89, 65),(79, 91),(63, 90),(65, 78))
GLOCK_PAINT=((1, 0),(99, 0),(105, 2),(108, 7),(109, 9),(53, 9),(50, 12),(35, 12),(31, 16),(1, 16))


def use_stock(weapon, u, v):
    if weapon=='ak47':
        return (u>=188 or (112<=u<=138 and 26<=v<38) or polygon(u, v, AK_MAGAZINE)
                or (108<=u<=156 and v>=73) or polygon(u, v, AK_GRIP))
    if weapon=='m4a1':
        return u>=139 or (41<=u<=82 and v<=15) or (76<=u<=99 and v>=34.5)
    return not polygon(u, v, GLOCK_PAINT)

def clustered_colors(colors, budget):
    if len(colors)<=budget:
        return sorted(colors)
    queue=[]
    n=0
    def enqueue(group):
        nonlocal n
        if len(group)<2:
            heappush(queue,(0, n, 0, group))
        else:
            channel=max(range(3), key=lambda k:max(c[k] for c in group)-min(c[k] for c in group))
            span=max(c[channel] for c in group)-min(c[channel] for c in group)
            rank=span*sum(colors[c] for c in group)**.35
            heappush(queue,(-rank, n, channel, group))
        n+=1
    enqueue(list(colors))
    while len(queue)<budget:
        _, _, axis, group=heappop(queue)
        group.sort(key=lambda c:(c[axis], c))
        half=len(group)//2
        enqueue(group[:half])
        enqueue(group[half:])
    palette=[]
    for _, _, _, group in queue:
        weight=sum(colors[c] for c in group)
        palette.append(tuple(round(sum(c[i]*colors[c] for c in group)/weight) for i in range(3)))
    return palette

def restore_player_model(weapon, stock, original):
    """Composite stock islands into the single indexed player atlas."""
    painted,=tuple(texture_records(original))
    native,=tuple(texture_records(stock))
    _, _, w, h, offset=painted
    _, _, ow, oh, old=native
    assert painted[0]==native[0]
    src=atlas_bytes(stock, native)
    art=atlas_bytes(original, painted)
    palette=[tuple(art[i:i+3]) for i in range(w*h, len(art), 3)]
    old_palette=[tuple(src[i:i+3]) for i in range(ow*oh, len(src), 3)]
    stock_index=[]
    bins=[Counter(), Counter()]
    for y in range(h):
        for x in range(w):
            pos=y*w+x
            u, v=x*ow/w, y*oh/h
            raw=src[min(int(v), oh-1)*ow+min(int(u), ow-1)]
            use_raw=use_stock(weapon, u, v)
            stock_index.append(raw if use_raw else -1)
            bins[use_raw][(old_palette[raw] if use_raw else palette[art[pos]])]+=1
    # Share the indexed palette while giving the artwork the larger color budget.
    protected=clustered_colors(bins[1], 80)
    main=clustered_colors(bins[0], 256-len(protected))
    def closest(color, choices):
        return min(range(len(choices)), key=lambda i:sum((a-b)**2 for a, b in zip(color, choices[i])))
    remap_paint={c:closest(c, main) for c in bins[0]}
    remap_stock={c:len(main)+closest(c, protected) for c in bins[1]}
    tex=bytes(remap_paint[palette[art[i]]] if raw<0 else remap_stock[old_palette[raw]]
              for i, raw in enumerate(stock_index))
    new=bytes(k for c in main+protected for k in c).ljust(768, b'\0')
    result=bytearray(original)
    result[offset:offset+w*h+768]=tex+new
    return result

def validate(before, after, view):
    checked_model(after)
    records=tuple(texture_records(after))
    assert all(w%4==h%4==0 and 0<w<=512 and 0<h<=512 for _, _, w, h, _ in records)
    for old, new in zip(parts(before), parts(after), strict=True):
        assert old[:6]==new[:6]
        def surface(model, p):
            nn, nb, nv=unpack_from('<3i', model, p[2]+92)
            start=0
            surface=Counter()
            for mesh, _, cursor, _ in p[6]:
                count=unpack_from('<i', model, mesh+12)[0]
                for face in faces(model, cursor):
                    for _, j, _, _ in face:
                        assert start <= j < start+count <= nn
                    surface[tuple((v, model[nb+j], bytes(model[nv+12*j:nv+12*j+12])) for v, j, _, _ in face)]+=1
                start+=count
            assert nn==start
            return surface
        assert surface(before, old)==surface(after, new)
        for _, count, cursor, material in new[6]:
            assert 0<=material<len(records)
            _, _, w, h, _=records[material]
            assert count==len(faces(after, cursor))
            assert all(0<=u<w and 0<=v<h for face in faces(after, cursor) for _, _, u, v in face)
    if view == 'p':
        first_texture = records[0][4]
        assert before[:first_texture] == after[:first_texture]
    for field in (140, 148, 156, 164, 172):
        assert before[field:field+8]==after[field:field+8]


def restore_stock_parts(weapon, prefix, stock, original):
    """Preserve the paint design, vertex positions, and animation channels."""
    if weapon not in STOCK_PART_WEAPONS:
        return original
    restore = restore_view_model if prefix == "v" else restore_player_model
    model = restore(weapon, stock, original)
    validate(original, model, prefix)
    return model
