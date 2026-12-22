#include <amxmodx>
#include <amxmisc>
#include <engine>
#include <fakemeta>
#include <reapi>
#include <incom_teamdm_shooting>
#include <incom_teamdm_layout>

const SEGMENTS = 12;
const Float:TICK = 0.2;
new const POINT_LETTERS[] = "ABC";
new const POINT_LABELS[][] =
{
    "sprites/incom/teamdm/point_a.spr",
    "sprites/incom/teamdm/point_b.spr",
    "sprites/incom/teamdm/point_c.spr"
};
new const CAPTURE_SOUND[] = "buttons/button9.wav";
new const LOST_SOUND[] = "buttons/blip2.wav";
new const TEAM_COLORS[3][3] = {{240, 216, 118}, {255, 65, 65}, {60, 170, 255}};

#define MAX_CAPTURE_POINTS 3
#define MIN_POINT_DISTANCE 200.0
#define REMOVE_SEARCH_RADIUS 120.0

new g_CaptureTime, g_CaptureAward, g_PlayerAward, g_PassiveInterval, g_PassiveAward;
new g_Radius, g_Height, g_SplitPlayers;
new g_Beam, g_Hud, g_RenderPoint, g_ActiveGoal;
new g_LabelEntities[TEAMDM_POINT_COUNT];
new Float:g_FlashUntil[TEAMDM_POINT_COUNT];
new g_Score[3], g_Owner[TEAMDM_POINT_COUNT], g_Attacker[TEAMDM_POINT_COUNT];
// g_Point keeps every configured point, g_Active holds the ones played this match.
new g_PointCount, g_ActiveCount;
new Float:g_Point[TEAMDM_POINT_COUNT][3], Float:g_Active[TEAMDM_POINT_COUNT][3];
new Float:g_Ring[TEAMDM_POINT_COUNT][SEGMENTS][3];
new Float:g_Progress[TEAMDM_POINT_COUNT], Float:g_NextPassive[TEAMDM_POINT_COUNT];
new Float:g_NextPlayerAward[TEAMDM_POINT_COUNT][MAX_PLAYERS + 1];
new Float:g_NextHud, Float:g_LastTick, Float:g_RingRadius, Float:g_NextReload;
new Float:g_PausedAt;
new g_PointDir[160], g_PointFile[224];

public plugin_precache()
{
    g_Beam = precache_model("sprites/laserbeam.spr");
    for (new i; i < TEAMDM_POINT_COUNT; i++)
        precache_model(POINT_LABELS[i]);
    precache_sound(CAPTURE_SOUND);
    precache_sound(LOST_SOUND);
}

public plugin_init()
{
    register_plugin("TeamDM Control Points", "1.1", "Tonitaga");
    g_CaptureTime = register_cvar("incom_points_capture_seconds", "1");
    g_CaptureAward = register_cvar("incom_points_capture_score", "1");
    g_PassiveAward = register_cvar("incom_points_passive_score", "1");
    g_PassiveInterval = register_cvar("incom_points_passive_seconds", "10");
    g_PlayerAward = register_cvar("incom_points_player_score", "2");
    g_Radius = register_cvar("incom_points_radius", "72");
    g_Height = register_cvar("incom_points_height", "8");
    g_SplitPlayers = register_cvar("incom_points_split_players", "4");
    g_Hud = CreateHudSyncObj();
    register_concmd("amx_point_add", "AddPoint", ADMIN_CFG, "- add a capture point at your feet (max 3)");
    register_concmd("amx_point_remove", "RemovePoint", ADMIN_CFG, "- remove the nearest capture point");
}

public plugin_cfg()
{
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_teamdm_points.cfg^"");
    server_exec();
    LoadCapturePoints();
    set_task(TICK, "UpdatePoints", .flags = "b");
}

