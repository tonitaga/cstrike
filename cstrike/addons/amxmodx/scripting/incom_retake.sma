#include <amxmodx>
#include <incom_hud>
#include <amxmisc>
#include <fakemeta>
#include <reapi>
#include <map_manager>
#include <incom_teamdm_shooting>
#include <incom_retake>
#include <incom_mode_vote_ui>

#define LOADOUT_MENU "INCOM Retake Loadout"
#define PREFIX "^4[Перехват]^1"

const MAX_POINTS = 128;
const MAX_BOMB_TARGETS = 32;
const MIN_POINTS = 3;
const HE_RESERVE_TASK = 12400;
const LOADOUT_CHOICES = 3;
const Float:LOADOUT_SECONDS = 5.0;
const BOMB_SPOT_ATTEMPTS = 64;
const BOMB_PLANTED = 1;
new const PLANT_SOUND[] = "weapons/c4_plant.wav";

enum _:RetakeState
{
    RETAKE_WAITING,
    RETAKE_VOTE_MODE,
    RETAKE_VOTE_RUNOFF,
    RETAKE_VOTE_GOAL,
    RETAKE_CLASSIC,
    RETAKE_MEAT,
    RETAKE_STARTING,
    RETAKE_LOADOUT,
    RETAKE_LIVE,
    RETAKE_BETWEEN,
    RETAKE_RESULT
};

enum _:DeMode
{
    DE_MODE_CLASSIC,
    DE_MODE_RETAKE,
    DE_MODE_MEAT,
    DE_MODE_BOMBARDMENT,
    DE_MODE_LAST_BULLET
};

enum _:SpawnPoint
{
    POINT_SITE,
    POINT_TEAM,
    Float:POINT_ORIGIN[3],
    Float:POINT_ANGLES[3]
};

enum _:RetakePlayerStats
{
    RETAKE_STATS_AUTH[35],
    RETAKE_STATS_SQUAD,
    RETAKE_STATS_KILLS,
    RETAKE_STATS_DEFUSES
};

new const DE_MODE_NAMES[][] = {"Обычная игра", "Перехват", "Мясорубка", "Бомбардировка", "Последний патрон"};
new const DE_SOLO_TEAMDM_MODES[] = {TEAMDM_MODE_MEAT, TEAMDM_MODE_BOMBARDMENT, TEAMDM_MODE_LAST_BULLET};
new const ROUND_CVARS[][] =
{
    "mp_freezetime", "mp_buytime", "mp_autoteambalance", "mp_limitteams",
    "mp_roundrespawn_time", "mp_maxrounds", "mp_winlimit", "mp_c4timer",
    "mp_plant_c4_anywhere", "mp_give_player_c4", "mp_roundtime"
};
new const ROUND_VALUES[][] = {"0", "0", "0", "0", "0", "0", "0", "35", "0", "0", "0"};
enum _:LoadoutWeapon
{
    WEAPON_CLASSNAME[20],
    WEAPON_LABEL[12],
    bool:IS_SMG
};
new const LOADOUT_WEAPONS[][LoadoutWeapon] =
{
    {"weapon_m4a1", "M4A1", false},
    {"weapon_ak47", "AK-47", false},
    {"weapon_scout", "Scout", false},
    {"weapon_galil", "Galil", false},
    {"weapon_famas", "FAMAS", false},
    {"weapon_ump45", "UMP45", true},
    {"weapon_mp5navy", "MP5", true},
    {"weapon_mac10", "MAC-10", true},
    {"weapon_tmp", "TMP", true},
    {"weapon_p90", "P90", true},
    {"weapon_awp", "AWP", false}
};
const AWP_INDEX = sizeof LOADOUT_WEAPONS - 1;
new g_SmgChance, g_AwpChance;
new bool:g_SmgRound;

new g_State, g_Site, g_Goal, g_Wins[2], g_TSquad, g_RoundNumber, g_ResultForward, g_StartedForward;
new g_VoteSeconds, g_VoteDelay, g_MinPlayers, g_C4Seconds, g_TeamDM, g_PistolInterval, g_BombDropMsg;
new g_VoteMenu = -1, g_VoteCallback, g_Ballots[MAX_PLAYERS + 1], g_LastVoteSecond, g_LastCountdown;
new Float:g_VoteReadyAt, Float:g_VotePrepareUntil, Float:g_VoteUntil;
new g_ScreenFade;
new bool:g_VoteDarkened[MAX_PLAYERS + 1], bool:g_SendingVoteFade;
new g_LoadoutMenu, g_LoadoutOffers[MAX_PLAYERS + 1][LOADOUT_CHOICES];
new bool:g_LoadoutPending[MAX_PLAYERS + 1], bool:g_PistolRound;
new Float:g_LoadoutUntil;
new g_ModeMask, g_ModeChoices[sizeof DE_MODE_NAMES], g_ModeChoiceCount;
new Float:g_BombUntil, Float:g_ResultUntil, Float:g_NextMapCheck;
new bool:g_MapEligible, bool:g_Intermission, bool:g_SwapPending, bool:g_SettingsSaved;
new bool:g_Show[MAX_PLAYERS + 1], bool:g_HEQueued[MAX_PLAYERS + 1];
new bool:g_Attached[MAX_PLAYERS + 1], bool:g_Restarting, g_SpawnBeam;
new g_PlayerSquad[MAX_PLAYERS + 1], g_PreviousMaxRounds, g_PreviousWinLimit;
new bool:g_RequestedTransfer[MAX_PLAYERS + 1], g_SwapPartner[MAX_PLAYERS + 1];
new g_MapTimeLimit, Float:g_PreviousMapLimit, Float:g_MapLimitHeldAt;
new bool:g_MapLimitHeld;
new g_ChangedCvars[sizeof ROUND_CVARS], g_PreviousValues[sizeof ROUND_CVARS][24];
new g_Points[MAX_POINTS][SpawnPoint], g_PointCount;
new g_BombTargetCount, g_SiteTarget[2], g_RoundBombTarget;
new g_TargetEntity[MAX_BOMB_TARGETS], bool:g_TargetIsBrush[MAX_BOMB_TARGETS], bool:g_SitePlantable[2];
new Float:g_TargetMin[MAX_BOMB_TARGETS][3], Float:g_TargetMax[MAX_BOMB_TARGETS][3];
new Float:g_RoundBombOrigin[3];
new g_Map[64], g_Directory[144], g_File[224], g_NextMap[64];
new Trie:g_StatsIndex, Array:g_StatsRows, g_StatsForward, g_StatsPlayer[MAX_PLAYERS + 1], g_MatchBomb;
new bool:g_StatsStarted;

public plugin_natives()
{
    register_library("incom_retake");
    register_native("incom_retake_active", "NativeRetakeActive");
    set_native_filter("NativeFilter");
}

public NativeFilter(const name[], index, trap)
{
    if (!trap && (equal(name, "incom_teamdm_de_meat_available") || equal(name, "incom_teamdm_de_meat_start_vote")
        || equal(name, "incom_teamdm_de_meat_busy")))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public NativeRetakeActive()
{
    return MatchActive();
}

public plugin_precache()
{
    get_mapname(g_Map, charsmax(g_Map));
    g_MapEligible = equali(g_Map, "de_", 3) != 0;
    if (g_MapEligible)
    {
        g_SpawnBeam = precache_model("sprites/laserbeam.spr");
        precache_sound(PLANT_SOUND);
        PrecacheModeVoteUi();
    }
}

public plugin_init()
{
    register_plugin("INCOM Retake", "1.0", "Tonitaga");
    if (!g_MapEligible)
        return;

    g_C4Seconds = register_cvar("incom_retake_c4_seconds", "35");
    g_PistolInterval = register_cvar("incom_retake_pistol_interval", "5");
    g_SmgChance = register_cvar("incom_retake_smg_chance", "25");
    g_AwpChance = register_cvar("incom_retake_awp_chance", "10");
    g_MinPlayers = register_cvar("amx_incom_teamdm_vote_min_players", "4");
    g_VoteDelay = register_cvar("incom_retake_vote_delay", "30");
    g_VoteSeconds = register_cvar("incom_retake_vote_seconds", "10");
    g_ScreenFade = get_user_msgid("ScreenFade");
    register_message(g_ScreenFade, "KeepVoteScreenDark");
    g_BombDropMsg = get_user_msgid("BombDrop");
    g_ResultForward = CreateMultiForward("incom_retake_match_won", ET_IGNORE);
    g_StartedForward = CreateMultiForward("incom_retake_match_started", ET_IGNORE, FP_CELL);
    g_StatsForward = CreateMultiForward("incom_retake_player_result", ET_IGNORE, FP_STRING, FP_CELL, FP_CELL, FP_CELL, FP_CELL, FP_CELL);
    g_StatsIndex = TrieCreate();
    g_StatsRows = ArrayCreate(RetakePlayerStats);

    g_VoteCallback = menu_makecallback("AllowVoteItem");
    g_LoadoutMenu = register_menuid(LOADOUT_MENU);
    register_menucmd(g_LoadoutMenu, (1 << LOADOUT_CHOICES) - 1, "ChooseLoadout");
    register_concmd("amx_retake_spawn_add", "AddPoint", ADMIN_CFG, "<A|B> <T|CT>");
    register_concmd("amx_retake_spawn_remove", "RemovePoint", ADMIN_CFG, "<номер>");
    register_concmd("amx_retake_spawn_show", "TogglePoints", ADMIN_CFG, "- показать или скрыть точки");
    register_concmd("amx_retake_swap", "QueueAdminSwap", ADMIN_CFG, "<игрок|#userid> <игрок|#userid>");

    RegisterHookChain(RG_CSGameRules_RestartRound, "BeforeRestart");
    RegisterHookChain(RG_CSGameRules_RestartRound, "AfterRestart", true);
    RegisterHookChain(RG_CSGameRules_OnRoundFreezeEnd, "BeginRoundPreparation", true);
    RegisterHookChain(RG_CBasePlayer_RoundRespawn, "BeforeRespawn");
    RegisterHookChain(RG_CBasePlayer_Spawn, "OnPlayerSpawn", true);
    RegisterHookChain(RG_HandleMenu_ChooseTeam, "BeforeChooseTeam");
    RegisterHookChain(RG_RoundEnd, "AfterRoundEnd", true);
    RegisterHookChain(RG_CSGameRules_PlayerKilled, "OnKill");
    RegisterHookChain(RG_CGrenade_DefuseBombEnd, "OnBombDefused");
    RegisterHookChain(RG_CGrenade_ExplodeBomb, "AfterBombExplosion", true);
    RegisterHookChain(RG_ThrowHeGrenade, "AfterThrowHE", true);
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "BeforeDamage");
    register_event("30", "MapIntermission", "a");
    register_forward(FM_CmdStart, "PlayerCommand");

    get_localinfo("amxx_configsdir", g_Directory, charsmax(g_Directory));
    add(g_Directory, charsmax(g_Directory), "/incom_retake_spawns");
    formatex(g_File, charsmax(g_File), "%s/%s.ini", g_Directory, g_Map);
    LoadPoints();
    set_task(0.25, "UpdateRetake", .flags = "b");
    set_task(0.9, "ShowPoints", .flags = "b");
}

