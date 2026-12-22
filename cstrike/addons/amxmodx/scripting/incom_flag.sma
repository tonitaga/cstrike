#include <amxmodx>
#include <engine>
#include <fakemeta>
#include <reapi>
#include <incom_tokens>
#include <incom_teamdm_shooting>
#include <incom_teamdm_layout>
#include <incom_newyear_gifts>

new const FLAG_MODEL[] = "models/incom/teamdm_flag_72.mdl";
new const FLAG_SPAWN_SOUND[] = "buttons/bell1.wav";
new const FLAG_CAPTURE_SOUND[] = "plats/elevbell1.wav";
new const DEPOT_SPRITE[] = "sprites/laserbeam.spr";
new const SPAWN_CLASS[][] = {"", "info_player_deathmatch", "info_player_start"};
new const TEAM_NAME[][] = {"", "Террористы", "Спецназ"};
const DEPOT_SEGMENTS = 16;
const CENTER_SEGMENTS = 24;
const Float:CENTER_RING_RADIUS = 54.0;
const Float:CENTER_RING_PULSE_SECONDS = 3.0;
// Delivery zones use the same team colors as the capture point rings.
new const DEPOT_BORDER[3][3] = {{155, 195, 235}, {255, 65, 65}, {60, 170, 255}};
new const DEPOT_WALL[3][3] = {{35, 75, 145}, {145, 35, 35}, {35, 75, 145}};
new const Float:FLAG_BASE_OFFSET = 13.71;

new g_Respawn, g_Duration, g_PickupDuration, g_Reward, g_MinPlayers;
new g_DepotRadius, g_DepotDiameter, g_DepotHeight, g_RespawnDelay, g_ReturnDelay, g_CarrierColor, g_EffectChance, g_EffectDuration;
new g_Flag, g_Carrier, g_CarrierTeam, g_Glow, g_ScoreHud, g_CarrierHud;
new g_PendingEffects[MAX_PLAYERS + 1], g_PendingTeam[MAX_PLAYERS + 1];
new g_Score[3];
new Float:g_Depot[3][3], Float:g_Center[3];
new Float:g_HoldStarted, Float:g_NextHud, Float:g_PickupStarted[MAX_PLAYERS + 1];
new Float:g_FlagReady, Float:g_ReturnAt, Float:g_RingRadius;
new Float:g_Ring[3][DEPOT_SEGMENTS][3];
new Float:g_CenterRing[CENTER_SEGMENTS][3], Float:g_NextCenterRing;
new g_CarrierRgb[3];
new bool:g_MapReady, bool:g_CenterReady;
new Float:g_NextCenterCheck;
new Float:g_PausedAt;

public plugin_precache()
{
    precache_model(FLAG_MODEL);
    precache_sound(FLAG_SPAWN_SOUND);
    precache_sound(FLAG_CAPTURE_SOUND);
    g_Glow = precache_model(DEPOT_SPRITE);
}

public plugin_init()
{
    register_plugin("Захват флага", "1.0", "Tonitaga");
    g_Duration = register_cvar("incom_flag_hold_seconds", "2.5");
    g_PickupDuration = register_cvar("incom_flag_pickup_seconds", "0.5");
    g_Reward = register_cvar("incom_flag_team_tokens", "25");
    g_MinPlayers = register_cvar("incom_flag_min_players", "2");
    g_DepotRadius = register_cvar("incom_flag_depot_radius", "75");
    g_DepotDiameter = register_cvar("incom_flag_depot_diameter", "0");
    g_DepotHeight = register_cvar("incom_flag_depot_height", "8");
    g_RespawnDelay = register_cvar("incom_flag_respawn_seconds", "15");
    g_ReturnDelay = register_cvar("incom_flag_return_seconds", "3");
    g_EffectChance = register_cvar("incom_flag_effect_chance", "10");
    g_CarrierColor = register_cvar("incom_flag_carrier_color", "220 85 255");
    g_ScoreHud = CreateHudSyncObj();
    g_CarrierHud = CreateHudSyncObj();
    RegisterHookChain(RG_CBasePlayer_Spawn, "OnPlayerSpawn", true);
    RegisterHookChain(RG_CBasePlayer_Killed, "OnPlayerKilled", true);
    register_forward(FM_AddToFullPack, "OnFlagPlayerPack", true);
    register_forward(FM_CmdStart, "OnCarrierCommand");
}