LoadCapturePoints()
{
    BuildPaths();
    new Float:points[TEAMDM_POINT_COUNT][3], count;
    LoadTeamDmCapturePoints(points, count);
    if (count < 2 && LoadTeamDmLayout(points))
        count = TEAMDM_POINT_COUNT;

    g_PointCount = count;
    for (new i; i < count; i++)
        g_Point[i] = points[i];
}

BuildPaths()
{
    new configs[140];
    get_localinfo("amxx_configsdir", configs, charsmax(configs));
    formatex(g_PointDir, charsmax(g_PointDir), "%s/incom_teamdm_points", configs);
    new map[64];
    get_mapname(map, charsmax(map));
    formatex(g_PointFile, charsmax(g_PointFile), "%s/%s.ini", g_PointDir, map);
}

public UpdatePoints()
{
    new goal = incom_teamdm_points_goal();
    if (!goal)
    {
        if (g_ActiveGoal)
            ResetPoints();
        return;
    }

    new Float:now = get_gametime();
    if (!g_ActiveGoal)
    {
        if (now < g_NextReload)
            return;
        g_NextReload = now + 2.0;
        LoadCapturePoints();
        if (g_PointCount < 2)
            return;

        g_ActiveGoal = goal;
        g_LastTick = now;
        SelectActivePoints();
        CreatePointLabels();
    }

    new Float:elapsed = floatclamp(now - g_LastTick, 0.0, TICK * 2.0);
    g_LastTick = now;
    new Float:radius = floatclamp(get_pcvar_float(g_Radius), 16.0, 256.0);
    if (radius != g_RingRadius)
        BuildRings(radius);
    new teams[3];
    new standing[TEAMDM_POINT_COUNT][3], occupants[TEAMDM_POINT_COUNT][3];
    CountOccupants(standing, occupants, teams, radius);
    new Float:captureTime = floatmax(0.1, get_pcvar_float(g_CaptureTime));
    if (!teams[1] || !teams[2])
    {
        if (!g_PausedAt)
        {
            g_PausedAt = now;
            g_NextHud = 0.0;
            for (new point; point < g_ActiveCount; point++)
            {
                g_Attacker[point] = 0;
                g_Progress[point] = 0.0;
                arrayset(g_NextPlayerAward[point], 0, sizeof g_NextPlayerAward[]);
            }
        }
        if (now >= g_NextHud)
        {
            g_NextHud = now + 0.6;
            ShowPointsHud(standing, captureTime, true);
        }
        return;
    }
    if (g_PausedAt)
    {
        for (new point; point < g_ActiveCount; point++)
            if (g_NextPassive[point])
                g_NextPassive[point] += now - g_PausedAt;
        g_PausedAt = elapsed = 0.0;
        g_NextHud = 0.0;
    }
    new playerAward = clamp(get_pcvar_num(g_PlayerAward), 0, 1000);

    new captured[3], available[3];
    available = g_Score;
    for (new point; point < g_ActiveCount; point++)
    {
        new previousOwner = g_Owner[point];
        UpdatePointCapture(point, standing[point], elapsed, captureTime);
        new owner = g_Owner[point];
        if (previousOwner != owner)
        {
            captured[owner] |= 1 << point;
            AwardCapture(owner, occupants[point][owner], standing[point][owner], available);
            arrayset(g_NextPlayerAward[point], 0, sizeof g_NextPlayerAward[]);
            g_NextPassive[point] = now + floatmax(TICK, get_pcvar_float(g_PassiveInterval));
            g_FlashUntil[point] = now + 1.0;
            g_NextHud = 0.0;
            if (g_LabelEntities[point] && is_valid_ent(g_LabelEntities[point]))
                entity_set_float(g_LabelEntities[point], EV_FL_frame, float(owner));
        }
    }

    for (new point; point < g_ActiveCount; point++)
    {
        new owner = g_Owner[point];
        if (owner)
            UpdatePointScore(point, standing[point][3 - owner] ? 0 : occupants[point][owner], now, playerAward);
    }

    incom_teamdm_objective_score(g_Score[1], g_Score[2]);
    if (max(g_Score[1], g_Score[2]) >= goal && g_Score[1] != g_Score[2])
    {
        incom_teamdm_points_win(g_Score[1] > g_Score[2] ? 1 : 2, g_Score[1], g_Score[2]);
        ResetPoints();
        return;
    }

    if (captured[1] || captured[2])
        AnnounceCaptures(captured);

    new Float:height = floatclamp(get_pcvar_float(g_Height), 1.0, 128.0);
    PositionPointLabel(g_RenderPoint, height);
    DrawPoint(g_RenderPoint, height, g_FlashUntil[g_RenderPoint] > now);
    g_RenderPoint = (g_RenderPoint + 1) % g_ActiveCount;
    if (now >= g_NextHud)
    {
        g_NextHud = now + 0.6;
        ShowPointsHud(standing, captureTime, false);
    }
}

