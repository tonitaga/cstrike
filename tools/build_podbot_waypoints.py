"""Generate PODBot waypoints from GoldSrc BSP collision hulls."""
import argparse
from collections import defaultdict, deque
from dataclasses import dataclass
from math import dist
from pathlib import Path
import re
from struct import Struct, unpack_from

ROOT = Path(__file__).resolve().parents[1] / "cstrike"
TARGETS = ("$2000$_jungle", "$2000$_xmas", "$2002$", "$3000$_b3",
           "35hp_radija", "35hp_xmas", "aim_deagle", "aim_usp",
           "awp_india", "awp_india_long", "awp_india_xmas", "awp_lego", "cs_mansion",
           "de_dust2_2x2", "de_dust2_2x2_xmas", "de_dust2_2x2_xmas_incom",
           "de_mirage", "fy_pool_day", "fy_tuscan", "fy_xmas")
HEADER = Struct("<8sii32s32s")
WAYPOINT = Struct("<ii3ff4f8h8H24f8iI")
T, CT, GOAL, LADDER = 1 << 29, 1 << 30, 1 << 4, 1 << 5
SAFE_CONTENTS = {-1, -3}  # Empty or water; reject solid, sky, slime and lava.
MAX_NODES = 1024
# PODBot uses ground-level spawns on these maps. The raised spawns have
# drop-only access to the arena and cannot be destinations in its route graph.
PODBOT_SPAWN_CEILINGS = {"$2002$": -150, "$2000$_xmas": 0}
MAP_GRID_SPACING = {"de_mirage": 56, "de_dust2_2x2_xmas_incom": 64}


@dataclass(frozen=True)
class Hull:
    head: int
    offset: tuple
    bounds: tuple = ()


