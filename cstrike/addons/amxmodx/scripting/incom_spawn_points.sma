#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "INCOM Meat Spawn Points"
#define VERSION "1.1"
#define AUTHOR  "Tonitaga"

#define MAX_SPAWN_POINTS     64
#define MIN_POINT_DISTANCE   48.0
#define REMOVE_SEARCH_RADIUS 120.0
#define SHOW_SEGMENTS        12
#define SHOW_TASK            31200
#define SHOW_BEAM_LIFE       8    // 0.8 s, in 0.1 s units
#define SHOW_BEAM_WIDTH      18   // capture-zone style thick beams
#define SHOW_HEIGHT          48.0
#define SHOW_POST_HEIGHT     36.0
#define SHOW_POINTS_PER_TICK 2    // a couple per tick: no datagram overflow
#define DEFAULT_DISTANCE     200

new const SHOW_COLOR[] = {80, 255, 120};
new const POST_COLOR[] = {255, 240, 160};

new Float:g_Points[MAX_SPAWN_POINTS][3];
new g_PointCount, g_PointDir[160], g_PointFile[192];

// Admin-only overlay: rings drawn on the floor with the exclusion radius, so
// overlaps between spawn points are visible before they cause conflicts.
new g_ShowAdmin, g_ShowBeam, g_ShowRingCount, g_ShowRadius, g_ShowCursor;
new Float:g_ShowRings[MAX_SPAWN_POINTS][SHOW_SEGMENTS][3];

public plugin_natives()
{
    register_library("incom_spawn_points");
    register_native("incom_spawn_count", "NativeSpawnCount");
    register_native("incom_spawn_get", "NativeSpawnGet");
}

public plugin_precache()
{
    g_ShowBeam = precache_model("sprites/laserbeam.spr");
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    register_concmd("amx_spawn_add", "AddPoint", ADMIN_CFG, "- add a meat mode spawn point at your feet");
    register_concmd("amx_spawn_remove", "RemovePoint", ADMIN_CFG, "- remove the nearest meat mode spawn point");
    register_concmd("amx_spawn_show", "ToggleShow", ADMIN_CFG, "- show/hide spawn points with their exclusion rings");
    BuildPaths();
    LoadPoints();
}

public NativeSpawnCount(plugin, params)
{
    return g_PointCount;
}

public NativeSpawnGet(plugin, params)
{
    new index = get_param(1);
    if (index < 0 || index >= g_PointCount)
        return 0;
    set_array_f(2, g_Points[index], 3);
    return 1;
}

BuildPaths()
{
    get_localinfo("amxx_configsdir", g_PointDir, charsmax(g_PointDir));
    add(g_PointDir, charsmax(g_PointDir), "/incom_spawn_points");
    new map[64];
    get_mapname(map, charsmax(map));
    formatex(g_PointFile, charsmax(g_PointFile), "%s/%s.ini", g_PointDir, map);
}

LoadPoints()
{
    new file = fopen(g_PointFile, "rt");
    if (!file)
        return;

    new line[128], x[16], y[16], z[16];
    while (fgets(file, line, charsmax(line)) && g_PointCount < MAX_SPAWN_POINTS)
    {
        trim(line);
        if (!line[0] || line[0] == ';')
            continue;
        if (parse(line, x, charsmax(x), y, charsmax(y), z, charsmax(z)) != 3)
            continue;
        g_Points[g_PointCount][0] = str_to_float(x);
        g_Points[g_PointCount][1] = str_to_float(y);
        g_Points[g_PointCount][2] = str_to_float(z);
        g_PointCount++;
    }
    fclose(file);
    server_print("[INCOM Spawn Points] Loaded %d point(s) for this map.", g_PointCount);
}

// Atomic save: write a temporary file first, then swap it into place.
bool:SavePoints()
{
    if (!dir_exists(g_PointDir))
        mkdir(g_PointDir);

    new temporary[200], backup[200];
    formatex(temporary, charsmax(temporary), "%s.tmp", g_PointFile);
    formatex(backup, charsmax(backup), "%s.bak", g_PointFile);
    new file = fopen(temporary, "wt");
    if (!file)
        return false;

    fprintf(file, "; Точки спавна режима «Мясорубка» для этой карты. Формат строки: x y z^n");
    fprintf(file, "; amx_spawn_add - добавить точку там, где вы стоите (максимум %d)^n", MAX_SPAWN_POINTS);
    fprintf(file, "; amx_spawn_remove - удалить ближайшую точку^n");
    fprintf(file, "; amx_spawn_show - показать точки и их кольца исключения^n");
    fprintf(file, "; Режим доступен в голосовании, когда точек не меньше 8.^n");
    for (new i; i < g_PointCount; i++)
        fprintf(file, "%.3f %.3f %.3f^n", g_Points[i][0], g_Points[i][1], g_Points[i][2]);
    fclose(file);

    new bool:hadFile = file_exists(g_PointFile) != 0;
    if (hadFile && !rename_file(g_PointFile, backup, 1))
    {
        delete_file(temporary);
        return false;
    }
    if (rename_file(temporary, g_PointFile, 1))
    {
        if (hadFile)
            delete_file(backup);
        return true;
    }
    if (hadFile && !rename_file(backup, g_PointFile, 1))
        server_print("[INCOM Spawn Points] Lost the previous spawn point file while saving.");
    delete_file(temporary);
    return false;
}

public AddPoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1) || !id || !is_user_alive(id))
        return PLUGIN_HANDLED;

    if (g_PointCount == MAX_SPAWN_POINTS)
    {
        console_print(id, "[INCOM Spawn Points] Point limit reached (%d).", MAX_SPAWN_POINTS);
        return PLUGIN_HANDLED;
    }

    new Float:origin[3];
    pev(id, pev_origin, origin);
    if (NearPoint(origin) >= 0)
    {
        console_print(id, "[INCOM Spawn Points] A spawn point already exists within %.0f units.", MIN_POINT_DISTANCE);
        return PLUGIN_HANDLED;
    }

    g_Points[g_PointCount][0] = origin[0];
    g_Points[g_PointCount][1] = origin[1];
    g_Points[g_PointCount][2] = origin[2];
    g_PointCount++;
    if (!SavePoints())
    {
        g_PointCount--;
        console_print(id, "[INCOM Spawn Points] Could not save the spawn point.");
        return PLUGIN_HANDLED;
    }
    console_print(id, "[INCOM Spawn Points] Point saved. Points on this map: %d (8 required for the meat mode).", g_PointCount);
    return PLUGIN_HANDLED;
}

public RemovePoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1) || !id || !is_user_alive(id))
        return PLUGIN_HANDLED;

    new Float:origin[3], Float:removed[3];
    pev(id, pev_origin, origin);
    new point = NearPoint(origin, REMOVE_SEARCH_RADIUS);
    if (point < 0)
    {
        console_print(id, "[INCOM Spawn Points] No spawn point within %.0f units.", REMOVE_SEARCH_RADIUS);
        return PLUGIN_HANDLED;
    }

    for (new axis; axis < 3; axis++)
        removed[axis] = g_Points[point][axis];
    new last = --g_PointCount;
    for (new axis; axis < 3; axis++)
        g_Points[point][axis] = g_Points[last][axis];
    if (!SavePoints())
    {
        g_PointCount++;
        for (new axis; axis < 3; axis++)
            g_Points[last][axis] = g_Points[point][axis];
        for (new axis; axis < 3; axis++)
            g_Points[point][axis] = removed[axis];
        console_print(id, "[INCOM Spawn Points] Could not save the updated spawn points.");
        return PLUGIN_HANDLED;
    }
    console_print(id, "[INCOM Spawn Points] Point removed. Points on this map: %d.", g_PointCount);
    return PLUGIN_HANDLED;
}

public ToggleShow(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1))
        return PLUGIN_HANDLED;

    if (g_ShowAdmin)
    {
        StopShow();
        if (id)
            console_print(id, "[INCOM Spawn Points] Spawn point display hidden.");
        return PLUGIN_HANDLED;
    }
    if (!id || !is_user_connected(id))
    {
        console_print(id, "[INCOM Spawn Points] The display is drawn for one in-game admin.");
        return PLUGIN_HANDLED;
    }
    if (!g_PointCount)
    {
        console_print(id, "[INCOM Spawn Points] This map has no spawn points yet.");
        return PLUGIN_HANDLED;
    }

    g_ShowAdmin = id;
    BuildShowRings();
    set_task(0.25, "DrawShowRings", SHOW_TASK, .flags = "b");
    console_print(id, "[INCOM Spawn Points] Display enabled for %d point(s). Call again to hide.", g_PointCount);
    return PLUGIN_HANDLED;
}

StopShow()
{
    remove_task(SHOW_TASK);
    g_ShowAdmin = 0;
    g_ShowCursor = 0;
}

// The exclusion radius lives in the respawn plugin, which loads later, so the
// pointer is resolved lazily here.
ExclusionRadius()
{
    static cvar;
    if (!cvar)
        cvar = get_cvar_pointer("amx_incom_respawn_spawn_distance");
    return cvar ? clamp(get_pcvar_num(cvar), 64, 1024) : DEFAULT_DISTANCE;
}