public plugin_cfg()
{
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_flag.cfg^"");
    server_exec();
    g_EffectDuration = get_cvar_pointer("incom_newyear_gifts_effect_duration");
    g_Respawn = get_cvar_pointer("amx_incom_respawn_enable");
    if (g_Respawn && FindDepot(1) && FindDepot(2))
    {
        g_MapReady = true;
        set_task(0.1, "UpdateFlag", .flags = "b");
    }
}

bool:FindDepot(team)
{
    new ent, count, Float:average[3], Float:point[3], Float:distance, Float:best = 99999.0;
    while ((ent = find_ent_by_class(ent, SPAWN_CLASS[team])))
    {
        entity_get_vector(ent, EV_VEC_origin, point);
        for (new axis; axis < 3; axis++)
            average[axis] += point[axis];
        count++;
    }
    if (!count)
        return false;
    for (new axis; axis < 3; axis++)
        average[axis] /= float(count);
    while ((ent = find_ent_by_class(ent, SPAWN_CLASS[team])))
    {
        entity_get_vector(ent, EV_VEC_origin, point);
        distance = get_distance_f(point, average);
        if (distance < best)
        {
            best = distance;
            CopyFlagPoint(point, g_Depot[team]);
        }
    }
    return true;
}

CopyFlagPoint(const Float:source[3], Float:destination[3])
{
    for (new axis; axis < 3; axis++)
        destination[axis] = source[axis];
}

bool:FindCenter()
{
    new Float:points[TEAMDM_POINT_COUNT][3], count;
    if (LoadTeamDmCapturePoints(points, count) && count >= 2)
    {
        // The second configured capture point doubles as the flag center.
        CopyFlagPoint(points[1], g_Center);
        g_Center[2] += FLAG_BASE_OFFSET;
        return true;
    }

    new Float:layout[TEAMDM_POINT_COUNT][3];
    if (LoadTeamDmLayout(layout))
    {
        CopyFlagPoint(layout[1], g_Center);
        g_Center[2] += FLAG_BASE_OFFSET;
        return true;
    }

    new Float:mid[3], Float:start[3], Float:end[3], Float:point[3], Float:normal[3], Float:fraction;
    new trace = create_tr2();
    for (new axis; axis < 3; axis++)
        mid[axis] = (g_Depot[1][axis] + g_Depot[2][axis]) * 0.5;

    // Sample open ground near the midpoint between the original team spawns.
    for (new radius; radius <= 8; radius++)
        for (new x = -radius; x <= radius; x++)
            for (new y = -radius; y <= radius; y++)
            {
                if (max(abs(x), abs(y)) != radius)
                    continue;
                start[0] = end[0] = mid[0] + float(x * 48);
                start[1] = end[1] = mid[1] + float(y * 48);
                start[2] = mid[2] + 52.0;
                end[2] = mid[2] - 192.0;
                engfunc(EngFunc_TraceLine, start, end, IGNORE_MONSTERS, 0, trace);
                get_tr2(trace, TR_flFraction, fraction);
                get_tr2(trace, TR_vecPlaneNormal, normal);
                if (fraction >= 1.0 || normal[2] < 0.7 || get_tr2(trace, TR_StartSolid))
                    continue;
                get_tr2(trace, TR_vecEndPos, point);
                point[2] += 38.0;
                engfunc(EngFunc_TraceHull, point, point, IGNORE_MONSTERS, HULL_HUMAN, 0, trace);
                if (get_tr2(trace, TR_StartSolid) || get_tr2(trace, TR_AllSolid))
                    continue;
                point[2] += FLAG_BASE_OFFSET - 38.0;
                CopyFlagPoint(point, g_Center);
                free_tr2(trace);
                return true;
            }
    free_tr2(trace);
    return false;
}

bool:IsParticipant(id)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id) || get_member(id, m_iJoiningState) != JOINED)
        return false;
    new team = get_user_team(id);
    return team == 1 || team == 2;
}

bool:CanPlay()
{
    new teams[3];
    for (new id = 1; id <= MaxClients; id++)
        if (IsParticipant(id))
            teams[get_user_team(id)]++;
    return teams[1] > 0 && teams[2] > 0
        && teams[1] + teams[2] >= clamp(get_pcvar_num(g_MinPlayers), 1, MaxClients);
}