class Map:
    def __init__(self, path):
        data = path.read_bytes()
        if unpack_from("<i", data)[0] != 30:
            raise ValueError(f"Unsupported BSP version: {path}")
        lumps = [unpack_from("<ii", data, 4+8*i) for i in range(15)]

        def lump(index):
            at, length = lumps[index]
            return data[at:at+length]

        self.planes = list(Struct("<4fi").iter_unpack(lump(1)))
        self.nodes = list(Struct("<ihh").iter_unpack(lump(9)))
        models = list(Struct("<9f7i").iter_unpack(lump(14)))
        self.world = Hull(models[0][10], (0.,0.,0.))
        self.solids = []
        self.spawns = []
        self.goals = []
        self.hazards = []
        self.ladders = []
        for block in re.findall(rb'\{([^{}]*)\}', lump(0)):
            entity = dict(re.findall(rb'"([^"]*)"\s*"([^"]*)"',block))
            classname = entity.get(b"classname")
            model = entity.get(b"model", b"")
            point = tuple(map(float, entity.get(b"origin", b"0 0 0").split()))
            if classname in (b"info_player_deathmatch", b"info_player_start"):
                self.spawns.append((point,T if classname == b"info_player_deathmatch" else CT))
            elif classname == b"info_bomb_target":
                self.goals.append(point)
            if not model.startswith(b"*"):
                continue
            brush = models[int(model[1:])]
            bounds = tuple(k+d for k,d in zip(brush[:6], point*2))
            if classname == b"func_bomb_target":
                self.goals.append(tuple((a+b)/2 for a,b in zip(bounds[:3],bounds[3:])))
            elif classname == b"trigger_hurt" and float(entity.get(b"dmg", b"10")) > 0:
                self.hazards.append(bounds)
            elif classname == b"func_ladder":
                self.ladders.append(bounds)
            elif classname in (b"func_wall", b"func_wall_toggle", b"func_breakable", b"func_train", b"func_plat"):
                if brush[10] >= 0:
                    self.solids.append(Hull(brush[10], point, bounds))

    def hull_segments(self, node, a, b, lo=0., hi=1.):
        if node < 0:
            yield lo, hi, node
            return
        plane,left,right = self.nodes[node]
        nx,ny,nz,d,kind = self.planes[plane]
        if kind < 3:
            start,end = a[kind]-d,b[kind]-d
        else:
            start = a[0]*nx+a[1]*ny+a[2]*nz-d
            end = b[0]*nx+b[1]*ny+b[2]*nz-d
        if start >= 0 and end >= 0:
            yield from self.hull_segments(left,a,b,lo,hi)
        elif start < 0 and end < 0:
            yield from self.hull_segments(right,a,b,lo,hi)
        else:
            fraction = max(0.,min(1.,start/(start-end)))
            point = tuple(x+(y-x)*fraction for x,y in zip(a,b))
            cut = lo+(hi-lo)*fraction
            near,far = (left,right) if start >= 0 else (right,left)
            if cut > lo:
                yield from self.hull_segments(near,a,point,lo,cut)
            if cut < hi:
                yield from self.hull_segments(far,point,b,cut,hi)

    def first_hit(self, a, b):
        for hull in (self.world,*self.solids):
            if hull.bounds and any(max(a[i],b[i])+36 < hull.bounds[i]
                                   or min(a[i],b[i])-36 > hull.bounds[i+3] for i in range(3)):
                continue
            start = tuple(x-y for x,y in zip(a,hull.offset))
            end = tuple(x-y for x,y in zip(b,hull.offset))
            hit = next((lo for lo,_,leaf in self.hull_segments(hull.head,start,end)
                        if leaf not in SAFE_CONTENTS),None)
            if hit is not None:
                yield hit

    def safe(self,p):
        return not any(all(bounds[i] <= p[i] <= bounds[i+3] for i in range(3))
                       for bounds in self.hazards)

    def floor_at(self,x,y,z,rise=20,drop=30):
        for offset in (rise, min(8,rise), 0, -8):
            head = (x,y,z+offset)
            feet = (x,y,z-drop)
            if head[2] <= feet[2]:
                continue
            hit = min(self.first_hit(head,feet),default=1.)
            if 0 < hit < 1:
                p = (x,y,round(head[2]+(feet[2]-head[2])*hit+2.,2))
                if self.safe(p):
                    return p
        return None

    def walk(self,a,b):
        if abs(a[2]-b[2])>25:
            return False
        # Flat paths must be direct. For a stair rise, check the raised hull
        # and confirm there is supporting ground along the segment.
        hit = min(self.first_hit(a,b), default=None)
        if hit is not None:
            if hit == 0 or abs(a[2]-b[2]) <= 2:
                return False
            high=max(a[2],b[2])+2
            if list(self.first_hit((a[0],a[1],high),(b[0],b[1],high))):
                return False
        for f in (.25,.5,.75):
            x,y,z=(s+(t-s)*f for s,t in zip(a,b))
            p=self.floor_at(x,y,z,rise=12,drop=24)
            if p is None or abs(p[2]-z)>17:
                return False
        return True