// Ring endpoints are traced down to the floor so the circles follow the ground.
BuildShowRings()
{
    g_ShowRadius = ExclusionRadius();
    g_ShowRingCount = g_PointCount;
    new trace = create_tr2();
    for (new i; i < g_ShowRingCount; i++)
        for (new j; j < SHOW_SEGMENTS; j++)
        {
            new Float:angle = 360.0 * float(j) / float(SHOW_SEGMENTS);
            new Float:end[3], Float:floor[3], Float:fraction;
            end[0] = g_Points[i][0] + float(g_ShowRadius) * floatcos(angle, degrees);
            end[1] = g_Points[i][1] + float(g_ShowRadius) * floatsin(angle, degrees);
            end[2] = g_Points[i][2] + 16.0;
            floor[0] = end[0];
            floor[1] = end[1];
            floor[2] = g_Points[i][2] - 96.0;
            engfunc(EngFunc_TraceLine, end, floor, IGNORE_MONSTERS, 0, trace);
            get_tr2(trace, TR_flFraction, fraction);
            if (fraction < 1.0 && !get_tr2(trace, TR_StartSolid))
            {
                get_tr2(trace, TR_vecEndPos, g_ShowRings[i][j]);
                g_ShowRings[i][j][2] += 2.0;
            }
            else
            {
                g_ShowRings[i][j] = end;
                g_ShowRings[i][j][2] = g_Points[i][2] + 2.0;
            }
        }
    free_tr2(trace);
}

public DrawShowRings()
{
    if (!g_ShowAdmin || !is_user_connected(g_ShowAdmin))
    {
        StopShow();
        return;
    }
    if (!g_PointCount)
    {
        StopShow();
        return;
    }
    // Rebuild when points were added/removed or the distance cvar changed.
    if (g_ShowRingCount != g_PointCount || g_ShowRadius != ExclusionRadius())
        BuildShowRings();

    // A few points per tick, rotating: many points would flood the admin's
    // datagram (SZ_GetSpace overflow) if drawn all at once.
    new drawn;
    for (new n; n < SHOW_POINTS_PER_TICK && drawn < g_PointCount; n++)
    {
        new i = (g_ShowCursor + n) % g_PointCount;
        // Capture-zone style: floor ring, raised ring and pillars make the
        // point and its exclusion radius visible from any angle.
        for (new j; j < SHOW_SEGMENTS; j++)
        {
            new next = (j + 1) % SHOW_SEGMENTS;
            DrawShowBeam(g_ShowRings[i][j], g_ShowRings[i][next], 0.0, 0.0, SHOW_COLOR);
            DrawShowBeam(g_ShowRings[i][j], g_ShowRings[i][next], SHOW_HEIGHT, SHOW_HEIGHT, SHOW_COLOR);
            if (j % 3 == 0)
                DrawShowBeam(g_ShowRings[i][j], g_ShowRings[i][j], 0.0, SHOW_HEIGHT, SHOW_COLOR);
        }
        // A yellow post marks the exact spawn spot inside the ring.
        new Float:top[3];
        top = g_ShowRings[i][0];
        top[2] += SHOW_POST_HEIGHT;
        DrawShowBeam(g_ShowRings[i][0], top, 0.0, 0.0, POST_COLOR);
        drawn++;
    }
    g_ShowCursor = (g_ShowCursor + SHOW_POINTS_PER_TICK) % g_PointCount;
}

DrawShowBeam(const Float:start[3], const Float:end[3], Float:startHeight, Float:endHeight, const color[])
{
    message_begin(MSG_ONE_UNRELIABLE, SVC_TEMPENTITY, _, g_ShowAdmin);
    write_byte(TE_BEAMPOINTS);
    engfunc(EngFunc_WriteCoord, start[0]);
    engfunc(EngFunc_WriteCoord, start[1]);
    engfunc(EngFunc_WriteCoord, start[2] + startHeight);
    engfunc(EngFunc_WriteCoord, end[0]);
    engfunc(EngFunc_WriteCoord, end[1]);
    engfunc(EngFunc_WriteCoord, end[2] + endHeight);
    write_short(g_ShowBeam);
    write_byte(0);
    write_byte(0);
    write_byte(SHOW_BEAM_LIFE);
    write_byte(SHOW_BEAM_WIDTH);
    write_byte(0);
    write_byte(color[0]);
    write_byte(color[1]);
    write_byte(color[2]);
    write_byte(220);
    write_byte(0);
    message_end();
}

public client_disconnected(id)
{
    if (id == g_ShowAdmin)
        StopShow();
}

NearPoint(const Float:origin[3], Float:radius = MIN_POINT_DISTANCE)
{
    for (new i; i < g_PointCount; i++)
        if (get_distance_f(origin, g_Points[i]) <= radius)
            return i;
    return -1;
}