public UpdateFlag()
{
    new goal = incom_teamdm_flag_goal();
    if (!g_MapReady || !get_pcvar_num(g_Respawn) || !goal)
    {
        ClearCarrier();
        RemoveFlag();
        g_CenterReady = false;
        g_NextCenterCheck = 0.0;
        g_PausedAt = 0.0;
        return;
    }
    new Float:now = get_gametime();
    if (!CanPlay())
    {
        if (!g_PausedAt)
        {
            g_PausedAt = now;
            ClearCarrier();
            RemoveFlag();
            g_NextHud = 0.0;
        }
        if (now >= g_NextHud)
        {
            g_NextHud = now + 0.5;
            ShowFlagScore(goal, true);
        }
        return;
    }
    if (g_PausedAt)
    {
        g_FlagReady = now + floatmax(0.0, g_FlagReady - g_PausedAt);
        g_PausedAt = 0.0;
        g_NextHud = 0.0;
    }
    if (!g_CenterReady)
    {
        if (now < g_NextCenterCheck)
            return;
        new bool:firstCheck = g_NextCenterCheck == 0.0;
        g_NextCenterCheck = now + 2.0;
        g_CenterReady = FindCenter();
        if (!g_CenterReady)
        {
            if (firstCheck)
                log_amx("No safe flag origin near the team spawn midpoint.");
            return;
        }
        BuildCenterRing();
    }
    new bool:refresh = now >= g_NextHud;
    if (refresh)
    {
        g_NextHud = now + 0.5;
        ShowFlagScore(goal, false);
        // Both delivery zones stay visible to everyone for the whole mode.
        DrawDepots();
    }
    if (now >= g_NextCenterRing)
    {
        g_NextCenterRing = now + 0.2;
        DrawCenterRing(now);
    }
    if (now < g_FlagReady)
        return;
    if (!g_Flag || !is_valid_ent(g_Flag))
    {
        g_Flag = create_entity("info_target");
        if (!g_Flag || !is_valid_ent(g_Flag))
            return;
        entity_set_string(g_Flag, EV_SZ_classname, "incom_neutral_flag");
        entity_set_model(g_Flag, FLAG_MODEL);
        entity_set_int(g_Flag, EV_INT_solid, SOLID_NOT);
        entity_set_int(g_Flag, EV_INT_movetype, MOVETYPE_NONE);
        PlaceStandingFlag(g_Center);
        AnnounceFlagSpawn();
    }
    else if (g_ReturnAt > 0.0 && now >= g_ReturnAt)
        ReturnFlagToCenter();

    if (!g_Carrier)
        FindCarrier(now, refresh);
    else if (!IsParticipant(g_Carrier) || get_user_team(g_Carrier) != g_CarrierTeam)
        ScheduleFlagSpawn(g_ReturnDelay);
    else if (!is_user_alive(g_Carrier))
        DropFlag(g_Carrier);
    else
        UpdateCarrier(now, refresh);
}

public incom_teamdm_match_reset()
{
    ClearCarrier();
    RemoveFlag();
    g_FlagReady = 0.0;
    g_Score[1] = g_Score[2] = 0;
}

ShowFlagScore(goal, bool:paused)
{
    set_hudmessage(247, 215, 150, -1.0, INCOM_MODE_HUD_Y, 0, 0.0, 0.6, 0.0, 0.0, -1);
    for (new id = 1; id <= MaxClients; id++)
        if (IsParticipant(id))
            ShowSyncHudMsg(id, g_ScoreHud, "Захват флага  |  Т %d : %d КТ  |  Цель %d%s",
                g_Score[1], g_Score[2], goal, paused ? "^nОжидание соперников" : "");
}