// Up to four players play on the two farthest points ("map edges"), otherwise
// every configured point is used.
SelectActivePoints()
{
    new players;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id) || get_member(id, m_iJoiningState) != JOINED)
            continue;
        new team = get_user_team(id);
        if (team == 1 || team == 2)
            players++;
    }

    new wanted = players <= clamp(get_pcvar_num(g_SplitPlayers), 1, 32)
        ? 2 : TEAMDM_POINT_COUNT;
    g_ActiveCount = min(wanted, g_PointCount);
    // Force a ring rebuild and restart the draw cycle for the new point set.
    g_RingRadius = 0.0;
    g_RenderPoint = 0;
    if (g_ActiveCount >= TEAMDM_POINT_COUNT || g_PointCount < TEAMDM_POINT_COUNT)
    {
        for (new i; i < g_ActiveCount; i++)
            g_Active[i] = g_Point[i];
        return;
    }

    new farA, farB;
    new Float:bestDistance;
    for (new a; a < g_PointCount - 1; a++)
        for (new b = a + 1; b < g_PointCount; b++)
        {
            new Float:distance = get_distance_f(g_Point[a], g_Point[b]);
            if (distance > bestDistance)
            {
                bestDistance = distance;
                farA = a;
                farB = b;
            }
        }
    g_Active[0] = g_Point[farA];
    g_Active[1] = g_Point[farB];
}

ResetPoints()
{
    g_PausedAt = 0.0;
    g_ActiveGoal = 0;
    g_NextHud = 0.0;
    arrayset(g_Score, 0, sizeof g_Score);
    incom_teamdm_objective_score(0, 0);
    for (new i; i < TEAMDM_POINT_COUNT; i++)
    {
        g_Owner[i] = g_Attacker[i] = 0;
        g_NextPassive[i] = g_Progress[i] = g_FlashUntil[i] = 0.0;
        arrayset(g_NextPlayerAward[i], 0, sizeof g_NextPlayerAward[]);
        if (g_LabelEntities[i] && is_valid_ent(g_LabelEntities[i]))
            remove_entity(g_LabelEntities[i]);
        g_LabelEntities[i] = 0;
    }
    for (new id = 1; id <= MaxClients; id++)
        if (is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id))
            ClearSyncHud(id, g_Hud);
}

CreatePointLabels()
{
    new Float:height = floatclamp(get_pcvar_float(g_Height), 1.0, 128.0);
    for (new point; point < g_ActiveCount; point++)
    {
        new label = create_entity("info_target");
        if (!label)
            continue;

        g_LabelEntities[point] = label;
        entity_set_string(label, EV_SZ_classname, "incom_control_point_label");
        entity_set_model(label, POINT_LABELS[point]);
        entity_set_int(label, EV_INT_solid, SOLID_NOT);
        entity_set_int(label, EV_INT_movetype, MOVETYPE_NONE);
        entity_set_int(label, EV_INT_rendermode, kRenderTransAlpha);
        entity_set_float(label, EV_FL_renderamt, 255.0);
        entity_set_float(label, EV_FL_scale, 0.8);
        entity_set_float(label, EV_FL_frame, 0.0);
        PositionPointLabel(point, height);
    }
}