public plugin_cfg()
{
    if (!g_MapEligible)
        return;
    g_TeamDM = get_cvar_pointer("amx_incom_respawn_enable");
    g_MapTimeLimit = get_cvar_pointer("mp_timelimit");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_retake.cfg^"");
    server_exec();
    ReadBombTargets("func_bomb_target", true);
    if (!g_BombTargetCount)
        ReadBombTargets("info_bomb_target", false);
    UpdateSiteTargets();
}

public plugin_end()
{
    RestoreSettings();
    if (g_MapEligible)
    {
        SaveRetakeStats();
        DestroyForward(g_StatsForward);
        ArrayDestroy(g_StatsRows);
        TrieDestroy(g_StatsIndex);
        DestroyForward(g_ResultForward);
        DestroyForward(g_StartedForward);
    }
}

public client_disconnected(id)
{
    g_Ballots[id] = 0;
    g_VoteDarkened[id] = false;
    g_PlayerSquad[id] = 0;
    g_RequestedTransfer[id] = false;
    new partner = g_SwapPartner[id];
    if (partner)
    {
        g_SwapPartner[id] = g_SwapPartner[partner] = 0;
        if (is_user_connected(partner))
            client_print_color(partner, print_team_default, "%s Обмен отменён: второй игрок вышел.", PREFIX);
    }
    g_StatsPlayer[id] = 0;
    g_LoadoutPending[id] = false;
    g_Show[id] = g_HEQueued[id] = g_Attached[id] = false;
    remove_task(HE_RESERVE_TASK + id);
}

public client_authorized(id, const authId[])
{
    if (g_MapEligible && g_Attached[id] && g_State >= RETAKE_STARTING && g_State < RETAKE_RESULT)
        TrackRetakePlayer(id, authId);
}

bool:ValidRetakeAuth(const auth[])
{
    return contain(auth, ":") >= 0 && (equali(auth, "STEAM_", 6) || equali(auth, "VALVE_", 6));
}

TrackRetakePlayer(id, const auth[])
{
    if (g_StatsPlayer[id] || !g_PlayerSquad[id] || is_user_bot(id) || is_user_hltv(id) || !ValidRetakeAuth(auth))
        return;

    new index;
    if (!TrieGetCell(g_StatsIndex, auth, index))
    {
        new row[RetakePlayerStats];
        copy(row[RETAKE_STATS_AUTH], sizeof row[RETAKE_STATS_AUTH] - 1, auth);
        row[RETAKE_STATS_SQUAD] = g_PlayerSquad[id];
        index = ArrayPushArray(g_StatsRows, row);
        TrieSetCell(g_StatsIndex, auth, index);
    }
    g_StatsPlayer[id] = index + 1;
}

RestoreRetakeSquad(id)
{
    new auth[35], index, row[RetakePlayerStats];
    get_user_authid(id, auth, charsmax(auth));
    if (TrieGetCell(g_StatsIndex, auth, index))
    {
        ArrayGetArray(g_StatsRows, index, row);
        g_PlayerSquad[id] = row[RETAKE_STATS_SQUAD];
    }
}

UpdateRetakeSquad(id, squad)
{
    g_PlayerSquad[id] = squad;
    new auth[35], row[RetakePlayerStats];
    get_user_authid(id, auth, charsmax(auth));
    TrackRetakePlayer(id, auth);

    new index = g_StatsPlayer[id] - 1;
    if (index >= 0)
    {
        ArrayGetArray(g_StatsRows, index, row);
        row[RETAKE_STATS_SQUAD] = squad;
        ArraySetArray(g_StatsRows, index, row);
    }
}

SaveRetakeStats(winner = -1)
{
    if (!g_StatsStarted)
        return;

    g_StatsStarted = false;
    new row[RetakePlayerStats], team, outcome, ignored;
    for (new i; i < ArraySize(g_StatsRows); i++)
    {
        ArrayGetArray(g_StatsRows, i, row);
        team = row[RETAKE_STATS_SQUAD] - 1;
        outcome = winner < 0 ? -1 : _:(winner == team);
        ExecuteForward(g_StatsForward, ignored, row[RETAKE_STATS_AUTH],
            g_Wins[team], g_Wins[1 - team], outcome, row[RETAKE_STATS_KILLS], row[RETAKE_STATS_DEFUSES]);
    }
}

IncrementRetakeStat(id, field)
{
    new index = g_StatsPlayer[id] - 1, row[RetakePlayerStats];
    if (index >= 0)
    {
        ArrayGetArray(g_StatsRows, index, row);
        row[field]++;
        ArraySetArray(g_StatsRows, index, row);
    }
}

public OnKill(victim, killer, inflictor)
{
    if (g_State != RETAKE_LIVE || !g_StatsStarted)
        return;
    if (killer != victim && 1 <= killer <= MaxClients && 1 <= victim <= MaxClients
        && IsPlaying(killer, true) && IsPlaying(victim, true)
        && get_member(killer, m_iTeam) != get_member(victim, m_iTeam))
        IncrementRetakeStat(killer, RETAKE_STATS_KILLS);
}

public OnBombDefused(bomb, id, bool:defused)
{
    // The engine can finish the match inside DefuseBombEnd.
    if (defused && g_State == RETAKE_LIVE && bomb == g_MatchBomb
        && 1 <= id <= MaxClients && IsPlaying(id, true) && is_user_alive(id))
        IncrementRetakeStat(id, RETAKE_STATS_DEFUSES);
}

public AfterBombExplosion(bomb, trace, damageType)
{
    if (bomb != g_MatchBomb)
        return;

    new target = g_TargetEntity[g_RoundBombTarget];
    if (pev_valid(target) == 2 && pev_valid(bomb) == 2)
        dllfunc(DLLFunc_Use, target, bomb);
}

bool:MatchActive()
{
    return g_State >= RETAKE_STARTING;
}

bool:Voting()
{
    return RETAKE_VOTE_MODE <= g_State <= RETAKE_VOTE_GOAL;
}

bool:VotePresentationActive()
{
    return g_VotePrepareUntil > 0.0 || Voting();
}

bool:IsHuman(id)
{
    return is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id);
}

bool:TeamDMEnabled()
{
    return g_TeamDM && get_pcvar_num(g_TeamDM) != 0;
}

bool:IsPlaying(id, bool:humansOnly = false)
{
    if (!is_user_connected(id) || is_user_hltv(id)
        || (humansOnly && (is_user_bot(id) || get_member(id, m_iJoiningState) != JOINED)))
        return false;
    new TeamName:team = get_member(id, m_iTeam);
    return team == TEAM_TERRORIST || team == TEAM_CT;
}

CountSides(counts[3], bool:humansOnly = false)
{
    arrayset(counts, 0, 3);
    for (new id = 1; id <= MaxClients; id++)
        if (IsPlaying(id, humansOnly))
            counts[get_member(id, m_iTeam)]++;
}

bool:SiteReady(site, required)
{
    return SiteCapacity(site) >= required;
}