FindCarrier(Float:now, bool:refresh)
{
    new Float:flag[3], Float:remaining;
    new Float:duration = floatclamp(get_pcvar_float(g_PickupDuration), 0.1, 60.0);
    new trace = create_tr2();
    entity_get_vector(g_Flag, EV_VEC_origin, flag);
    flag[2] += 26.0 - FLAG_BASE_OFFSET;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!CanReachFlag(id, flag, trace))
        {
            StopFlagHold(id, g_PickupStarted[id]);
            continue;
        }
        if (!(entity_get_int(id, EV_INT_button) & IN_USE))
            StopFlagHold(id, g_PickupStarted[id]);
        else if (!g_PickupStarted[id])
            StartFlagHold(id, now, duration, g_PickupStarted[id]);
        remaining = g_PickupStarted[id] ? duration - (now - g_PickupStarted[id]) : duration;
        if (remaining <= 0.0)
        {
            ResetPickup();
            g_ReturnAt = 0.0;
            g_Carrier = id;
            g_CarrierTeam = get_user_team(id);
            entity_set_int(g_Flag, EV_INT_effects, EF_NODRAW);
            ReadCarrierColor();
            client_print_color(id, print_team_default, "^4[Флаг]^1 Отнеси флаг на свой спавн.");
            break;
        }
        if (refresh && !g_PickupStarted[id])
        {
            set_hudmessage(255, 222, 150, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 0.6, 0.0, 0.0, -1);
            if (g_ReturnAt > 0.0)
                ShowSyncHudMsg(id, g_CarrierHud, "Удерживай E, чтобы перехватить флаг (%.1f с)", g_ReturnAt - now);
            else
                ShowSyncHudMsg(id, g_CarrierHud, "Удерживай E, чтобы подобрать флаг");
        }
    }
    free_tr2(trace);
}

bool:CanReachFlag(id, const Float:flag[3], trace)
{
    new Float:point[3], Float:fraction;
    if (!is_user_alive(id) || !IsParticipant(id))
        return false;
    entity_get_vector(id, EV_VEC_origin, point);
    if (get_distance_f(point, flag) > 60.0)
        return false;
    engfunc(EngFunc_TraceLine, point, flag, IGNORE_MONSTERS, id, trace);
    get_tr2(trace, TR_flFraction, fraction);
    return fraction >= 1.0;
}

Float:DepotRadius()
{
    new Float:diameter = get_pcvar_float(g_DepotDiameter);
    // Keep existing map configs working when they only specify the old radius.
    new Float:radius = diameter > 0.0 ? diameter * 0.5 : get_pcvar_float(g_DepotRadius);
    return floatclamp(radius, 8.0, 512.0);
}

bool:IsInDepot(const Float:point[3], team, Float:radius)
{
    new Float:x = point[0] - g_Depot[team][0], Float:y = point[1] - g_Depot[team][1];
    return x*x + y*y <= radius*radius && floatabs(point[2] - g_Depot[team][2]) <= 64.0;
}

BuildCenterRing()
{
    new Float:start[3], Float:end[3], Float:fraction;
    new Float:floor = g_Center[2] - FLAG_BASE_OFFSET;
    new trace = create_tr2();

    for (new i; i < CENTER_SEGMENTS; i++)
    {
        new Float:angle = 360.0 * float(i) / float(CENTER_SEGMENTS);
        g_CenterRing[i][0] = g_Center[0];
        g_CenterRing[i][1] = g_Center[1];
        g_CenterRing[i][2] = floor + 2.0;
        for (new step = 4; step > 0; step--)
        {
            // Pull segments onto the floor when a wide ring would overhang a ledge.
            new Float:reach = CENTER_RING_RADIUS * float(step) / 4.0;
            start[0] = end[0] = g_Center[0] + reach * floatcos(angle, degrees);
            start[1] = end[1] = g_Center[1] + reach * floatsin(angle, degrees);
            start[2] = floor + 24.0;
            end[2] = floor - 16.0;
            engfunc(EngFunc_TraceLine, start, end, IGNORE_MONSTERS, 0, trace);
            get_tr2(trace, TR_flFraction, fraction);
            if (fraction < 1.0 && !get_tr2(trace, TR_StartSolid))
            {
                get_tr2(trace, TR_vecEndPos, g_CenterRing[i]);
                g_CenterRing[i][2] += 2.0;
                break;
            }
        }
    }

    free_tr2(trace);
}

DrawCenterRing(Float:now)
{
    new Float:remaining = g_FlagReady - now;
    new brightness = 190, width = 16;
    if (remaining > 0.0 && remaining <= CENTER_RING_PULSE_SECONDS)
    {
        new Float:pulse = (1.0 + floatcos(remaining * 360.0, degrees)) * 0.5;
        brightness = 105 + floatround(pulse * 150.0);
        width = 13 + floatround(pulse * 10.0);
    }

    for (new i; i < CENTER_SEGMENTS; i += 2)
        DrawZoneBeam(g_CenterRing[i], g_CenterRing[i + 1], 0.0, 0.0, 0, true, brightness, width, 4);
}

