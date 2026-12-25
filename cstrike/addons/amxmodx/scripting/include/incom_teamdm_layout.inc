#if defined _incom_teamdm_layout_included
    #endinput
#endif
#define _incom_teamdm_layout_included

#include <fakemeta>

const TEAMDM_POINT_COUNT = 3;

stock bool:TraceTeamDmPointFloor(Float:origin[3])
{
    new Float:start[3], Float:end[3], Float:fraction, Float:normal[3];
    start = origin;
    end = origin;
    start[2] += 16.0;
    end[2] -= 72.0;

    new trace = create_tr2();
    engfunc(EngFunc_TraceLine, start, end, IGNORE_MONSTERS, 0, trace);
    get_tr2(trace, TR_flFraction, fraction);
    get_tr2(trace, TR_vecPlaneNormal, normal);
    new bool:found = fraction < 1.0 && !get_tr2(trace, TR_StartSolid) && normal[2] >= 0.65;
    if (found)
        get_tr2(trace, TR_vecEndPos, origin);
    free_tr2(trace);
    return found;
}

stock bool:LoadTeamDmLayout(Float:points[TEAMDM_POINT_COUNT][3])
{
    new path[160], map[64], line[224], entry[64], fields[9][16];
    get_localinfo("amxx_configsdir", path, charsmax(path));
    add(path, charsmax(path), "/incom_teamdm_points.ini");
    new file = fopen(path, "rt");
    if (!file)
        return false;

    get_mapname(map, charsmax(map));
    new bool:found;
    while (fgets(file, line, charsmax(line)))
    {
        trim(line);
        if (!line[0] || line[0] == ';')
            continue;

        if (parse(line, entry, charsmax(entry),
            fields[0], 15, fields[1], 15, fields[2], 15,
            fields[3], 15, fields[4], 15, fields[5], 15,
            fields[6], 15, fields[7], 15, fields[8], 15) != 10 || !equali(entry, map))
            continue;

        for (new i; i < TEAMDM_POINT_COUNT; i++)
            for (new axis; axis < 3; axis++)
                points[i][axis] = str_to_float(fields[i * 3 + axis]);
        found = true;
        break;
    }
    fclose(file);
    return found;
}

// Per-map capture points saved by amx_point_add: one "x y z" line per point,
// up to TEAMDM_POINT_COUNT points. The second point also hosts the neutral flag.
stock bool:LoadTeamDmCapturePoints(Float:points[TEAMDM_POINT_COUNT][3], &count)
{
    new configs[140], path[224], map[64], line[128], x[16], y[16], z[16];
    get_localinfo("amxx_configsdir", configs, charsmax(configs));
    get_mapname(map, charsmax(map));
    formatex(path, charsmax(path), "%s/incom_teamdm_points/%s.ini", configs, map);
    new file = fopen(path, "rt");
    if (!file)
        return false;

    count = 0;
    while (fgets(file, line, charsmax(line)) && count < TEAMDM_POINT_COUNT)
    {
        trim(line);
        if (!line[0] || line[0] == ';')
            continue;
        if (parse(line, x, charsmax(x), y, charsmax(y), z, charsmax(z)) != 3)
            continue;
        points[count][0] = str_to_float(x);
        points[count][1] = str_to_float(y);
        points[count][2] = str_to_float(z);
        if (TraceTeamDmPointFloor(points[count]))
            count++;
    }
    fclose(file);
    return count > 0;
}