SiteCapacity(site)
{
    if (!g_SitePlantable[site] || g_SiteTarget[site] == g_SiteTarget[1 - site])
        return 0;
    new counts[3];
    for (new i; i < g_PointCount; i++)
        if (g_Points[i][POINT_SITE] == site)
            counts[g_Points[i][POINT_TEAM]]++;
    return min(counts[_:TEAM_TERRORIST], counts[_:TEAM_CT]);
}

ReadBombTargets(const classname[], bool:brush)
{
    new ent;
    while (g_BombTargetCount < MAX_BOMB_TARGETS && (ent = engfunc(EngFunc_FindEntityByString, ent, "classname", classname)) > 0)
    {
        g_TargetEntity[g_BombTargetCount] = ent;
        g_TargetIsBrush[g_BombTargetCount] = brush;
        if (brush)
        {
            get_entvar(ent, var_absmin, g_TargetMin[g_BombTargetCount]);
            get_entvar(ent, var_absmax, g_TargetMax[g_BombTargetCount]);
        }
        else
        {
            get_entvar(ent, var_origin, g_TargetMin[g_BombTargetCount]);
            g_TargetMax[g_BombTargetCount] = g_TargetMin[g_BombTargetCount];
        }
        g_BombTargetCount++;
    }
}

UpdateSiteTargets()
{
    arrayset(g_SiteTarget, -1, sizeof g_SiteTarget);
    arrayset(g_SitePlantable, false, sizeof g_SitePlantable);
    for (new site; site < 2; site++)
    {
        new Float:center[3], total;
        for (new i; i < g_PointCount; i++)
            if (g_Points[i][POINT_SITE] == site && g_Points[i][POINT_TEAM] == _:TEAM_TERRORIST)
            {
                for (new axis; axis < 3; axis++)
                    center[axis] += g_Points[i][POINT_ORIGIN][axis];
                total++;
            }
        if (total < MIN_POINTS)
            continue;
        for (new axis; axis < 3; axis++)
            center[axis] /= float(total);
        g_SiteTarget[site] = ClosestBombTarget(center);
        if (g_SiteTarget[site] >= 0)
        {
            new Float:origin[3];
            g_SitePlantable[site] = FindBombSpot(g_SiteTarget[site], origin);
        }
    }
}

ClosestBombTarget(const Float:origin[3])
{
    new target = -1;
    new Float:best = 999999999.0;
    for (new i; i < g_BombTargetCount; i++)
    {
        new Float:distance;
        for (new axis; axis < 3; axis++)
        {
            new Float:delta = origin[axis] - floatclamp(origin[axis], g_TargetMin[i][axis], g_TargetMax[i][axis]);
            distance += delta * delta;
        }
        if (distance < best)
        {
            best = distance;
            target = i;
        }
    }
    return target;
}

bool:FindBombSpot(target, Float:origin[3], bool:avoidPlayers = false)
{
    new Float:from[3], Float:to[3], Float:spot[3], Float:normal[3], Float:head[3], Float:fraction;
    new bool:brush = g_TargetIsBrush[target], bool:found;
    new trace = create_tr2();
    for (new attempt; attempt < BOMB_SPOT_ATTEMPTS; attempt++)
    {
        for (new axis; axis < 2; axis++)
        {
            new Float:margin = brush ? 0.0 : 128.0;
            from[axis] = to[axis] = random_float(g_TargetMin[target][axis] - margin, g_TargetMax[target][axis] + margin);
        }
        from[2] = g_TargetMax[target][2] + (brush ? -2.0 : 96.0);
        if (brush && attempt % 2)
            from[2] = (g_TargetMax[target][2] + g_TargetMin[target][2]) * 0.5;
        to[2] = g_TargetMin[target][2] - (brush ? 8.0 : 96.0);
        engfunc(EngFunc_TraceLine, from, to, IGNORE_MONSTERS, 0, trace);
        get_tr2(trace, TR_flFraction, fraction);
        if (fraction >= 1.0 || get_tr2(trace, TR_StartSolid))
            continue;
        get_tr2(trace, TR_vecPlaneNormal, normal);
        if (normal[2] < 0.7)
            continue;
        get_tr2(trace, TR_vecEndPos, spot);
        spot[2] += 2.0;
        head[0] = spot[0];
        head[1] = spot[1];
        head[2] = spot[2] + 20.0;
        if (brush)
        {
            engfunc(EngFunc_TraceModel, spot, spot, HULL_POINT, g_TargetEntity[target], trace);
            if (!get_tr2(trace, TR_StartSolid) && !get_tr2(trace, TR_AllSolid))
                continue;
        }
        engfunc(EngFunc_TraceHull, head, head, avoidPlayers ? DONT_IGNORE_MONSTERS : IGNORE_MONSTERS, HULL_HEAD, 0, trace);
        if (get_tr2(trace, TR_StartSolid) || get_tr2(trace, TR_AllSolid))
            continue;
        for (new axis; axis < 3; axis++)
            origin[axis] = spot[axis];
        found = true;
        break;
    }
    free_tr2(trace);
    return found;
}

AvailableModes()
{
    if (TeamDMEnabled())
        return 0;

    new counts[3];
    CountSides(counts, true);
    if (counts[_:TEAM_TERRORIST] + counts[_:TEAM_CT] < clamp(get_pcvar_num(g_MinPlayers), 1, MaxClients))
        return 0;

    new modes;
    if (counts[_:TEAM_TERRORIST] && counts[_:TEAM_CT]
        && (get_member_game(m_bMapHasBombTarget) || get_member_game(m_bMapHasBombZone)))
    {
        CountSides(counts);
        new required = max(MIN_POINTS, max(counts[_:TEAM_TERRORIST], counts[_:TEAM_CT]));
        if (SiteReady(0, required) || SiteReady(1, required))
            modes |= 1 << DE_MODE_RETAKE;
    }
    if (LibraryExists("incom_teamdm_shooting", LibType_Library) && incom_teamdm_de_meat_available())
        modes |= (1 << DE_MODE_MEAT) | (1 << DE_MODE_BOMBARDMENT) | (1 << DE_MODE_LAST_BULLET);
    return modes ? modes | (1 << DE_MODE_CLASSIC) : 0;
}

bool:VoteStillAvailable()
{
    if (is_vote_started() || is_vote_finished())
        return false;
    new modes = AvailableModes();
    if (g_State == RETAKE_VOTE_GOAL)
        return (modes & (1 << DE_MODE_RETAKE)) != 0;
    if (g_State == RETAKE_VOTE_RUNOFF)
        return (modes & g_ModeMask) == g_ModeMask;
    return modes == g_ModeMask;
}

public UpdateRetake()
{
    if (g_Intermission)
        return;

    new Float:now = get_gametime();
    if (g_State == RETAKE_WAITING)
    {
        new modes = AvailableModes();
        if (!modes || is_vote_started() || is_vote_finished())
        {
            if (g_VotePrepareUntil > 0.0)
                CancelVote();
            else
                g_VoteReadyAt = 0.0;
        }
        else if (g_VoteReadyAt == 0.0)
            g_VoteReadyAt = now + float(max(1, get_pcvar_num(g_VoteDelay)));
        else if (now >= g_VoteReadyAt)
            PrepareVote(now, modes);
    }
    else if (Voting())
    {
        if (!VoteStillAvailable())
            CancelVote();
        else if (now >= g_VoteUntil || AllVoted())
            FinishVote();
        else if (floatround(g_VoteUntil - now, floatround_ceil) != g_LastVoteSecond)
            DrawVote();
    }
    else if (g_State == RETAKE_MEAT && !incom_teamdm_de_meat_busy())
    {
        g_State = RETAKE_WAITING;
        g_VoteReadyAt = 0.0;
    }
    else if (g_State == RETAKE_RESULT)
        AdvanceAfterResult(now);
    else if (MatchActive() && TeamDMEnabled())
        StopMatch();
    else if (g_State == RETAKE_LOADOUT)
    {
        if (now >= g_LoadoutUntil || !HasPendingLoadouts())
            FinishLoadouts();
        ShowMatchHud();
    }
    else if (g_State == RETAKE_LIVE || g_State == RETAKE_BETWEEN)
        ShowMatchHud();
}

PrepareVote(Float:now, modes)
{
    if (g_VotePrepareUntil == 0.0)
    {
        g_VotePrepareUntil = now + float(sizeof MODE_VOTE_COUNTDOWN);
        g_LastCountdown = 0;
    }

    if (now >= g_VotePrepareUntil)
    {
        g_VotePrepareUntil = 0.0;
        OpenVote(RETAKE_VOTE_MODE, modes);
        return;
    }

    new remaining = clamp(floatround(g_VotePrepareUntil - now, floatround_ceil), 1, sizeof MODE_VOTE_COUNTDOWN);
    new bool:announce = remaining != g_LastCountdown;
    g_LastCountdown = remaining;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsHuman(id))
            continue;
        new bool:justJoined = !g_VoteDarkened[id];
        if (justJoined)
            SetVoteScreen(id, true);
        if (announce || justJoined)
            ShowModeVoteClock(id, remaining, true);
    }
}