def build(level, spacing):
    neighbors = ((1,0),(-1,0),(0,1),(0,-1),(1,1),(1,-1),(-1,1),(-1,-1))
    nodes, edges, flags = [], [], []
    cells = defaultdict(list)
    pending=deque()

    def add(p, flag=0):
        i = len(nodes)
        nodes.append(p);edges.append(set());flags.append(flag)
        cells[(round(p[0]/spacing),round(p[1]/spacing))].append(i)
        pending.append(i)
        return i

    def link(a,b):
        if a==b or b in edges[a] or len(edges[a])>=8 or len(edges[b])>=8:
            return
        edges[a].add(b);edges[b].add(a)

    for point,flag in level.spawns:
        floor_point=level.floor_at(*point,rise=24,drop=160)
        if floor_point is None:
            continue
        nearby=next((i for i,p in enumerate(nodes)
                     if flags[i] == flag and dist(p,floor_point)<20),None)
        if nearby is None:
            add(floor_point,flag)
    if not nodes:
        raise ValueError("No safe player spawns")
    while pending:
        i=pending.popleft()
        x,y,z=nodes[i]
        gx,gy=round(x/spacing),round(y/spacing)
        for dx,dy in ((0,0),*neighbors):
            key=(gx+dx,gy+dy)
            px,py=key[0]*spacing,key[1]*spacing
            p=level.floor_at(px,py,z)
            if p is None:
                continue
            near=[j for j in cells[key] if dist(p,nodes[j])<12]
            if near:
                for j in near:
                    if level.walk(nodes[i],nodes[j]):
                        link(i,j)
            elif len(nodes) < MAX_NODES and level.walk(nodes[i],p):
                link(i,add(p))
    def connected_components():
        unseen = set(range(len(nodes)))
        components = []
        while unseen:
            first = min(unseen)
            unseen.remove(first)
            pending = [first]
            component = []
            while pending:
                index = pending.pop()
                component.append(index)
                for neighbor in sorted(edges[index] & unseen):
                    unseen.remove(neighbor)
                    pending.append(neighbor)
            components.append(component)
        return components

    # Repair grid seams by testing direct, walkable links between components.
    membership = {i: group for group,part in enumerate(connected_components()) for i in part}
    for i, point in enumerate(nodes):
        if len(edges[i]) >= 8:
            continue
        x, y = (round(coord/spacing) for coord in point[:2])
        candidates = []
        for dy in range(-2,3):
            for dx in range(-2,3):
                for j in cells[(x+dx,y+dy)]:
                    if j <= i or membership[i] == membership[j] or len(edges[j]) >= 8:
                        continue
                    distance = dist(nodes[i],nodes[j])
                    if distance <= min(125,spacing*1.7):
                        candidates.append((distance,j))
        for _,j in sorted(candidates):
            if len(edges[i]) >= 8:
                break
            if level.walk(nodes[i],nodes[j]):
                link(i,j)

    # Keep the climbing line on the face of the ladder. The upper endpoint can
    # be above open air, so connect it directly to a nearby landing.
    walk_nodes = len(nodes)
    for bounds in level.ladders:
        if len(nodes) + 2 > MAX_NODES:
            break
        center = [(bounds[i] + bounds[i+3]) / 2 for i in range(2)]
        width = [bounds[i+3] - bounds[i] for i in range(2)]
        normal = min(range(2), key=width.__getitem__)
        across = 1 - normal
        options = []
        for face in (-1, 1):
            for offset in (6, 10, 14, 16, 17):
                for fraction in (0, -.28, .28):
                    xy = center.copy()
                    xy[normal] += face * (width[normal] / 2 + offset)
                    xy[across] += width[across] * fraction
                    low = level.floor_at(*xy, bounds[2] + 38, rise=8, drop=35)
                    if low is None or bounds[5] + 38 - low[2] < 45:
                        continue
                    lower_approaches = []
                    upper_landings = []
                    for i, point in enumerate(nodes[:walk_nodes]):
                        if len(edges[i]) == 8:
                            continue
                        if abs(point[2] - low[2]) <= 22 and dist(low, point) <= 125 and level.walk(low, point):
                            lower_approaches.append((dist(low, point), i))
                        if abs(point[2] - bounds[5] - 38) <= 10:
                            top = (*xy, point[2])
                            distance = dist(top, point)
                            if (distance <= 85 and level.safe(top) and not list(level.first_hit(low, top))
                                    and not list(level.first_hit(top, point))):
                                upper_landings.append((distance, i, top))
                    if lower_approaches and upper_landings:
                        low_dist, lower = min(lower_approaches)
                        high_dist, upper, top = min(upper_landings)
                        options.append((offset, low_dist + high_dist, lower, upper, low, top))
        if options:
            _, _, a, b, low, high = min(options)
            bottom, top = add(low, LADDER), add(high, LADDER)
            link(a, bottom)
            link(bottom, top)
            link(top, b)

    # Some aim maps intentionally separate the teams. Each island gets
    # roaming destinations, and no connection implies an impossible jump.
    playable = [part for part in connected_components()
                if len(part) >= 3 and any(flags[i] & (T | CT) for i in part)]
    selected = sorted(i for part in playable for i in part)
    if not {T,CT} <= {flags[i] for i in selected}:
        raise ValueError("No navigable waypoints for both teams")
    goals = set()
    for part in playable:
        group = set(part)
        free = [i for i in part if not flags[i]]
        for goal in level.goals:
            if free:
                nearest = min(free,key=lambda i:dist(nodes[i],goal))
                if dist(nodes[nearest],goal) <= 180:
                    goals.add(nearest)
        if not (goals & group):
            candidates = free or part
            center = tuple(sum(nodes[i][axis] for i in part)/len(part) for axis in range(3))
            goals.add(min(candidates,key=lambda i:dist(nodes[i],center)))
        for i in sorted(free):
            if len(goals & group) >= 12:
                break
            if all(dist(nodes[i],nodes[j])>=3*spacing for j in goals if j in group):
                goals.add(i)
    kept = set(selected)
    new_index = {i:n for n,i in enumerate(selected)}
    excluded = sum(bool(flag & (T | CT)) for i, flag in enumerate(flags) if i not in kept)
    return [(nodes[i],flags[i] | (GOAL if i in goals else 0),
             sorted(new_index[j] for j in edges[i]&kept)) for i in selected], excluded