BuildDepotRings(Float:radius)
{
    new Float:start[3], Float:end[3], Float:fraction, Float:angle;
    new trace = create_tr2();
    for (new team = 1; team <= 2; team++)
    {
        for (new i; i < DEPOT_SEGMENTS; i++)
        {
            angle = 360.0 * float(i) / float(DEPOT_SEGMENTS);
            start[0] = end[0] = g_Depot[team][0] + radius * floatcos(angle, degrees);
            start[1] = end[1] = g_Depot[team][1] + radius * floatsin(angle, degrees);
            start[2] = g_Depot[team][2] + 8.0;
            end[2] = g_Depot[team][2] - 96.0;
            engfunc(EngFunc_TraceLine, start, end, IGNORE_MONSTERS, 0, trace);
            get_tr2(trace, TR_flFraction, fraction);
            get_tr2(trace, TR_vecEndPos, g_Ring[team][i]);
            g_Ring[team][i][2] = (fraction < 1.0 && !get_tr2(trace, TR_StartSolid))
                ? g_Ring[team][i][2] + 2.0 : g_Depot[team][2] - 34.0;
        }
    }
    free_tr2(trace);
    g_RingRadius = radius;
}

DrawDepots()
{
    new Float:radius = DepotRadius();
    if (radius != g_RingRadius)
        BuildDepotRings(radius);
    DrawDepotCylinder(1, radius);
    DrawDepotCylinder(2, radius);
}

DrawDepotCylinder(team, Float:radius)
{
    if (radius != g_RingRadius)
        BuildDepotRings(radius);

    new Float:height = floatclamp(get_pcvar_float(g_DepotHeight), 1.0, 128.0);
    for (new i; i < DEPOT_SEGMENTS; i++)
    {
        new next = (i + 1) % DEPOT_SEGMENTS;
        DrawZoneBeam(g_Ring[team][i], g_Ring[team][next], 0.0, 0.0, team, true, 175);
        DrawZoneBeam(g_Ring[team][i], g_Ring[team][next], height, height, team, true, 145);
        if (i % 2 == 0)
            DrawZoneBeam(g_Ring[team][i], g_Ring[team][i], 0.0, height, team, false, 190);
    }
}

DrawZoneBeam(const Float:start[3], const Float:end[3], Float:startHeight, Float:endHeight, team, bool:border, brightness, width = 16, life = 6)
{
    // Broadcast through the PVS so every nearby player sees the zone at once.
    new Float:visibilityOrigin[3];
    for (new axis; axis < 3; axis++)
        visibilityOrigin[axis] = team ? g_Depot[team][axis] : g_Center[axis];
    visibilityOrigin[2] += 36.0;
    engfunc(EngFunc_MessageBegin, MSG_PVS, SVC_TEMPENTITY, visibilityOrigin, 0);
    write_byte(TE_BEAMPOINTS);
    engfunc(EngFunc_WriteCoord, start[0]);
    engfunc(EngFunc_WriteCoord, start[1]);
    engfunc(EngFunc_WriteCoord, start[2] + startHeight);
    engfunc(EngFunc_WriteCoord, end[0]);
    engfunc(EngFunc_WriteCoord, end[1]);
    engfunc(EngFunc_WriteCoord, end[2] + endHeight);
    write_short(g_Glow);
    write_byte(0);
    write_byte(0);
    write_byte(life);
    write_byte(width);
    write_byte(0);
    for (new channel; channel < 3; channel++)
        write_byte(team ? (border ? DEPOT_BORDER[team][channel] : DEPOT_WALL[team][channel]) : 255);
    write_byte(brightness);
    write_byte(0);
    message_end();
}

StartFlagHold(id, Float:now, Float:duration, &Float:started)
{
    started = now;
    ClearSyncHud(id, g_CarrierHud);
    new seconds = floatround(duration, floatround_ceil);
    rg_send_bartime2(id, seconds, 100.0 * (float(seconds) - duration) / float(seconds), false);
}

StopFlagHold(id, &Float:started)
{
    if (!started)
        return;
    started = 0.0;
    if (is_user_connected(id))
        rg_send_bartime(id, 0, false);
}