OpenVote(nextStage, modes = 0)
{
    g_State = nextStage;
    if (nextStage != RETAKE_VOTE_GOAL)
    {
        g_ModeMask = modes;
        g_ModeChoiceCount = 0;
        for (new mode; mode < sizeof DE_MODE_NAMES; mode++)
            if (modes & (1 << mode))
                g_ModeChoices[g_ModeChoiceCount++] = mode;
    }
    arrayset(g_Ballots, 0, sizeof g_Ballots);
    g_VoteUntil = get_gametime() + float(clamp(get_pcvar_num(g_VoteSeconds), 3, 60));
    new title[96];
    switch (nextStage)
    {
        case RETAKE_VOTE_MODE: copy(title, charsmax(title), MODE_VOTE_TITLE);
        case RETAKE_VOTE_RUNOFF: copy(title, charsmax(title), MODE_VOTE_RUNOFF_TITLE);
        case RETAKE_VOTE_GOAL: copy(title, charsmax(title), "Перехват: сколько раундов до победы?");
    }
    g_VoteMenu = CreateModeVoteMenu(title, "VoteHandler", g_VoteCallback, VoteChoiceCount());
    DrawVote();
}

CancelVote()
{
    CloseVote();
    ClearVoteScreens();
    g_State = RETAKE_WAITING;
    g_VotePrepareUntil = 0.0;
    g_VoteReadyAt = 0.0;
}

VoteChoiceCount()
{
    return g_State == RETAKE_VOTE_GOAL ? sizeof RETAKE_ROUND_GOALS : g_ModeChoiceCount;
}

GetVotes(votes[sizeof DE_MODE_NAMES])
{
    new total;
    arrayset(votes, 0, sizeof DE_MODE_NAMES);
    for (new id = 1; id <= MaxClients; id++)
        if (IsPlaying(id, true) && g_Ballots[id])
        {
            votes[g_Ballots[id] - 1]++;
            total++;
        }
    return total;
}

bool:AllVoted()
{
    for (new id = 1; id <= MaxClients; id++)
        if (IsPlaying(id, true) && !g_Ballots[id])
            return false;
    return true;
}

DrawVote()
{
    new votes[sizeof DE_MODE_NAMES], total = GetVotes(votes);
    new left = max(1, floatround(g_VoteUntil - get_gametime(), floatround_ceil));
    g_LastVoteSecond = left;
    new choice[80];
    for (new i; i < VoteChoiceCount(); i++)
    {
        if (g_State != RETAKE_VOTE_GOAL)
            copy(choice, charsmax(choice), DE_MODE_NAMES[g_ModeChoices[i]]);
        else
            num_to_str(RETAKE_ROUND_GOALS[i], choice, charsmax(choice));
        SetModeVoteChoice(g_VoteMenu, i, choice, votes[i], total);
    }
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsHuman(id))
            continue;
        if (!g_VoteDarkened[id])
            SetVoteScreen(id, true);
        if (!IsPlaying(id, true))
        {
            CloseModeVoteForPlayer(id, g_VoteMenu);
            g_Ballots[id] = 0;
            ClearIncomHud(id, HUD_MODE);
            continue;
        }
        menu_display(id, g_VoteMenu);
        ShowModeVoteClock(id, left);
    }
}

public AllowVoteItem(id, menu, item)
{
    return menu == g_VoteMenu && !g_Ballots[id] ? ITEM_ENABLED : ITEM_DISABLED;
}

public VoteHandler(id, menu, item)
{
    if (menu == g_VoteMenu && Voting() && 0 <= item < VoteChoiceCount() && IsPlaying(id, true)
        && !g_Ballots[id] && get_gametime() < g_VoteUntil)
    {
        g_Ballots[id] = item + 1;
        // Wait for the client to close the selected menu before refreshing it.
        g_LastVoteSecond = 0;
    }
    return PLUGIN_HANDLED;
}

CloseVote()
{
    if (g_VoteMenu == -1)
        return;
    new menu = g_VoteMenu;
    g_VoteMenu = -1;
    CloseModeVoteMenu(menu);
}

SetVoteScreen(id, bool:dark)
{
    g_VoteDarkened[id] = dark;
    g_SendingVoteFade = true;
    SendModeVoteFade(id, g_ScreenFade, dark);
    g_SendingVoteFade = false;
}

ClearVoteScreens()
{
    for (new id = 1; id <= MaxClients; id++)
        if (g_VoteDarkened[id] && is_user_connected(id))
        {
            ClearIncomHud(id, HUD_MODE);
            SetVoteScreen(id, false);
        }
}

