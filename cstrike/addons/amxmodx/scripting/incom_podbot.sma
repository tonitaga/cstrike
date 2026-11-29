#include <amxmodx>
#include <fakemeta>
#include <reapi>

// A raw brightness of 5 clears PODBot's strictest darkness cutoff.
const PODBOT_MIN_VISIBLE_LIGHT = 5;

new g_darkPlayers[MAX_PLAYERS];
new g_darkPlayerCount;
new g_darkVisibility;
new Float:g_spawnCeiling;

public plugin_init()
{
    register_plugin("INCOM PODBot Visibility", "1.0", "INCOMSYSTEM");

    if (!cvar_exists("pb_minbotskill"))
        return;

    bind_pcvar_num(create_cvar("incom_podbot_dark_visibility", "1", FCVAR_NONE,
        "Allow PODBot to notice opponents in very dark areas"), g_darkVisibility);

    register_forward(FM_StartFrame, "prepare_bot_visibility");
    register_forward(FM_StartFrame, "restore_player_effects", 1);

    new map[32];
    get_mapname(map, charsmax(map));
    // Match the ground-level waypoint graphs generated for these two arenas.
    if (equal(map, "$2002$"))
        g_spawnCeiling = -150.0;
    else if (equal(map, "$2000$_xmas"))
        g_spawnCeiling = 0.0;
    else
        return;

    RegisterHookChain(RG_CBasePlayer_Spawn, "place_bot_on_connected_spawn", true);
}

public place_bot_on_connected_spawn(id)
{
    if (!is_user_alive(id) || !(pev(id, pev_flags) & FL_FAKECLIENT))
        return HC_CONTINUE;

    new Float:origin[3];
    pev(id, pev_origin, origin);
    if (origin[2] <= g_spawnCeiling + 1.0)
        return HC_CONTINUE;

    new classname[32];
    switch (get_member(id, m_iTeam))
    {
        case TEAM_CT: copy(classname, charsmax(classname), "info_player_start");
        case TEAM_TERRORIST: copy(classname, charsmax(classname), "info_player_deathmatch");
        default: return HC_CONTINUE;
    }

    new trace = create_tr2();
    new spawn, replacement, choices;
    while ((spawn = engfunc(EngFunc_FindEntityByString, spawn, "classname", classname)) > 0)
    {
        pev(spawn, pev_origin, origin);
        if (origin[2] > g_spawnCeiling)
            continue;

        // ReGameDLL raises the player's origin by one unit when using the spot.
        origin[2] += 1.0;
        engfunc(EngFunc_TraceHull, origin, origin, DONT_IGNORE_MONSTERS, HULL_HUMAN, id, trace);
        if (get_tr2(trace, TR_StartSolid) || get_tr2(trace, TR_AllSolid))
            continue;

        if (random_num(1, ++choices) == 1)
            replacement = spawn;
    }
    free_tr2(trace);

    if (!replacement)
        return HC_CONTINUE;

    pev(replacement, pev_origin, origin);
    origin[2] += 1.0;
    engfunc(EngFunc_SetOrigin, id, origin);

    new Float:angles[3];
    pev(replacement, pev_angles, angles);
    set_pev(id, pev_angles, angles);
    set_pev(id, pev_fixangle, 1);

    return HC_CONTINUE;
}

public prepare_bot_visibility()
{
    if (!g_darkVisibility)
        return;

    new players[MAX_PLAYERS], count;
    get_players(players, count, "ah");

    for (new i = 0; i < count; i++)
    {
        new id = players[i];
        new effects = pev(id, pev_effects);
        if ((effects & EF_DIMLIGHT) || pev(id, pev_light_level) >= PODBOT_MIN_VISIBLE_LIGHT)
            continue;

        // PODBot V3B21 can read its own light probe for bots. The flashlight
        // flag bypasses only the darkness test and leaves line of sight intact.
        set_pev(id, pev_effects, effects | EF_DIMLIGHT);
        g_darkPlayers[g_darkPlayerCount++] = id;
    }
}

public restore_player_effects()
{
    // Both hooks run around PODBot's StartFrame, before client snapshots.
    for (new i = 0; i < g_darkPlayerCount; i++)
    {
        new id = g_darkPlayers[i];
        if (pev_valid(id))
            set_pev(id, pev_effects, pev(id, pev_effects) & ~EF_DIMLIGHT);
    }

    g_darkPlayerCount = 0;
}