PositionPointLabel(point, Float:height)
{
    new label = g_LabelEntities[point];
    if (!label || !is_valid_ent(label))
        return;

    new Float:origin[3];
    origin = g_Active[point];
    origin[2] += floatmax(48.0, height + 24.0);
    entity_set_origin(label, origin);
}

AnnounceCaptures(const captured[3])
{
    new labels[3][12], length[3], message[160];
    for (new team = 1; team <= 2; team++)
        for (new i; i < g_ActiveCount; i++)
            if (captured[team] & (1 << i))
                length[team] += formatex(labels[team][length[team]], charsmax(labels[]) - length[team],
                    "%s%c", length[team] ? ", " : "", POINT_LETTERS[i]);

    for (new id = 1; id <= MaxClients; id++)
    {
        if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id))
            continue;

        new team = get_user_team(id), enemy = 3 - team;
        if (team != 1 && team != 2)
        {
            formatex(message, charsmax(message), "%s%s%s%s%s",
                captured[1] ? "Террористы захватили: " : "", labels[1],
                captured[1] && captured[2] ? "^n" : "",
                captured[2] ? "Спецназ захватил: " : "", labels[2]);
            // Director HUD stack: transient notice, keeps the regular HUD
            // channels for the permanent blocks.
            set_dhudmessage(230, 220, 160, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 2.0, 0.0, 0.0);
        }
        else
        {
            formatex(message, charsmax(message), "%s%s%s%s%s",
                captured[enemy] ? "Соперник захватил: " : "", labels[enemy],
                captured[enemy] && captured[team] ? "^n" : "",
                captured[team] ? "Ваша команда захватила: " : "", labels[team]);
            set_dhudmessage(255, captured[enemy] ? 110 : 220, 100, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 2.0, 0.0, 0.0);
            // The match announcer owns the airwaves: the jingle is skipped.
            if (!incom_announcer_busy())
                client_cmd(id, "spk ^"%s^"", captured[enemy] ? LOST_SOUND : CAPTURE_SOUND);
        }
        show_dhudmessage(id, "%s", message);
    }
}

CountOccupants(standing[TEAMDM_POINT_COUNT][3], occupants[TEAMDM_POINT_COUNT][3], teams[3], Float:radius)
{
    new Float:origin[3], Float:center[3], Float:x, Float:y, Float:fraction, team;
    new trace = create_tr2();
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id) || get_member(id, m_iJoiningState) != JOINED)
            continue;

        team = get_user_team(id);
        if (team != 1 && team != 2)
            continue;
        teams[team]++;
        if (!is_user_alive(id))
            continue;
        pev(id, pev_origin, origin);
        for (new point; point < g_ActiveCount; point++)
        {
            x = origin[0] - g_Active[point][0];
            y = origin[1] - g_Active[point][1];
            if (x*x + y*y > radius*radius || floatabs(origin[2] - g_Active[point][2] - 28.0) > 25.0)
                continue;

            for (new axis; axis < 3; axis++)
                center[axis] = g_Active[point][axis];
            center[2] += 28.0;
            engfunc(EngFunc_TraceLine, origin, center, IGNORE_MONSTERS, id, trace);
            get_tr2(trace, TR_flFraction, fraction);
            if (fraction >= 1.0 && !get_tr2(trace, TR_StartSolid))
            {
                standing[point][team]++;
                occupants[point][team] |= 1 << (id - 1);
            }
        }
    }
    free_tr2(trace);
}