def connect_mansion_stairs(level, graph):
    # The two spawn groups are separated by a narrow staircase with 16-unit risers.
    # A uniform grid skips some steps, so sample the flight and its ground-floor hall.
    stairs = [(-237.5, y, z) for y, z in (
        (1, 230), (-31, 222), (-55, 206), (-79, 190), (-103, 174),
        (-127, 158), (-151, 142), (-175, 126), (-199, 110), (-223, 94),
    )]
    stairs.extend([(-212.5, -205, 94), (-112.5, -200, 94), (-12.5, -250, 94),
                   (62.5, -250, 94), (137.5, -225, 94), (162.5, -225, 86)])
    anchors = []
    for endpoint in (stairs[0], stairs[-1]):
        candidates = (i for i, (point, _, links) in enumerate(graph)
                      if len(links) < 8 and dist(endpoint, point) < 80 and level.walk(endpoint, point))
        anchors.append(min(candidates, key=lambda i: dist(endpoint, graph[i][0])))

    first, last = anchors
    points = [graph[first][0], *stairs, graph[last][0]]
    if len(graph) + len(stairs) > MAX_NODES or not all(level.walk(a, b) for a, b in zip(points, points[1:])):
        raise ValueError("No safe staircase between the cs_mansion spawn groups")

    indices = [first, *range(len(graph), len(graph) + len(stairs)), last]
    graph[first][2].append(indices[1])
    graph[last][2].append(indices[-2])
    for i, point in enumerate(stairs, 1):
        graph.append((point, 0, sorted((indices[i-1], indices[i+1]))))


def write(path,graph):
    if len(path.stem.encode())>31:
        raise ValueError("Waypoint map name exceeds format")
    payload=bytearray(HEADER.pack(b"PODWAY!",7,len(graph),path.stem.encode(),b"INCOMSYSTEM"))
    for i,(point,flag,links) in enumerate(graph):
        if not 0<len(links)<=8:
            raise ValueError(f"Invalid links at waypoint {i}")
        distances=[round(dist(point,graph[j][0])) for j in links]
        payload.extend(WAYPOINT.pack(i,flag,*point,0.,*([0.]*4),
            *links,*([-1]*(8-len(links))),*([0]*8),*([0.]*24),
            *distances,*([0]*(8-len(links))),0))
    path.write_bytes(payload)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("maps",nargs="*",default=TARGETS)
    args=parser.parse_args()
    failed=[]
    for name in args.maps:
        if Path(name).name != name:
            raise ValueError(f"Expected a map name: {name}")
        level=Map(ROOT/"maps"/f"{name}.bsp")
        if name in PODBOT_SPAWN_CEILINGS:
            level.spawns = [(point, team) for point, team in level.spawns
                            if point[2] <= PODBOT_SPAWN_CEILINGS[name]]
        candidates=[]
        # These layouts need a finer grid to sample the passages between spawns.
        preferred = MAP_GRID_SPACING.get(name, 75)
        spacings = dict.fromkeys((preferred, 75, 56, 42, 32, 24))
        for spacing in spacings:
            try:
                graph,excluded=build(level,spacing)
                if name == "cs_mansion":
                    connect_mansion_stairs(level, graph)
            except ValueError:
                continue
            candidates.append((excluded,len(graph),graph))
            if not excluded:
                break
        if not candidates:
            failed.append(name)
            print(f"{name}: no connected routes",flush=True)
            continue
        excluded,_,graph=min(candidates,key=lambda item:(item[0],-item[1]))
        write(ROOT/"addons/podbot/wptdefault"/f"{name}.pwf",graph)
        print(f"{name}: {len(graph)} waypoints, {excluded} isolated spawn points",flush=True)
    if failed:
        raise SystemExit("No routes for: "+", ".join(failed))


if __name__ == "__main__":
    main()