public KeepVoteScreenDark(message, destination, id)
{
    if (VotePresentationActive() && !g_SendingVoteFade && (!id || g_VoteDarkened[id]))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public OnPlayerSpawn(id)
{
    if (VotePresentationActive() && IsHuman(id))
        SetVoteScreen(id, true);
}

FinishVote()
{
    if (!VoteStillAvailable())
    {
        CancelVote();
        return;
    }
    new votes[sizeof DE_MODE_NAMES], leaders[sizeof DE_MODE_NAMES];
    GetVotes(votes);
    new count = GetModeVoteLeaders(votes, VoteChoiceCount(), leaders);
    CloseVote();

    if (g_State == RETAKE_VOTE_MODE && count > 1)
    {
        new finalists;
        for (new i; i < count; i++)
            finalists |= 1 << g_ModeChoices[leaders[i]];
        OpenVote(RETAKE_VOTE_RUNOFF, finalists);
        return;
    }

    new winner = count ? leaders[0] : 0;
    if (g_State == RETAKE_VOTE_RUNOFF)
        winner = count ? leaders[random_num(0, count - 1)] : random_num(0, g_ModeChoiceCount - 1);
    if (g_State != RETAKE_VOTE_GOAL)
    {
        switch (g_ModeChoices[winner])
        {
            case DE_MODE_CLASSIC:
            {
                ClearVoteScreens();
                g_State = RETAKE_CLASSIC;
            }
            case DE_MODE_RETAKE: OpenVote(RETAKE_VOTE_GOAL);
            case DE_MODE_MEAT, DE_MODE_BOMBARDMENT, DE_MODE_LAST_BULLET:
            {
                ClearVoteScreens();
                // Release ScreenFade before TeamDM takes ownership of the next ballot.
                g_State = RETAKE_MEAT;
                if (!incom_teamdm_de_meat_start_vote(DE_SOLO_TEAMDM_MODES[g_ModeChoices[winner] - DE_MODE_MEAT]))
                    CancelVote();
            }
        }
        return;
    }

    ClearVoteScreens();
    g_Goal = RETAKE_ROUND_GOALS[winner];
    g_Wins[0] = g_Wins[1] = g_TSquad = g_RoundNumber = 0;
    ClearRetakeTransfers();
    arrayset(g_PlayerSquad, 0, sizeof g_PlayerSquad);
    arrayset(g_StatsPlayer, 0, sizeof g_StatsPlayer);
    TrieClear(g_StatsIndex);
    ArrayClear(g_StatsRows);
    g_SwapPending = false;
    g_State = RETAKE_STARTING;
    ApplySettings();
    client_print_color(0, print_team_default, "%s Играем до ^3%d^1 побед состава.", PREFIX, g_Goal);
    rg_restart_round();
}

ApplySettings()
{
    // Retake always keeps the normal finite reserve, even with custom map settings.
    set_cvar_num("mp_infinite_ammo", 0);
    if (g_MapTimeLimit)
    {
        g_PreviousMapLimit = get_pcvar_float(g_MapTimeLimit);
        g_MapLimitHeldAt = get_gametime();
        g_MapLimitHeld = true;
        set_pcvar_float(g_MapTimeLimit, 0.0);
    }

    g_PreviousMaxRounds = get_member_game(m_iMaxRounds);
    g_PreviousWinLimit = get_member_game(m_iMaxRoundsWon);
    set_member_game(m_iMaxRounds, 0);
    set_member_game(m_iMaxRoundsWon, 0);
    for (new i; i < sizeof ROUND_CVARS; i++)
    {
        g_ChangedCvars[i] = get_cvar_pointer(ROUND_CVARS[i]);
        if (!g_ChangedCvars[i])
            continue;
        get_pcvar_string(g_ChangedCvars[i], g_PreviousValues[i], charsmax(g_PreviousValues[]));
        if (equal(ROUND_CVARS[i], "mp_c4timer"))
            set_pcvar_num(g_ChangedCvars[i], clamp(get_pcvar_num(g_C4Seconds), 10, 90));
        else
            set_pcvar_string(g_ChangedCvars[i], ROUND_VALUES[i]);
    }
    g_SettingsSaved = true;
}

RestoreSettings()
{
    ReleaseMapTimeLimit();
    if (!g_SettingsSaved)
        return;
    for (new i; i < sizeof ROUND_CVARS; i++)
        if (g_ChangedCvars[i])
            set_pcvar_string(g_ChangedCvars[i], g_PreviousValues[i]);
    set_member_game(m_iMaxRounds, g_PreviousMaxRounds);
    set_member_game(m_iMaxRoundsWon, g_PreviousWinLimit);
    g_SettingsSaved = false;
}

ReleaseMapTimeLimit()
{
    if (!g_MapLimitHeld)
        return;
    g_MapLimitHeld = false;
    if (g_PreviousMapLimit > 0.0 && get_pcvar_float(g_MapTimeLimit) == 0.0)
        set_pcvar_float(g_MapTimeLimit, g_PreviousMapLimit + (get_gametime() - g_MapLimitHeldAt) / 60.0);
}

StopMatch()
{
    SaveRetakeStats();
    ClearRetakeTransfers();
    ClearLoadouts();
    g_MatchBomb = 0;
    RestoreSettings();
    g_State = RETAKE_CLASSIC;
    g_SwapPending = false;
    for (new id = 1; id <= MaxClients; id++)
    {
        g_HEQueued[id] = false;
        remove_task(HE_RESERVE_TASK + id);
    }
}

public BeforeRestart()
{
    if (!MatchActive())
        return HC_CONTINUE;
    if (g_State == RETAKE_RESULT)
        return HC_SUPERCEDE;

    ClearLoadouts();
    new counts[3], humans[3], available[2], sites;
    new TeamName:transfers[MAX_PLAYERS + 1];
    CountSides(counts);
    CountSides(humans, true);
    PlanRetakeTransfers(counts, humans, transfers);
    new required = max(MIN_POINTS, max(counts[_:TEAM_TERRORIST], counts[_:TEAM_CT]));
    for (new site; site < 2; site++)
        if (SiteReady(site, required))
            available[sites++] = site;

    if (!sites || !humans[_:TEAM_TERRORIST] || !humans[_:TEAM_CT] || TeamDMEnabled()
        || !ChooseRoundBombSpot(available, sites))
    {
        StopMatch();
        g_State = RETAKE_WAITING;
        g_VoteReadyAt = 0.0;
        client_print_color(0, print_team_default, "%s Матч остановлен. Нужны обе команды, свободные спауны и место для C4.", PREFIX);
        return HC_CONTINUE;
    }

    ApplyRetakeTransfers(transfers);
    if (g_SwapPending)
    {
        rg_swap_all_players();
        g_TSquad = 1 - g_TSquad;
        g_SwapPending = false;
    }

    g_Restarting = true;
    for (new id = 1; id <= MaxClients; id++)
    {
        g_Attached[id] = g_HEQueued[id] = false;
        remove_task(HE_RESERVE_TASK + id);
        if (IsPlaying(id))
            set_member(id, m_bNotKilled, false);
    }
    return HC_CONTINUE;
}

bool:CanRequestRetakeTransfer()
{
    return RETAKE_LOADOUT <= g_State <= RETAKE_BETWEEN;
}

TeamName:OtherRetakeSide(TeamName:team)
{
    return team == TEAM_TERRORIST ? TEAM_CT : TEAM_TERRORIST;
}

bool:CanBalanceRetake(const counts[3], const humans[3], TeamName:from, TeamName:to)
{
    return counts[_:from] > counts[_:to] && humans[_:from] > 1;
}

RequestRetakeTransfer(id)
{
    if (!CanRequestRetakeTransfer() || !IsPlaying(id, true))
        return;
    if (g_SwapPartner[id])
    {
        client_print_color(id, print_team_default, "%s Администратор уже запланировал ваш обмен.", PREFIX);
        return;
    }
    if (g_RequestedTransfer[id])
    {
        client_print_color(id, print_team_default, "%s Ваш переход уже запланирован на следующий раунд.", PREFIX);
        return;
    }

    new counts[3], humans[3];
    CountSides(counts);
    CountSides(humans, true);
    new TeamName:from = get_member(id, m_iTeam);
    if (!CanBalanceRetake(counts, humans, from, OtherRetakeSide(from)))
    {
        client_print_color(id, print_team_default, "%s Переход доступен из большего состава, если в нём остаётся реальный игрок.", PREFIX);
        return;
    }
    g_RequestedTransfer[id] = true;
    client_print_color(id, print_team_default, "%s Переход в другой состав запланирован на следующий раунд.", PREFIX);
}

public QueueAdminSwap(id, flags, command)
{
    if (!cmd_access(id, flags, command, 3))
        return PLUGIN_HANDLED;
    if (!CanRequestRetakeTransfer())
    {
        console_print(id, "[Перехват] Обмен доступен во время матча.");
        return PLUGIN_HANDLED;
    }

    new firstArg[MAX_NAME_LENGTH], secondArg[MAX_NAME_LENGTH];
    read_argv(1, firstArg, charsmax(firstArg));
    read_argv(2, secondArg, charsmax(secondArg));
    new targetFlags = CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF | CMDTARGET_NO_BOTS;
    new first = cmd_target(id, firstArg, targetFlags);
    new second = cmd_target(id, secondArg, targetFlags);
    if (!first || !second)
        return PLUGIN_HANDLED;
    if (!IsPlaying(first, true) || !IsPlaying(second, true)
        || get_member(first, m_iTeam) == get_member(second, m_iTeam))
    {
        console_print(id, "[Перехват] Выберите двух игроков из разных составов.");
        return PLUGIN_HANDLED;
    }
    if (g_SwapPartner[first] || g_SwapPartner[second])
    {
        console_print(id, "[Перехват] Для одного из игроков уже запланирован обмен.");
        return PLUGIN_HANDLED;
    }

    g_RequestedTransfer[first] = g_RequestedTransfer[second] = false;
    g_SwapPartner[first] = second;
    g_SwapPartner[second] = first;
    console_print(id, "[Перехват] Обмен запланирован на следующий раунд.");
    client_print_color(first, print_team_default, "%s Администратор запланировал ваш обмен на следующий раунд.", PREFIX);
    client_print_color(second, print_team_default, "%s Администратор запланировал ваш обмен на следующий раунд.", PREFIX);
    return PLUGIN_HANDLED;
}

PlanRetakeTransfers(counts[3], humans[3], TeamName:transfers[MAX_PLAYERS + 1])
{
    // A transfer can reverse a one-player difference. Do not bounce players back in the same round.
    new TeamName:larger = counts[_:TEAM_TERRORIST] > counts[_:TEAM_CT] ? TEAM_TERRORIST : TEAM_CT;
    for (new id = 1; id <= MaxClients; id++)
    {
        new partner = g_SwapPartner[id];
        if ((!g_RequestedTransfer[id] && !partner) || !IsPlaying(id, true))
            continue;
        new TeamName:from = get_member(id, m_iTeam);
        new TeamName:to = OtherRetakeSide(from);
        if (partner)
        {
            if (IsPlaying(partner, true) && get_member(partner, m_iTeam) == to)
                transfers[id] = to;
        }
        else if (g_RequestedTransfer[id] && from == larger && CanBalanceRetake(counts, humans, from, to))
        {
            transfers[id] = to;
            counts[_:from]--;
            counts[_:to]++;
            humans[_:from]--;
            humans[_:to]++;
        }
    }
}

ApplyRetakeTransfers(const TeamName:transfers[MAX_PLAYERS + 1])
{
    for (new id = 1; id <= MaxClients; id++)
    {
        new TeamName:team = transfers[id];
        if (team != TEAM_UNASSIGNED)
        {
            rg_set_user_team(id, team, .check_win_conditions = false);
            UpdateRetakeSquad(id, 1 + (team == TEAM_TERRORIST ? g_TSquad : 1 - g_TSquad));
            client_print_color(id, print_team_default, "%s Вы перешли в другой состав.", PREFIX);
        }
        else if ((g_RequestedTransfer[id] || g_SwapPartner[id]) && is_user_connected(id))
            client_print_color(id, print_team_default, "%s Переход отменён: составы изменились.", PREFIX);
    }
    ClearRetakeTransfers();
}

ClearRetakeTransfers()
{
    arrayset(g_RequestedTransfer, false, sizeof g_RequestedTransfer);
    arrayset(g_SwapPartner, 0, sizeof g_SwapPartner);
}

bool:ChooseRoundBombSpot(const sites[], count)
{
    new first = random(count);
    for (new i; i < count; i++)
    {
        new site = sites[(first + i) % count], target = g_SiteTarget[site];
        if (FindBombSpot(target, g_RoundBombOrigin))
        {
            g_Site = site;
            g_RoundBombTarget = target;
            return true;
        }
    }
    return false;
}

public AfterRestart()
{
    if (!g_Restarting)
        return;
    g_Restarting = false;

    new tPlayers[MAX_PLAYERS], ctPlayers[MAX_PLAYERS], tCount, ctCount;
    for (new id = 1; id <= MaxClients; id++)
        if (IsPlaying(id) && is_user_alive(id))
        {
            if (get_member(id, m_iTeam) == TEAM_TERRORIST)
                tPlayers[tCount++] = id;
            else
                ctPlayers[ctCount++] = id;
        }

    if (!tCount || !ctCount)
    {
        StopMatch();
        g_State = RETAKE_WAITING;
        g_VoteReadyAt = 0.0;
        return;
    }

    g_RoundNumber++;
    new interval = get_pcvar_num(g_PistolInterval);
    g_PistolRound = interval > 0 && g_RoundNumber % interval == 0;
    g_SmgRound = !g_PistolRound && random_num(1, 100) <= get_pcvar_num(g_SmgChance);

    EquipSide(tPlayers, tCount, TEAM_TERRORIST);
    EquipSide(ctPlayers, ctCount, TEAM_CT);

    g_State = RETAKE_STARTING;
    UpdateScoreboard();
}

public BeginRoundPreparation()
{
    if (g_State != RETAKE_STARTING)
        return;
    if (g_PistolRound)
    {
        StartBombRound();
        return;
    }

    g_State = RETAKE_LOADOUT;
    g_LoadoutUntil = get_gametime() + LOADOUT_SECONDS;
    for (new id = 1; id <= MaxClients; id++)
        if (g_Attached[id] && is_user_alive(id) && IsPlaying(id))
        {
            DrawLoadoutOffer(id);
            if (is_user_bot(id))
                GiveLoadout(id, 0);
        }
    if (!HasPendingLoadouts())
        StartBombRound();
}

DrawLoadoutOffer(id)
{
    new pool[sizeof LOADOUT_WEAPONS], count, index, menu[256], len;
    for (new i; i < AWP_INDEX; i++)
        if (LOADOUT_WEAPONS[i][IS_SMG] == g_SmgRound)
            pool[count++] = i;
    for (new i; i < LOADOUT_CHOICES; i++)
    {
        index = random_num(i, count - 1);
        g_LoadoutOffers[id][i] = pool[index];
        pool[index] = pool[i];
    }
    // Roll for a visible slot so the pool size cannot dilute the configured chance.
    if (!g_SmgRound && random_num(1, 100) <= get_pcvar_num(g_AwpChance))
        g_LoadoutOffers[id][random(LOADOUT_CHOICES)] = AWP_INDEX;

    g_LoadoutPending[id] = true;
    if (!is_user_bot(id))
    {
        len = formatex(menu, charsmax(menu), "\yПерехват \w| Выбери %s за 5 секунд^n",
            g_SmgRound ? "ПП" : "комплект");
        for (new i; i < LOADOUT_CHOICES; i++)
            len += formatex(menu[len], charsmax(menu) - len, "^n\w%d. %s%s",
                i + 1, LOADOUT_WEAPONS[g_LoadoutOffers[id][i]][WEAPON_LABEL], g_SmgRound ? "" : " + Deagle");
        show_menu(id, (1 << LOADOUT_CHOICES) - 1, menu, floatround(LOADOUT_SECONDS), LOADOUT_MENU);
    }
}

public ChooseLoadout(id, key)
{
    if (g_State == RETAKE_LOADOUT && g_LoadoutPending[id] && IsPlaying(id, true)
        && is_user_alive(id) && 0 <= key < LOADOUT_CHOICES && get_gametime() < g_LoadoutUntil)
    {
        GiveLoadout(id, key);
        if (!HasPendingLoadouts())
            StartBombRound();
    }
    return PLUGIN_HANDLED;
}

bool:HasPendingLoadouts()
{
    for (new id = 1; id <= MaxClients; id++)
        if (g_LoadoutPending[id] && IsPlaying(id, true) && is_user_alive(id))
            return true;
    return false;
}

GiveLoadout(id, choice)
{
    GiveWeapon(id, LOADOUT_WEAPONS[g_LoadoutOffers[id][choice]][WEAPON_CLASSNAME]);
    if (!g_SmgRound)
        GiveWeapon(id, "weapon_deagle");
    CloseLoadout(id);
}

CloseLoadout(id)
{
    if (!g_LoadoutPending[id])
        return;
    g_LoadoutPending[id] = false;
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id))
        return;
    new menu, keys;
    get_user_menu(id, menu, keys);
    if (menu == g_LoadoutMenu)
        show_menu(id, 0, "^n", 1);
}