UpdatePointCapture(point, const standing[3], Float:elapsed, Float:captureTime)
{
    new bool:contested = standing[1] > 0 && standing[2] > 0;
    new team = standing[1] ? 1 : (standing[2] ? 2 : 0);
    if (!contested)
    {
        if (team != g_Attacker[point] || !team || team == g_Owner[point])
        {
            g_Attacker[point] = team;
            g_Progress[point] = 0.0;
            return;
        }

        if (team && team != g_Owner[point])
        {
            g_Progress[point] += elapsed * float(standing[team]);
            if (g_Progress[point] >= captureTime)
            {
                g_Owner[point] = team;
                g_Progress[point] = 0.0;
            }
        }
    }

}

AwardCapture(owner, players, playerCount, available[3])
{
    new enemy = 3 - owner;
    // Simultaneous captures draw from the balances at the start of the tick.
    new award = min(available[enemy], clamp(get_pcvar_num(g_CaptureAward), 0, 1000));
    available[enemy] -= award;
    g_Score[enemy] -= award;
    g_Score[owner] += award;
    for (new id = 1; id <= MaxClients; id++)
        if (players & (1 << (id - 1)))
            incom_teamdm_record_objective(id);
    RecordPointShares(players, playerCount, award);
}

UpdatePointScore(point, players, Float:now, playerAward)
{
    new owner = g_Owner[point];
    new Float:passiveInterval = floatmax(TICK, get_pcvar_float(g_PassiveInterval));
    new passiveTicks = ConsumePointTicks(now, passiveInterval, g_NextPassive[point]);
    g_Score[owner] += passiveTicks * clamp(get_pcvar_num(g_PassiveAward), 0, 1000);

    for (new id = 1; id <= MaxClients; id++)
    {
        if (!(players & (1 << (id - 1))))
        {
            g_NextPlayerAward[point][id] = 0.0;
            continue;
        }
        if (!g_NextPlayerAward[point][id])
            g_NextPlayerAward[point][id] = now + 1.0;

        new activeAward = playerAward * ConsumePointTicks(now, 1.0, g_NextPlayerAward[point][id]);
        if (activeAward)
        {
            g_Score[owner] += activeAward;
            incom_teamdm_record_points(id, activeAward * TEAMDM_POINT_PRECISION);
        }
    }
}

public client_disconnected(id)
{
    for (new point; point < TEAMDM_POINT_COUNT; point++)
        g_NextPlayerAward[point][id] = 0.0;
}

ConsumePointTicks(Float:now, Float:interval, &Float:deadline)
{
    if (now < deadline)
        return 0;

    // Preserve the scoring cadence when a server frame passes the deadline.
    new ticks = 1 + floatround((now - deadline) / interval, floatround_floor);
    deadline += float(ticks) * interval;
    return ticks;
}

RecordPointShares(players, playerCount, points)
{
    if (!playerCount || !points)
        return;

    // Credit shared team points once, dividing them between the players in the zone.
    new total = points * TEAMDM_POINT_PRECISION;
    new share = total / playerCount, remainder = total % playerCount;
    for (new id = 1; id <= MaxClients; id++)
        if (players & (1 << (id - 1)))
        {
            incom_teamdm_record_points(id, share + (remainder > 0 ? 1 : 0));
            remainder--;
        }
}

ShowPointsHud(const standing[TEAMDM_POINT_COUNT][3], Float:captureTime, bool:paused)
{
    new owners[3], points[192], len;
    for (new i; i < g_ActiveCount; i++)
    {
        owners[g_Owner[i]]++;
        len += formatex(points[len], charsmax(points) - len, "%c: %s", POINT_LETTERS[i],
            g_Owner[i] == 1 ? "Т" : (g_Owner[i] == 2 ? "КТ" : "нейтр."));
        if (standing[i][1] && standing[i][2])
            len += formatex(points[len], charsmax(points) - len, " (бой)");
        else if (g_Progress[i] > 0.0)
            len += formatex(points[len], charsmax(points) - len, " (%s %d%%)",
                g_Attacker[i] == 1 ? "Т" : "КТ", min(99, floatround(100.0 * g_Progress[i] / captureTime)));
        if (i + 1 < g_ActiveCount)
            len += formatex(points[len], charsmax(points) - len, "  ");
    }

    set_hudmessage(170, 220, 245, -1.0, INCOM_MODE_HUD_Y, 0, 0.0, 0.85, 0.0, 0.0, -1);
    for (new id = 1; id <= MaxClients; id++)
        if (is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id))
            ShowSyncHudMsg(id, g_Hud, "Захват точек  |  Т %d : %d КТ  |  Цель %d^nТочек: Т %d : %d КТ^n%s%s",
                g_Score[1], g_Score[2], g_ActiveGoal, owners[1], owners[2], points,
                paused ? "^nОжидание соперников" : "");
}