UpdateCarrier(Float:now, bool:refresh)
{
    new id = g_Carrier, team = g_CarrierTeam, Float:point[3];
    new Float:radius = DepotRadius(), Float:duration = floatclamp(get_pcvar_float(g_Duration), 0.1, 60.0);
    entity_get_vector(id, EV_VEC_origin, point);
    new bool:inDepot = IsInDepot(point, team, radius);

    if (!inDepot || !(entity_get_int(id, EV_INT_button) & IN_USE))
        StopFlagHold(id, g_HoldStarted);
    else if (!g_HoldStarted)
        StartFlagHold(id, now, duration, g_HoldStarted);
    else if (now - g_HoldStarted >= duration)
    {
        DeliverFlag();
        return;
    }
    if (!refresh || g_HoldStarted)
        return;
    set_hudmessage(255, 222, 150, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 0.6, 0.0, 0.0, -1);
    if (!inDepot)
        ShowSyncHudMsg(id, g_CarrierHud, "Отнеси флаг в зону на своём спавне");
    else
        ShowSyncHudMsg(id, g_CarrierHud, "Удерживай E, чтобы доставить флаг");
}

ReadCarrierColor()
{
    new rgb[32], red[8], green[8], blue[8];
    get_pcvar_string(g_CarrierColor, rgb, charsmax(rgb));
    if (parse(rgb, red, charsmax(red), green, charsmax(green), blue, charsmax(blue)) == 3)
    {
        g_CarrierRgb[0] = clamp(str_to_num(red), 0, 255);
        g_CarrierRgb[1] = clamp(str_to_num(green), 0, 255);
        g_CarrierRgb[2] = clamp(str_to_num(blue), 0, 255);
    }
    else
    {
        g_CarrierRgb[0] = 220;
        g_CarrierRgb[1] = 85;
        g_CarrierRgb[2] = 255;
    }
}

public OnFlagPlayerPack(es, e, ent, host, hostFlags, player, pSet)
{
    if (!player || !g_Carrier || ent != g_Carrier || !get_orig_retval()
        || get_es(es, ES_RenderFx) != kRenderFxNone)
        return FMRES_IGNORED;

    // Apply the shell only to the client snapshot so spawn protection keeps its own render state.
    set_es(es, ES_RenderFx, kRenderFxGlowShell);
    set_es(es, ES_RenderColor, g_CarrierRgb);
    set_es(es, ES_RenderAmt, 25);
    return FMRES_IGNORED;
}

DeliverFlag()
{
    new carrier = g_Carrier, team = g_CarrierTeam, name[MAX_NAME_LENGTH];
    new amount = max(0, get_pcvar_num(g_Reward));
    if (!CanPlay())
        return;
    g_Score[team]++;
    incom_teamdm_objective_score(g_Score[1], g_Score[2]);
    incom_teamdm_record_objective(carrier);
    get_user_name(carrier, name, charsmax(name));
    ScheduleFlagSpawn(g_RespawnDelay);
    new bool:awardEffect = random_num(0, 9999) < floatround(
        floatclamp(get_pcvar_float(g_EffectChance), 0.0, 100.0) * 100.0);
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsParticipant(id))
            continue;
        // The match announcer owns the airwaves: the jingle is skipped.
        if (!incom_announcer_busy())
            client_cmd(id, "spk ^"%s^"", FLAG_CAPTURE_SOUND);
        if (get_user_team(id) != team)
            continue;
        if (amount)
        {
            new credited = incom_tokens_credit(id, amount);
            if (credited > 0)
                client_print_color(id, print_team_default, "^4[Флаг]^1 За доставку: ^3+%d жет.^1", credited);
        }
        if (awardEffect)
        {
            if (g_PendingTeam[id] != team)
                g_PendingEffects[id] = 0;
            g_PendingTeam[id] = team;
            g_PendingEffects[id]++;
            if (is_user_alive(id))
                ApplyPendingFlagEffects(id);
        }
    }
    client_print_color(0, print_team_default, "^4[Флаг]^1 ^3%s^1 доставил флаг за команду «%s». Счёт %d:%d.",
        name, TEAM_NAME[team], g_Score[1], g_Score[2]);
    if (g_Score[team] >= incom_teamdm_flag_goal())
        incom_teamdm_flag_win(team, g_Score[1], g_Score[2]);
}

public OnPlayerKilled(id, attacker, gibType)
{
    StopFlagHold(id, g_PickupStarted[id]);
    if (id == g_Carrier)
        DropFlag(id);
}

public OnCarrierCommand(id, command, seed)
{
    if (!(get_uc(command, UC_Buttons) & IN_USE))
    {
        StopFlagHold(id, g_PickupStarted[id]);
        if (id == g_Carrier)
            StopFlagHold(id, g_HoldStarted);
    }
}

