#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "INCOM Meat Spawn Points"
#define VERSION "1.0"
#define AUTHOR  "Tonitaga"

#define MAX_SPAWN_POINTS     64
#define MIN_POINT_DISTANCE   48.0
#define REMOVE_SEARCH_RADIUS 120.0

new Float:g_Points[MAX_SPAWN_POINTS][3];
new g_PointCount, g_PointDir[160], g_PointFile[192];

public plugin_natives()
{
    register_library("incom_spawn_points");
    register_native("incom_spawn_count", "NativeSpawnCount");
    register_native("incom_spawn_get", "NativeSpawnGet");
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    register_concmd("amx_spawn_add", "AddPoint", ADMIN_CFG, "- add a meat mode spawn point at your feet");
    register_concmd("amx_spawn_remove", "RemovePoint", ADMIN_CFG, "- remove the nearest meat mode spawn point");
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

NearPoint(const Float:origin[3], Float:radius = MIN_POINT_DISTANCE)
{
    for (new i; i < g_PointCount; i++)
        if (get_distance_f(origin, g_Points[i]) <= radius)
            return i;
    return -1;
}
