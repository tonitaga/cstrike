#if defined _incom_teamdm_layout_included
    #endinput
#endif
#define _incom_teamdm_layout_included

const TEAMDM_POINT_COUNT = 3;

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