ClearLoadouts()
{
    for (new id = 1; id <= MaxClients; id++)
        CloseLoadout(id);
}

FinishLoadouts()
{
    for (new id = 1; id <= MaxClients; id++)
        if (g_LoadoutPending[id])
        {
            if (IsPlaying(id, true) && is_user_alive(id))
                GiveLoadout(id, 0);
            else
                CloseLoadout(id);
        }
    StartBombRound();
}

StartBombRound()
{
    ClearLoadouts();
    new Float:angles[3];
    angles[1] = random_float(0.0, 360.0);
    // Round restart can restore breakable props inside the bombsite.
    new bomb;
    if (FindBombSpot(g_RoundBombTarget, g_RoundBombOrigin, true))
        bomb = rg_plant_bomb(0, g_RoundBombOrigin, angles);
    if (bomb <= 0)
    {
        log_amx("Could not plant C4 on %s, site %c.", g_Map, 'A' + g_Site);
        StopMatch();
        rg_round_end(3.0, WINSTATUS_DRAW, ROUND_END_DRAW, .trigger = true);
        return;
    }
    // ReGameDLL dereferences the planter when a bomb has a linked target.
    // Trigger the site separately after the ownerless bomb explodes.
    set_member_game(m_bBombDropped, false);
    g_BombUntil = get_member(bomb, m_Grenade_flC4Blow);
    g_MatchBomb = bomb;
    g_StatsStarted = true;
    g_State = RETAKE_LIVE;
    if (g_BombDropMsg)
    {
        message_begin(MSG_ALL, g_BombDropMsg);
        for (new axis; axis < 3; axis++)
            engfunc(EngFunc_WriteCoord, g_RoundBombOrigin[axis]);
        write_byte(BOMB_PLANTED);
        message_end();
    }
    engfunc(EngFunc_EmitSound, bomb, CHAN_WEAPON, PLANT_SOUND, VOL_NORM, ATTN_NORM, 0, PITCH_NORM);
    set_dhudmessage(235, 231, 210, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 2.5, 0.0, 0.0);
    show_dhudmessage(0, "C4 установлена на точке %c", 'A' + g_Site);
    if (g_RoundNumber == 1)
    {
        new ignored;
        ExecuteForward(g_StartedForward, ignored, g_Goal);
    }
}

public BeforeRespawn(id)
{
    return MatchActive() && !g_Restarting ? HC_SUPERCEDE : HC_CONTINUE;
}