public client_disconnected(id)
{
    g_PickupStarted[id] = 0.0;
    g_PendingEffects[id] = 0;
    if (id == g_Carrier)
        ScheduleFlagSpawn(g_ReturnDelay);
}

public OnPlayerSpawn(id)
{
    if (g_PendingEffects[id] && is_user_alive(id))
        ApplyPendingFlagEffects(id);
}

ApplyPendingFlagEffects(id)
{
    new count = g_PendingEffects[id];
    g_PendingEffects[id] = 0;
    if (get_user_team(id) != g_PendingTeam[id] || !g_Respawn || !get_pcvar_num(g_Respawn))
        return;

    new duration = g_EffectDuration ? get_pcvar_num(g_EffectDuration) : 20;
    for (new i; i < count; i++)
        incom_newyear_gift_effect_random(id, duration);
}

AnnounceFlagSpawn()
{
    // Director HUD stack: transient notice, must not steal a regular HUD
    // channel from the permanent blocks (score HUD, gift HUD, AES informer).
    set_dhudmessage(255, 222, 150, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 2.5, 0.0, 0.0);
    for (new id = 1; id <= MaxClients; id++)
        if (IsParticipant(id))
        {
            // The match announcer owns the airwaves: the jingle is skipped.
            if (!incom_announcer_busy())
                client_cmd(id, "spk ^"%s^"", FLAG_SPAWN_SOUND);
            show_dhudmessage(id, "Флаг появился в центре карты");
        }
}

ScheduleFlagSpawn(delayCvar)
{
    ClearCarrier();
    RemoveFlag();
    g_FlagReady = get_gametime() + floatmax(0.0, get_pcvar_float(delayCvar));
}

DropFlag(id)
{
    new Float:delay = get_pcvar_float(g_ReturnDelay);
    if (!g_Flag || !is_valid_ent(g_Flag))
    {
        ScheduleFlagSpawn(g_ReturnDelay);
        return;
    }

    ClearCarrier();
    if (delay <= 0.0)
    {
        ReturnFlagToCenter();
        return;
    }

    new Float:start[3], Float:ground[3], Float:fraction, Float:normal[3];
    entity_get_vector(id, EV_VEC_origin, start);
    CopyFlagPoint(start, ground);
    ground[2] -= 256.0;

    new trace = create_tr2();
    engfunc(EngFunc_TraceLine, start, ground, IGNORE_MONSTERS, id, trace);
    get_tr2(trace, TR_flFraction, fraction);
    get_tr2(trace, TR_vecPlaneNormal, normal);
    get_tr2(trace, TR_vecEndPos, ground);
    new bool:safeGround = fraction < 1.0 && normal[2] >= 0.7 && !get_tr2(trace, TR_StartSolid);
    free_tr2(trace);

    if (!safeGround)
    {
        ReturnFlagToCenter();
        return;
    }

    ground[2] += FLAG_BASE_OFFSET;
    PlaceStandingFlag(ground);
    g_ReturnAt = get_gametime() + delay;
}

ReturnFlagToCenter()
{
    g_ReturnAt = 0.0;
    ResetPickup();
    PlaceStandingFlag(g_Center);
    AnnounceFlagSpawn();
}

RemoveFlag()
{
    g_ReturnAt = 0.0;
    if (g_Flag && is_valid_ent(g_Flag))
        remove_entity(g_Flag);
    g_Flag = 0;
}

PlaceStandingFlag(const Float:point[3])
{
    // The model's idle_sideways sequence points the pole along positive Y.
    static const Float:angles[3] = {0.0, 0.0, 90.0};
    entity_set_int(g_Flag, EV_INT_effects, 0);
    entity_set_origin(g_Flag, point);
    entity_set_vector(g_Flag, EV_VEC_angles, angles);
}

ResetPickup()
{
    for (new id = 1; id <= MaxClients; id++)
    {
        if (g_PickupStarted[id] && is_user_connected(id))
            ClearSyncHud(id, g_CarrierHud);
        StopFlagHold(id, g_PickupStarted[id]);
    }
}

ClearCarrier()
{
    if (g_Carrier && is_user_connected(g_Carrier))
        ClearSyncHud(g_Carrier, g_CarrierHud);
    if (g_Carrier)
        StopFlagHold(g_Carrier, g_HoldStarted);
    g_Carrier = g_CarrierTeam = 0;
    ResetPickup();
}