BuildRings(Float:radius)
{
    new trace = create_tr2(), Float:from[3], Float:to[3], Float:fraction, Float:angle;
    g_RingRadius = radius;
    for (new i; i < g_ActiveCount; i++)
        for (new j; j < SEGMENTS; j++)
        {
            angle = 360.0 * float(j) / float(SEGMENTS);
            new Float:x = floatcos(angle, degrees), Float:y = floatsin(angle, degrees);
            for (new step = 8; step >= 0; step--)
            {
                // Keep the outline on its walkable surface at bridge and pool edges.
                new Float:reach = radius * float(step) / 8.0;
                from[0] = to[0] = g_Active[i][0] + reach * x;
                from[1] = to[1] = g_Active[i][1] + reach * y;
                from[2] = g_Active[i][2] + 36.0;
                to[2] = g_Active[i][2] - 16.0;
                engfunc(EngFunc_TraceLine, from, to, IGNORE_MONSTERS, 0, trace);
                get_tr2(trace, TR_flFraction, fraction);
                if (fraction < 1.0 && !get_tr2(trace, TR_StartSolid))
                {
                    get_tr2(trace, TR_vecEndPos, g_Ring[i][j]);
                    g_Ring[i][j][2] += 2.0;
                    break;
                }
                if (!step)
                {
                    for (new axis; axis < 3; axis++)
                        g_Ring[i][j][axis] = g_Active[i][axis];
                    g_Ring[i][j][2] += 2.0;
                }
            }
        }
    free_tr2(trace);
}

DrawPoint(point, Float:height, bool:flash)
{
    for (new i; i < SEGMENTS; i++)
    {
        new next = (i + 1) % SEGMENTS;
        DrawBeam(point, g_Ring[point][i], g_Ring[point][next], 0.0, 0.0, flash);
        DrawBeam(point, g_Ring[point][i], g_Ring[point][next], height, height, flash);
        if (i % 3 == 0)
            DrawBeam(point, g_Ring[point][i], g_Ring[point][i], 0.0, height, flash);
    }
}

DrawBeam(point, const Float:start[3], const Float:end[3], Float:startHeight, Float:endHeight, bool:flash)
{
    new owner = g_Owner[point], Float:visibilityOrigin[3];
    for (new axis; axis < 3; axis++)
        visibilityOrigin[axis] = g_Active[point][axis];
    visibilityOrigin[2] += 36.0;
    engfunc(EngFunc_MessageBegin, MSG_PVS, SVC_TEMPENTITY, visibilityOrigin, 0);
    write_byte(TE_BEAMPOINTS);
    engfunc(EngFunc_WriteCoord, start[0]);
    engfunc(EngFunc_WriteCoord, start[1]);
    engfunc(EngFunc_WriteCoord, start[2] + startHeight);
    engfunc(EngFunc_WriteCoord, end[0]);
    engfunc(EngFunc_WriteCoord, end[1]);
    engfunc(EngFunc_WriteCoord, end[2] + endHeight);
    write_short(g_Beam);
    write_byte(0);
    write_byte(0);
    write_byte(8);
    write_byte(flash ? 32 : 18);
    write_byte(0);
    write_byte(TEAM_COLORS[owner][0]);
    write_byte(TEAM_COLORS[owner][1]);
    write_byte(TEAM_COLORS[owner][2]);
    write_byte(flash ? 255 : 220);
    write_byte(0);
    message_end();
}

public AddPoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1) || !id || !is_user_alive(id))
        return PLUGIN_HANDLED;

    if (g_PointCount == MAX_CAPTURE_POINTS)
    {
        console_print(id, "[Points] Capture point limit reached (%d). Remove a point with amx_point_remove first.", MAX_CAPTURE_POINTS);
        return PLUGIN_HANDLED;
    }

    new Float:origin[3];
    pev(id, pev_origin, origin);
    if (!TraceTeamDmPointFloor(origin))
    {
        console_print(id, "[Points] There is no floor under this position.");
        return PLUGIN_HANDLED;
    }
    if (NearPoint(origin) >= 0)
    {
        console_print(id, "[Points] A capture point already exists within %.0f units.", MIN_POINT_DISTANCE);
        return PLUGIN_HANDLED;
    }

    g_Point[g_PointCount][0] = origin[0];
    g_Point[g_PointCount][1] = origin[1];
    g_Point[g_PointCount][2] = origin[2];
    g_PointCount++;
    if (!SavePoints())
    {
        g_PointCount--;
        console_print(id, "[Points] Could not save the capture point.");
        return PLUGIN_HANDLED;
    }
    console_print(id, "[Points] Point saved. Points on this map: %d. Point 2 also hosts the neutral flag.", g_PointCount);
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
        console_print(id, "[Points] No capture point within %.0f units.", REMOVE_SEARCH_RADIUS);
        return PLUGIN_HANDLED;
    }

    for (new axis; axis < 3; axis++)
        removed[axis] = g_Point[point][axis];
    new last = --g_PointCount;
    for (new axis; axis < 3; axis++)
        g_Point[point][axis] = g_Point[last][axis];
    if (!SavePoints())
    {
        g_PointCount++;
        for (new axis; axis < 3; axis++)
            g_Point[last][axis] = g_Point[point][axis];
        for (new axis; axis < 3; axis++)
            g_Point[point][axis] = removed[axis];
        console_print(id, "[Points] Could not save the updated capture points.");
        return PLUGIN_HANDLED;
    }
    console_print(id, "[Points] Point removed. Points on this map: %d.", g_PointCount);
    return PLUGIN_HANDLED;
}

NearPoint(const Float:origin[3], Float:radius = MIN_POINT_DISTANCE)
{
    for (new i; i < g_PointCount; i++)
        if (get_distance_f(origin, g_Point[i]) <= radius)
            return i;
    return -1;
}

// Atomic save: write a temporary file first, then swap it into place.
bool:SavePoints()
{
    if (!dir_exists(g_PointDir))
        mkdir(g_PointDir);

    new temporary[232], backup[232];
    formatex(temporary, charsmax(temporary), "%s.tmp", g_PointFile);
    formatex(backup, charsmax(backup), "%s.bak", g_PointFile);
    new file = fopen(temporary, "wt");
    if (!file)
        return false;

    fprintf(file, "; Точки захвата для этой карты. Формат строки: x y z (максимум 3)^n");
    fprintf(file, "; amx_point_add - добавить точку там, где вы стоите, amx_point_remove - убрать ближайшую^n");
    fprintf(file, "; Порядок точек: 1-я и 3-я по краям карты, 2-я в центре. На 2-й точке появляется флаг^n");
    fprintf(file, "; «Захват точек» доступен, когда точек не меньше 2^n");
    for (new i; i < g_PointCount; i++)
        fprintf(file, "%.3f %.3f %.3f^n", g_Point[i][0], g_Point[i][1], g_Point[i][2]);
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
        server_print("[Points] Lost the previous capture point file while saving.");
    delete_file(temporary);
    return false;
}