public BeforeChooseTeam(id, MenuChooseTeam:slot)
{
    if (!MatchActive() || slot == MenuChoose_Spec || is_user_bot(id))
        return HC_CONTINUE;

    if (IsPlaying(id))
    {
        new MenuChooseTeam:current = get_member(id, m_iTeam) == TEAM_TERRORIST ? MenuChoose_T : MenuChoose_CT;
        if (slot == current)
            return HC_CONTINUE;
        if (slot == MenuChoose_T || slot == MenuChoose_CT)
            RequestRetakeTransfer(id);
        else
            client_print_color(id, print_team_default, "%s Выберите сторону другого состава, чтобы запросить переход.", PREFIX);
        SetHookChainReturn(ATYPE_INTEGER, 0);
        return HC_SUPERCEDE;
    }

    if (!g_PlayerSquad[id])
        RestoreRetakeSquad(id);
    new MenuChooseTeam:assigned;
    if (g_PlayerSquad[id])
        assigned = g_PlayerSquad[id] - 1 == g_TSquad ? MenuChoose_T : MenuChoose_CT;
    new counts[3], capacity = max(SiteCapacity(0), SiteCapacity(1));
    CountSides(counts);
    if (!assigned)
    {
        assigned = slot;
        if (slot != MenuChoose_T && slot != MenuChoose_CT)
            assigned = counts[_:TEAM_TERRORIST] <= counts[_:TEAM_CT] ? MenuChoose_T : MenuChoose_CT;
    }

    new TeamName:team = assigned == MenuChoose_T ? TEAM_TERRORIST : TEAM_CT;
    if (counts[_:team] < capacity)
    {
        SetHookChainArg(2, ATYPE_INTEGER, assigned);
        return HC_CONTINUE;
    }
    client_print_color(id, print_team_default, "%s У этой стороны заняты все настроенные точки.", PREFIX);
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

EquipSide(const players[], count, TeamName:team)
{
    new indices[MAX_POINTS], size;
    for (new i; i < g_PointCount; i++)
        if (g_Points[i][POINT_TEAM] == _:team && g_Points[i][POINT_SITE] == g_Site)
            indices[size++] = i;

    for (new i; i < count; i++)
    {
        new selected = random_num(i, size - 1), point = indices[selected], id = players[i];
        indices[selected] = indices[i];
        SetSpawnPosition(id, point);
        g_Attached[id] = true;
        g_PlayerSquad[id] = (team == TEAM_TERRORIST ? g_TSquad : 1 - g_TSquad) + 1;
        new auth[35];
        get_user_authid(id, auth, charsmax(auth));
        TrackRetakePlayer(id, auth);
        rg_remove_all_items(id);
        rg_give_item(id, "weapon_knife");
        if (g_PistolRound)
            GiveWeapon(id, team == TEAM_CT ? "weapon_usp" : "weapon_glock18");
        rg_give_defusekit(id, team == TEAM_CT);
        rg_set_user_armor(id, g_PistolRound ? 0 : 100, g_PistolRound ? ARMOR_NONE : ARMOR_VESTHELM);
    }

    GiveGrenade(players[random(count)], "weapon_flashbang", WEAPON_FLASHBANG);
    GiveGrenade(players[random(count)], "weapon_flashbang", WEAPON_FLASHBANG);
    GiveGrenade(players[random(count)], "weapon_smokegrenade", WEAPON_SMOKEGRENADE);
    new first = random(count);
    GiveGrenade(players[first], "weapon_hegrenade", WEAPON_HEGRENADE);
    if (count > 1)
        GiveGrenade(players[(first + random_num(1, count - 1)) % count], "weapon_hegrenade", WEAPON_HEGRENADE);
    else
        g_HEQueued[players[first]] = true;
}

GiveWeapon(id, const weapon[])
{
    if (weapon[0] && rg_give_item(id, weapon) > 0)
        rg_set_user_bpammo(id, WeaponIdType:get_weaponid(weapon), 90);
}

GiveGrenade(id, const name[], WeaponIdType:weapon)
{
    new ammo = rg_get_user_bpammo(id, weapon);
    if (!ammo)
        rg_give_item(id, name);
    else
        rg_set_user_bpammo(id, weapon, ammo + 1);
}

SetSpawnPosition(id, point)
{
    new Float:angles[3], Float:velocity[3];
    angles[0] = g_Points[point][POINT_ANGLES][0];
    angles[1] = g_Points[point][POINT_ANGLES][1];
    set_entvar(id, var_velocity, velocity);
    engfunc(EngFunc_SetOrigin, id, g_Points[point][POINT_ORIGIN]);
    set_entvar(id, var_angles, angles);
    set_entvar(id, var_v_angle, angles);
    set_entvar(id, var_fixangle, 1);
}

public AfterThrowHE(id, Float:origin[3], Float:velocity[3], Float:delay, team, event)
{
    if (g_State != RETAKE_LIVE || id < 1 || id > MaxClients || !g_HEQueued[id]
        || GetHookChainReturn(ATYPE_INTEGER) <= 0)
        return;
    g_HEQueued[id] = false;
    // The engine decrements the departing grenade's ammo after creating it.
    set_task(0.2, "GiveReservedHE", HE_RESERVE_TASK + id);
}

public GiveReservedHE(task)
{
    new id = task - HE_RESERVE_TASK;
    if (g_State == RETAKE_LIVE && is_user_alive(id) && g_Attached[id]
        && !rg_get_user_bpammo(id, WEAPON_HEGRENADE))
        rg_give_item(id, "weapon_hegrenade");
}

public PlayerCommand(id, command, seed)
{
    if (!is_user_alive(id))
        return FMRES_IGNORED;

    if (VotePresentationActive() || g_State == RETAKE_RESULT || g_State == RETAKE_STARTING || g_State == RETAKE_LOADOUT)
    {
        set_uc(command, UC_ForwardMove, 0.0);
        set_uc(command, UC_SideMove, 0.0);
        set_uc(command, UC_UpMove, 0.0);
        set_uc(command, UC_Buttons, 0);
        set_uc(command, UC_Impulse, 0);
        new Float:velocity[3];
        set_entvar(id, var_velocity, velocity);
        return FMRES_HANDLED;
    }

    return FMRES_IGNORED;
}

public BeforeDamage()
{
    if (!VotePresentationActive() && g_State != RETAKE_RESULT && g_State != RETAKE_STARTING && g_State != RETAKE_LOADOUT)
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public AfterRoundEnd(WinStatus:status, ScenarioEventEndRound:event, Float:delay)
{
    if (g_State < RETAKE_STARTING || g_State > RETAKE_LIVE
        || event <= ROUND_NONE || event >= ROUND_GAME_COMMENCE || !GetHookChainReturn(ATYPE_BOOL))
        return;

    ClearLoadouts();
    g_State = RETAKE_BETWEEN;
    g_SwapPending = true;
    if (status != WINSTATUS_CTS && status != WINSTATUS_TERRORISTS)
        return;

    new winner = status == WINSTATUS_TERRORISTS ? g_TSquad : 1 - g_TSquad;
    g_Wins[winner]++;
    UpdateScoreboard();
    if (g_Wins[winner] >= g_Goal)
        FinishMatch(winner);
}

UpdateScoreboard()
{
    rg_update_teamscores(g_Wins[1 - g_TSquad], g_Wins[g_TSquad], false);
}

ShowMatchHud()
{
    static previousState, Float:nextRefresh;
    new status[90], Float:now = get_gametime();
    if (g_State == previousState && now < nextRefresh)
        return;
    previousState = g_State;
    nextRefresh = now + 0.5;
    if (g_State == RETAKE_LOADOUT)
        formatex(status, charsmax(status), "Выбор оружия %d с", max(0, floatround(g_LoadoutUntil - get_gametime(), floatround_ceil)));
    else if (g_State == RETAKE_LIVE)
        formatex(status, charsmax(status), "C4 %d с", max(0, floatround(g_BombUntil - get_gametime(), floatround_ceil)));
    else
        copy(status, charsmax(status), "Раунд завершён");

    set_hudmessage(235, 231, 210, -1.0, INCOM_MODE_HUD_Y, 0, 0.0, 1.0, 0.0, 0.0, HUD_MODE);
    show_hudmessage(0, "Перехват%s | Плент %c | %s^nСостав 1 (%s)  %d:%d  Состав 2 (%s) | До %d",
        g_PistolRound ? " • Пистолетный раунд" : (g_SmgRound ? " • ПП-раунд" : ""),
        'A' + g_Site, status, g_TSquad == 0 ? "T" : "CT", g_Wins[0], g_Wins[1],
        g_TSquad == 0 ? "CT" : "T", g_Goal);
}

FinishMatch(winner)
{
    SaveRetakeStats(winner);
    ClearRetakeTransfers();
    g_State = RETAKE_RESULT;
    g_ResultUntil = get_gametime() + 6.0;
    g_NextMapCheck = g_ResultUntil;
    g_NextMap[0] = 0;
    get_cvar_string("amx_nextmap", g_NextMap, charsmax(g_NextMap));
    ClearIncomHud(0, HUD_MODE);
    new ignored;
    // Let the scheduler hold the original limit through the vote and restore it on extension.
    ReleaseMapTimeLimit();
    ExecuteForward(g_ResultForward, ignored);

    new motd[624];
    formatex(motd, charsmax(motd),
        "<meta charset=utf-8><body bgcolor=#10182b text=#e8f2ff style=^"text-align:center;font-family:Verdana^"><p>ПЕРЕХВАТ</p><h1 style=^"color:#ffd55d^">Состав %d победил</h1><h2>%d : %d</h2><p>Состав 1 — Состав 2</p><p>Победители играли за %s в последнем раунде.</p></body>",
        winner + 1, g_Wins[0], g_Wins[1], winner == g_TSquad ? "T" : "CT");
    for (new id = 1; id <= MaxClients; id++)
        if (is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id))
            show_motd(id, motd, "Итоги «Перехвата»");
}

AdvanceAfterResult(Float:now)
{
    if (now < g_NextMapCheck)
        return;
    g_NextMapCheck = now + 3.0;
    if (is_vote_started())
        return;
    if (is_vote_finished() && is_map_valid(g_NextMap) && !equali(g_NextMap, g_Map))
    {
        server_cmd("changelevel ^"%s^"", g_NextMap);
        return;
    }
    mapm_start_vote(VOTE_BY_CMD);
}

public mapm_vote_finished(const map[], type, totalVotes)
{
    if (g_State == RETAKE_RESULT && is_vote_finished() && !equali(map, g_Map) && is_map_valid(map))
        copy(g_NextMap, charsmax(g_NextMap), map);
}

public mapm_prepare_votelist(type)
{
    if (VotePresentationActive())
        CancelVote();
}

public mapm_map_extended()
{
    if (g_State == RETAKE_RESULT)
        set_task(floatmax(0.1, g_ResultUntil - get_gametime()), "RestartAfterExtension");
}

public mapm_intermission_delay()
{
    return g_State == RETAKE_RESULT
        ? max(0, floatround(g_ResultUntil - get_gametime(), floatround_ceil)) : 0;
}

public RestartAfterExtension()
{
    if (g_Intermission || g_State != RETAKE_RESULT)
        return;
    StopMatch();
    g_State = RETAKE_WAITING;
    g_VoteReadyAt = 0.0;
    rg_restart_round();
}

public MapIntermission()
{
    SaveRetakeStats();
    g_Intermission = true;
    ClearLoadouts();
    if (VotePresentationActive())
        CancelVote();
}

public server_changelevel(map[])
{
    SaveRetakeStats();
}

public AddPoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 3))
        return PLUGIN_HANDLED;
    if (!is_user_alive(id) || !(get_entvar(id, var_flags) & FL_ONGROUND) || (get_entvar(id, var_flags) & FL_DUCKING))
    {
        console_print(id, "[Перехват] Встаньте на пол в полный рост.");
        return PLUGIN_HANDLED;
    }

    new siteText[8], teamText[8], point[SpawnPoint];
    read_argv(1, siteText, charsmax(siteText));
    read_argv(2, teamText, charsmax(teamText));
    if (!ReadGroup(siteText, teamText, point))
    {
        console_print(id, "amx_retake_spawn_add <A|B> <T|CT>");
        return PLUGIN_HANDLED;
    }
    if (g_PointCount >= MAX_POINTS)
    {
        console_print(id, "[Перехват] Лимит точек на карте: %d.", MAX_POINTS);
        return PLUGIN_HANDLED;
    }

    get_entvar(id, var_origin, point[POINT_ORIGIN]);
    get_entvar(id, var_v_angle, point[POINT_ANGLES]);
    for (new i; i < g_PointCount; i++)
        if (g_Points[i][POINT_SITE] == point[POINT_SITE] && PointsOverlap(g_Points[i], point))
        {
            console_print(id, "[Перехват] Слишком близко к точке #%d.", i + 1);
            return PLUGIN_HANDLED;
        }

    g_Points[g_PointCount++] = point;
    if (!SavePoints())
    {
        g_PointCount--;
        console_print(id, "[Перехват] Не удалось сохранить точку.");
        return PLUGIN_HANDLED;
    }
    UpdateSiteTargets();
    console_print(id, "[Перехват] Точка #%d добавлена. Плент %c, сторона %s.",
        g_PointCount, 'A' + point[POINT_SITE], teamText);
    return PLUGIN_HANDLED;
}

public RemovePoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 2))
        return PLUGIN_HANDLED;
    new value[12], point[SpawnPoint];
    read_argv(1, value, charsmax(value));
    new index = str_to_num(value) - 1;
    if (index < 0 || index >= g_PointCount || !is_str_num(value))
    {
        console_print(id, "[Перехват] Такой точки нет. Номера показывает amx_retake_spawn_show.");
        return PLUGIN_HANDLED;
    }

    point = g_Points[index];
    for (new i = index; i < g_PointCount - 1; i++)
        g_Points[i] = g_Points[i + 1];
    g_PointCount--;
    if (!SavePoints())
    {
        for (new i = g_PointCount; i > index; i--)
            g_Points[i] = g_Points[i - 1];
        g_Points[index] = point;
        g_PointCount++;
        console_print(id, "[Перехват] Не удалось сохранить список.");
        return PLUGIN_HANDLED;
    }
    UpdateSiteTargets();
    console_print(id, "[Перехват] Точка #%d удалена.", index + 1);
    return PLUGIN_HANDLED;
}

public TogglePoints(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1))
        return PLUGIN_HANDLED;
    if (id)
        g_Show[id] = !g_Show[id];
    if (!id || g_Show[id])
    {
        for (new i; i < g_PointCount; i++)
            console_print(id, "#%d  %c %s  (%.1f, %.1f, %.1f)",
                i + 1, 'A' + g_Points[i][POINT_SITE],
                g_Points[i][POINT_TEAM] == _:TEAM_TERRORIST ? "T" : "CT",
                g_Points[i][POINT_ORIGIN][0], g_Points[i][POINT_ORIGIN][1], g_Points[i][POINT_ORIGIN][2]);
        console_print(id, "A: %s    B: %s", SiteReady(0, MIN_POINTS) ? "готов" : "не готов",
            SiteReady(1, MIN_POINTS) ? "готов" : "не готов");
    }
    return PLUGIN_HANDLED;
}

public ShowPoints()
{
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!g_Show[id] || !is_user_connected(id))
            continue;
        new Float:view[3];
        get_entvar(id, var_origin, view);
        for (new i; i < g_PointCount; i++)
            if (get_distance_f(view, g_Points[i][POINT_ORIGIN]) < 1000.0)
                RenderPoint(id, i);
    }
}

RenderPoint(id, index)
{
    new Float:bottom[3], Float:top[3], Float:direction[3];
    // The Windows AMXX JIT can misread an enum subarray in a whole-array assignment.
    for (new axis; axis < 3; axis++)
        bottom[axis] = top[axis] = direction[axis] = g_Points[index][POINT_ORIGIN][axis];
    bottom[2] -= 32.0;
    top[2] += 18.0;
    direction[2] = top[2];
    direction[0] += 40.0 * floatcos(g_Points[index][POINT_ANGLES][1], degrees);
    direction[1] += 40.0 * floatsin(g_Points[index][POINT_ANGLES][1], degrees);
    new bool:isCT = g_Points[index][POINT_TEAM] == _:TEAM_CT;
    PointBeam(id, bottom, top, isCT);
    PointBeam(id, top, direction, isCT);
}

PointBeam(id, const Float:start[3], const Float:end[3], bool:isCT)
{
    message_begin(MSG_ONE_UNRELIABLE, SVC_TEMPENTITY, _, id);
    write_byte(TE_BEAMPOINTS);
    engfunc(EngFunc_WriteCoord, start[0]);
    engfunc(EngFunc_WriteCoord, start[1]);
    engfunc(EngFunc_WriteCoord, start[2]);
    engfunc(EngFunc_WriteCoord, end[0]);
    engfunc(EngFunc_WriteCoord, end[1]);
    engfunc(EngFunc_WriteCoord, end[2]);
    write_short(g_SpawnBeam);
    write_byte(0);
    write_byte(0);
    write_byte(10);
    write_byte(5);
    write_byte(0);
    write_byte(isCT ? 55 : 255);
    write_byte(isCT ? 145 : 65);
    write_byte(isCT ? 255 : 45);
    write_byte(230);
    write_byte(0);
    message_end();
}

bool:PointsOverlap(const first[SpawnPoint], const second[SpawnPoint])
{
    return floatabs(first[POINT_ORIGIN][0] - second[POINT_ORIGIN][0]) < 34.0
        && floatabs(first[POINT_ORIGIN][1] - second[POINT_ORIGIN][1]) < 34.0
        && floatabs(first[POINT_ORIGIN][2] - second[POINT_ORIGIN][2]) < 74.0;
}

bool:ReadGroup(const site[], const team[], point[SpawnPoint])
{
    if (!equali(site, "A") && !equali(site, "B"))
        return false;
    if (!equali(team, "T") && !equali(team, "CT"))
        return false;
    point[POINT_SITE] = equali(site, "B");
    point[POINT_TEAM] = equali(team, "CT") ? (_:TEAM_CT) : (_:TEAM_TERRORIST);
    return true;
}

LoadPoints()
{
    new file = fopen(g_File, "rt");
    if (!file)
        return;

    new line[160], site[8], team[8], x[20], y[20], z[20], pitch[20], yaw[20], point[SpawnPoint];
    while (g_PointCount < MAX_POINTS && fgets(file, line, charsmax(line)))
    {
        trim(line);
        if (!line[0] || line[0] == ';')
            continue;
        if (parse(line, site, charsmax(site), team, charsmax(team), x, charsmax(x), y, charsmax(y),
            z, charsmax(z), pitch, charsmax(pitch), yaw, charsmax(yaw)) != 7 || !ReadGroup(site, team, point))
            continue;

        point[POINT_ORIGIN][0] = str_to_float(x);
        point[POINT_ORIGIN][1] = str_to_float(y);
        point[POINT_ORIGIN][2] = str_to_float(z);
        point[POINT_ANGLES][0] = str_to_float(pitch);
        point[POINT_ANGLES][1] = str_to_float(yaw);
        new bool:overlaps;
        for (new i; i < g_PointCount; i++)
            if (g_Points[i][POINT_SITE] == point[POINT_SITE] && PointsOverlap(g_Points[i], point))
                overlaps = true;
        if (!overlaps)
            g_Points[g_PointCount++] = point;
    }
    fclose(file);
}

bool:SavePoints()
{
    if (!dir_exists(g_Directory))
        mkdir(g_Directory);
    new temporary[232], backup[232];
    formatex(temporary, charsmax(temporary), "%s.tmp", g_File);
    formatex(backup, charsmax(backup), "%s.bak", g_File);
    new file = fopen(temporary, "wt");
    if (!file)
        return false;

    fprintf(file, "; Точки «Перехвата». Плент T|CT x y z наклон поворот^n");
    for (new i; i < g_PointCount; i++)
        fprintf(file, "%c %s %.3f %.3f %.3f %.3f %.3f^n", 'A' + g_Points[i][POINT_SITE],
            g_Points[i][POINT_TEAM] == _:TEAM_TERRORIST ? "T" : "CT",
            g_Points[i][POINT_ORIGIN][0], g_Points[i][POINT_ORIGIN][1], g_Points[i][POINT_ORIGIN][2],
            g_Points[i][POINT_ANGLES][0], g_Points[i][POINT_ANGLES][1]);
    fclose(file);

    new bool:hadFile = file_exists(g_File) != 0;
    if (hadFile && !rename_file(g_File, backup, 1))
    {
        delete_file(temporary);
        return false;
    }
    if (rename_file(temporary, g_File, 1))
    {
        if (hadFile)
            delete_file(backup);
        return true;
    }
    if (hadFile && !rename_file(backup, g_File, 1))
        log_amx("Could not restore the previous retake spawn file: %s", backup);
    delete_file(temporary);
    return false;
}
