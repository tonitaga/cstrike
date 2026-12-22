#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <reapi>
#include <map_manager>
#include <incom_teamdm_shooting>

#define VOTE_MENU "INCOM Retake Vote"
#define PREFIX "^4[Ретейк]^1"

const MAX_POINTS = 128;
const MAX_BOMB_TARGETS = 32;
const MIN_POINTS = 3;
const HE_RESERVE_TASK = 12400;

enum _:RetakeState
{
    RETAKE_WAITING,
    RETAKE_VOTE_MODE,
    RETAKE_VOTE_GOAL,
    RETAKE_CLASSIC,
    RETAKE_MEAT,
    RETAKE_STARTING,
    RETAKE_PLANT,
    RETAKE_LIVE,
    RETAKE_BETWEEN,
    RETAKE_RESULT
};

enum _:DeMode
{
    DE_MODE_CLASSIC,
    DE_MODE_RETAKE,
    DE_MODE_MEAT
};

enum _:SpawnPoint
{
    POINT_SITE,
    POINT_TEAM,
    Float:POINT_ORIGIN[3],
    Float:POINT_ANGLES[3]
};

new const GOALS[] = {10, 15, 20};
new const DE_MODE_NAMES[][] = {"Обычная игра", "Ретейк", "Мясорубка"};
new const ROUND_CVARS[][] =
{
    "mp_freezetime", "mp_buytime", "mp_autoteambalance", "mp_limitteams",
    "mp_roundrespawn_time", "mp_maxrounds", "mp_winlimit", "mp_c4timer",
    "mp_plant_c4_anywhere", "mp_give_player_c4"
};
new const ROUND_VALUES[][] = {"0", "0", "0", "0", "0", "0", "0", "35", "0", "0"};
new const T_PISTOLS[][] = {"weapon_glock18", "weapon_deagle", "weapon_glock18"};
new const CT_PISTOLS[][] = {"weapon_usp", "weapon_deagle", "weapon_usp"};
new const T_PRIMARY[][] = {"weapon_ak47", "", "weapon_awp"};
new const CT_PRIMARY[][] = {"weapon_m4a1", "", "weapon_awp"};

new g_State, g_Site, g_Goal, g_Wins[2], g_TSquad, g_RoundNumber, g_Hud, g_ResultForward;
new g_PlantSeconds, g_VoteSeconds, g_VoteDelay, g_MinPlayers, g_C4Seconds, g_TeamDM;
new g_VoteMenu, g_Ballots[MAX_PLAYERS + 1], g_LastVoteSecond, Float:g_VoteReadyAt, Float:g_VoteUntil;
new g_ModeMask, g_ModeChoices[sizeof DE_MODE_NAMES], g_ModeChoiceCount;
new Float:g_PlantUntil, Float:g_BombUntil, Float:g_ResultUntil, Float:g_NextMapCheck;
new bool:g_MapEligible, bool:g_Intermission, bool:g_SwapPending, bool:g_SettingsSaved;
new bool:g_Show[MAX_PLAYERS + 1], bool:g_HEQueued[MAX_PLAYERS + 1];
new bool:g_Attached[MAX_PLAYERS + 1], bool:g_Restarting, g_SpawnBeam;
new g_PlayerSquad[MAX_PLAYERS + 1], g_PreviousMaxRounds, g_PreviousWinLimit;
new g_MapTimeLimit, Float:g_PreviousMapLimit, Float:g_MapLimitHeldAt;
new bool:g_MapLimitHeld;
new g_ChangedCvars[sizeof ROUND_CVARS], g_PreviousValues[sizeof ROUND_CVARS][24];
new g_Points[MAX_POINTS][SpawnPoint], g_PointCount;
new g_BombTargetCount, g_SiteTarget[2], g_RoundBombTarget;
new Float:g_TargetMin[MAX_BOMB_TARGETS][3], Float:g_TargetMax[MAX_BOMB_TARGETS][3];
new g_Map[64], g_Directory[144], g_File[224], g_NextMap[64];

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
        g_SpawnBeam = precache_model("sprites/laserbeam.spr");
}

public plugin_init()
{
    register_plugin("INCOM Retake", "1.0", "Tonitaga");
    if (!g_MapEligible)
        return;

    g_PlantSeconds = register_cvar("incom_retake_plant_seconds", "10");
    g_C4Seconds = register_cvar("incom_retake_c4_seconds", "35");
    g_MinPlayers = register_cvar("incom_retake_min_players", "2");
    g_VoteDelay = register_cvar("incom_retake_vote_delay", "30");
    g_VoteSeconds = register_cvar("incom_retake_vote_seconds", "10");
    g_Hud = CreateHudSyncObj();
    g_ResultForward = CreateMultiForward("incom_retake_match_won", ET_IGNORE);

    g_VoteMenu = register_menuid(VOTE_MENU);
    register_menucmd(g_VoteMenu, (1 << 0) | (1 << 1) | (1 << 2), "VoteHandler");
    register_concmd("amx_retake_spawn_add", "AddPoint", ADMIN_CFG, "<A|B> <T|CT>");
    register_concmd("amx_retake_spawn_remove", "RemovePoint", ADMIN_CFG, "<номер>");
    register_concmd("amx_retake_spawn_show", "TogglePoints", ADMIN_CFG, "- показать или скрыть точки");

    RegisterHookChain(RG_CSGameRules_RestartRound, "BeforeRestart");
    RegisterHookChain(RG_CSGameRules_RestartRound, "AfterRestart", true);
    RegisterHookChain(RG_CSGameRules_OnRoundFreezeEnd, "BeginPlantWindow", true);
    RegisterHookChain(RG_CBasePlayer_RoundRespawn, "BeforeRespawn");
    RegisterHookChain(RG_HandleMenu_ChooseTeam, "BeforeChooseTeam");
    RegisterHookChain(RG_RoundEnd, "AfterRoundEnd", true);
    RegisterHookChain(RG_PlantBomb, "AfterPlant", true);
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
    ReadBombTargets("info_bomb_target", false);
    UpdateSiteTargets();
}

public plugin_end()
{
    RestoreSettings();
    if (g_MapEligible)
        DestroyForward(g_ResultForward);
}

public client_disconnected(id)
{
    g_Ballots[id] = 0;
    g_PlayerSquad[id] = 0;
    g_Show[id] = g_HEQueued[id] = g_Attached[id] = false;
    remove_task(HE_RESERVE_TASK + id);
}

bool:MatchActive()
{
    return g_State >= RETAKE_STARTING;
}

bool:Voting()
{
    return g_State == RETAKE_VOTE_MODE || g_State == RETAKE_VOTE_GOAL;
}

bool:TeamDMEnabled()
{
    return g_TeamDM && get_pcvar_num(g_TeamDM) != 0;
}

bool:IsPlaying(id, bool:humansOnly = false)
{
    if (!is_user_connected(id) || is_user_hltv(id) || (humansOnly && is_user_bot(id)))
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
    if (g_SiteTarget[site] < 0 || g_SiteTarget[site] == g_SiteTarget[1 - site])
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

AvailableModes()
{
    if (TeamDMEnabled())
        return 0;

    new counts[3];
    CountSides(counts, true);
    if (counts[_:TEAM_TERRORIST] + counts[_:TEAM_CT] < clamp(get_pcvar_num(g_MinPlayers), 2, MaxClients))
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
        modes |= 1 << DE_MODE_MEAT;
    return modes ? modes | (1 << DE_MODE_CLASSIC) : 0;
}

bool:VoteStillAvailable()
{
    if (is_vote_started() || is_vote_finished())
        return false;
    new modes = AvailableModes();
    return g_State == RETAKE_VOTE_GOAL ? (modes & (1 << DE_MODE_RETAKE)) != 0 : modes == g_ModeMask;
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
            g_VoteReadyAt = 0.0;
        else if (g_VoteReadyAt == 0.0)
            g_VoteReadyAt = now + float(max(1, get_pcvar_num(g_VoteDelay)));
        else if (now >= g_VoteReadyAt)
            OpenVote(RETAKE_VOTE_MODE, modes);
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
    else if (g_State == RETAKE_PLANT || g_State == RETAKE_LIVE || g_State == RETAKE_BETWEEN)
    {
        if (g_State == RETAKE_PLANT && now >= g_PlantUntil)
            PlantExpired();
        ShowMatchHud();
    }
}

OpenVote(nextStage, modes = 0)
{
    g_State = nextStage;
    if (nextStage == RETAKE_VOTE_MODE)
    {
        g_ModeMask = modes;
        g_ModeChoiceCount = 0;
        for (new mode; mode < sizeof DE_MODE_NAMES; mode++)
            if (modes & (1 << mode))
                g_ModeChoices[g_ModeChoiceCount++] = mode;
    }
    arrayset(g_Ballots, 0, sizeof g_Ballots);
    g_VoteUntil = get_gametime() + float(clamp(get_pcvar_num(g_VoteSeconds), 3, 60));
    DrawVote();
}

CancelVote()
{
    CloseVote();
    g_State = RETAKE_WAITING;
    g_VoteReadyAt = 0.0;
}

GetVotes(votes[4])
{
    new total;
    arrayset(votes, 0, 4);
    for (new id = 1; id <= MaxClients; id++)
        if (IsPlaying(id, true) && g_Ballots[id])
        {
            votes[g_Ballots[id]]++;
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
    new votes[4], total = max(1, GetVotes(votes));
    new left = max(1, floatround(g_VoteUntil - get_gametime(), floatround_ceil));
    g_LastVoteSecond = left;
    new body[320], len, slots;
    if (g_State == RETAKE_VOTE_MODE)
    {
        slots = (1 << g_ModeChoiceCount) - 1;
        len = formatex(body, charsmax(body), "\yВыбор режима \r[%d с]^n", left);
        for (new i; i < g_ModeChoiceCount; i++)
            len += formatex(body[len], charsmax(body) - len, "^n\w%d. %s \y%d%%",
                i + 1, DE_MODE_NAMES[g_ModeChoices[i]], votes[i + 1] * 100 / total);
    }
    else
    {
        slots = (1 << 0) | (1 << 1) | (1 << 2);
        len = formatex(body, charsmax(body), "\yРетейк \w| Победных раундов \r[%d с]^n", left);
        for (new i; i < sizeof GOALS; i++)
            len += formatex(body[len], charsmax(body) - len, "^n\w%d. %d \y%d%%", i + 1, GOALS[i], votes[i + 1] * 100 / total);
    }
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsPlaying(id, true))
        {
            ClosePlayerVote(id);
            continue;
        }
        // A zero key mask hides GoldSrc's menu. Keep the keys visible and ignore repeat votes.
        if (g_Ballots[id])
            show_menu(id, slots, fmt("%s^n^n\dГолос принят", body), left + 1, VOTE_MENU);
        else
            show_menu(id, slots, body, left + 1, VOTE_MENU);
    }
}

public VoteHandler(id, key)
{
    if (!Voting() || !IsPlaying(id, true) || get_gametime() >= g_VoteUntil)
        return PLUGIN_HANDLED;
    if (g_Ballots[id])
    {
        DrawVote();
        return PLUGIN_HANDLED;
    }
    if (key >= 0 && key < (g_State == RETAKE_VOTE_MODE ? g_ModeChoiceCount : sizeof GOALS))
    {
        g_Ballots[id] = key + 1;
        if (AllVoted())
            FinishVote();
        else
            DrawVote();
    }
    return PLUGIN_HANDLED;
}

ClosePlayerVote(id)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id))
        return;
    new menu, keys;
    get_user_menu(id, menu, keys);
    if (menu == g_VoteMenu)
        show_menu(id, 0, "^n", 1);
}

CloseVote()
{
    for (new id = 1; id <= MaxClients; id++)
        ClosePlayerVote(id);
}

FinishVote()
{
    if (!VoteStillAvailable())
    {
        CancelVote();
        return;
    }
    new votes[4];
    GetVotes(votes);
    CloseVote();
    new winner, count = g_State == RETAKE_VOTE_MODE ? g_ModeChoiceCount : sizeof GOALS;
    for (new i = 1; i < count; i++)
        if (votes[i + 1] > votes[winner + 1])
            winner = i;
    if (g_State == RETAKE_VOTE_MODE)
    {
        switch (g_ModeChoices[winner])
        {
            case DE_MODE_CLASSIC: g_State = RETAKE_CLASSIC;
            case DE_MODE_RETAKE: OpenVote(RETAKE_VOTE_GOAL);
            case DE_MODE_MEAT:
            {
                if (incom_teamdm_de_meat_start_vote())
                    g_State = RETAKE_MEAT;
                else
                    CancelVote();
            }
        }
        return;
    }

    g_Goal = GOALS[winner];
    g_Wins[0] = g_Wins[1] = g_TSquad = g_RoundNumber = 0;
    arrayset(g_PlayerSquad, 0, sizeof g_PlayerSquad);
    g_SwapPending = false;
    g_State = RETAKE_STARTING;
    ApplySettings();
    client_print_color(0, print_team_default, "%s Играем до ^3%d^1 побед состава.", PREFIX, g_Goal);
    rg_restart_round();
}

ApplySettings()
{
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

    new counts[3], humans[3], available[2], sites;
    CountSides(counts);
    CountSides(humans, true);
    new required = max(MIN_POINTS, max(counts[_:TEAM_TERRORIST], counts[_:TEAM_CT]));
    for (new site; site < 2; site++)
        if (SiteReady(site, required))
            available[sites++] = site;

    if (!sites || !humans[_:TEAM_TERRORIST] || !humans[_:TEAM_CT] || TeamDMEnabled())
    {
        StopMatch();
        g_State = RETAKE_WAITING;
        g_VoteReadyAt = 0.0;
        client_print_color(0, print_team_default, "%s Матч остановлен. Нужны игроки с обеих сторон и свободные точки.", PREFIX);
        return HC_CONTINUE;
    }

    if (g_SwapPending)
    {
        rg_swap_all_players();
        g_TSquad = 1 - g_TSquad;
        g_SwapPending = false;
    }

    g_Site = available[random(sites)];
    g_RoundBombTarget = g_SiteTarget[g_Site];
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

    EquipSide(tPlayers, tCount, TEAM_TERRORIST);
    EquipSide(ctPlayers, ctCount, TEAM_CT);

    new candidates[MAX_PLAYERS], count;
    for (new i; i < tCount; i++)
        if (!is_user_bot(tPlayers[i]))
            candidates[count++] = tPlayers[i];
    new bomber = count ? candidates[random(count)] : tPlayers[random(tCount)];
    rg_give_item(bomber, "weapon_c4");

    g_State = RETAKE_STARTING;
    g_RoundNumber++;
    UpdateScoreboard();
    set_dhudmessage(235, 231, 210, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 2.5, 0.0, 0.0);
    show_dhudmessage(bomber, "Установите C4 на пленте %c", 'A' + g_Site);
}

public BeginPlantWindow()
{
    if (g_State != RETAKE_STARTING)
        return;
    g_State = RETAKE_PLANT;
    g_PlantUntil = get_gametime() + float(clamp(get_pcvar_num(g_PlantSeconds), 3, 60));
}

public BeforeRespawn(id)
{
    return MatchActive() && !g_Restarting ? HC_SUPERCEDE : HC_CONTINUE;
}

public BeforeChooseTeam(id, MenuChooseTeam:slot)
{
    if (!MatchActive() || slot == MenuChoose_Spec || is_user_bot(id))
        return HC_CONTINUE;

    new MenuChooseTeam:assigned;
    if (g_PlayerSquad[id])
        assigned = g_PlayerSquad[id] - 1 == g_TSquad ? MenuChoose_T : MenuChoose_CT;
    if (IsPlaying(id))
    {
        if (!assigned || slot == assigned)
            return HC_CONTINUE;
        client_print_color(id, print_team_default, "%s Стороны меняются автоматически после раунда.", PREFIX);
        SetHookChainReturn(ATYPE_INTEGER, 0);
        return HC_SUPERCEDE;
    }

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
    new indices[MAX_POINTS], size, slot = g_RoundNumber % sizeof T_PRIMARY;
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
        rg_remove_all_items(id);
        rg_give_item(id, "weapon_knife");
        if (team == TEAM_TERRORIST)
        {
            GiveWeapon(id, T_PISTOLS[slot]);
            GiveWeapon(id, T_PRIMARY[slot]);
        }
        else
        {
            GiveWeapon(id, CT_PISTOLS[slot]);
            GiveWeapon(id, CT_PRIMARY[slot]);
        }
        rg_give_defusekit(id, team == TEAM_CT);
        rg_set_user_armor(id, 100, ARMOR_VESTHELM);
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

    if (g_State == RETAKE_RESULT || (g_State == RETAKE_PLANT && get_member(id, m_iTeam) == TEAM_CT))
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

    if (g_State == RETAKE_PLANT)
    {
        // Let C4 use the original planting animation and bomb-zone checks.
        new weapon = get_member(id, m_pActiveItem);
        new Float:origin[3];
        get_entvar(id, var_origin, origin);
        if (weapon <= 0 || get_member(weapon, m_iId) != WEAPON_C4 || get_gametime() >= g_PlantUntil
            || ClosestBombTarget(origin) != g_RoundBombTarget)
        {
            set_uc(command, UC_Buttons, get_uc(command, UC_Buttons) & ~(IN_ATTACK | IN_ATTACK2));
            return FMRES_HANDLED;
        }
    }
    return FMRES_IGNORED;
}

public BeforeDamage()
{
    if (g_State != RETAKE_RESULT && g_State != RETAKE_PLANT)
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public AfterPlant(id, Float:origin[3], Float:velocity[3])
{
    if (g_State != RETAKE_PLANT)
        return;
    new bomb = GetHookChainReturn(ATYPE_INTEGER);
    if (bomb <= 0)
        return;
    if (get_gametime() >= g_PlantUntil)
        PlantExpired();
    else
    {
        g_BombUntil = get_member(bomb, m_Grenade_flC4Blow);
        g_State = RETAKE_LIVE;
    }
}

PlantExpired()
{
    if (rg_round_end(3.0, WINSTATUS_CTS, ROUND_TARGET_SAVED, .trigger = true))
        client_print_color(0, print_team_default, "%s Время на установку C4 истекло. Раунд за CT.", PREFIX);
}

public AfterRoundEnd(WinStatus:status, ScenarioEventEndRound:event, Float:delay)
{
    if ((g_State != RETAKE_PLANT && g_State != RETAKE_LIVE)
        || event <= ROUND_NONE || event >= ROUND_GAME_COMMENCE || !GetHookChainReturn(ATYPE_BOOL))
        return;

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
    new status[90];
    if (g_State == RETAKE_PLANT)
        formatex(status, charsmax(status), "Установка %d с", max(0, floatround(g_PlantUntil - get_gametime(), floatround_ceil)));
    else if (g_State == RETAKE_LIVE)
        formatex(status, charsmax(status), "C4 %d с", max(0, floatround(g_BombUntil - get_gametime(), floatround_ceil)));
    else
        copy(status, charsmax(status), "Раунд завершён");

    set_hudmessage(235, 231, 210, -1.0, INCOM_MODE_HUD_Y, 0, 0.0, 0.3, 0.0, 0.0);
    ShowSyncHudMsg(0, g_Hud, "Ретейк | Плент %c | %s^nСостав 1 (%s)  %d:%d  Состав 2 (%s) | До %d",
        'A' + g_Site, status, g_TSquad == 0 ? "T" : "CT", g_Wins[0], g_Wins[1],
        g_TSquad == 0 ? "CT" : "T", g_Goal);
}

FinishMatch(winner)
{
    g_State = RETAKE_RESULT;
    g_ResultUntil = get_gametime() + 6.0;
    g_NextMapCheck = g_ResultUntil;
    g_NextMap[0] = 0;
    get_cvar_string("amx_nextmap", g_NextMap, charsmax(g_NextMap));
    ClearSyncHud(0, g_Hud);
    new ignored;
    // Let the scheduler hold the original limit through the vote and restore it on extension.
    ReleaseMapTimeLimit();
    ExecuteForward(g_ResultForward, ignored);

    new motd[624];
    formatex(motd, charsmax(motd),
        "<meta charset=utf-8><body bgcolor=#10182b text=#e8f2ff style=^"text-align:center;font-family:Verdana^"><p>РЕТЕЙК</p><h1 style=^"color:#ffd55d^">Состав %d победил</h1><h2>%d : %d</h2><p>Состав 1 — Состав 2</p><p>Победители играли за %s в последнем раунде.</p></body>",
        winner + 1, g_Wins[0], g_Wins[1], winner == g_TSquad ? "T" : "CT");
    for (new id = 1; id <= MaxClients; id++)
        if (is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id))
            show_motd(id, motd, "Итоги ретейка");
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
    g_Intermission = true;
    if (Voting())
        CloseVote();
}

public AddPoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 3))
        return PLUGIN_HANDLED;
    if (!is_user_alive(id) || !(get_entvar(id, var_flags) & FL_ONGROUND) || (get_entvar(id, var_flags) & FL_DUCKING))
    {
        console_print(id, "[Ретейк] Встаньте на пол в полный рост.");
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
        console_print(id, "[Ретейк] Лимит точек на карте: %d.", MAX_POINTS);
        return PLUGIN_HANDLED;
    }

    get_entvar(id, var_origin, point[POINT_ORIGIN]);
    get_entvar(id, var_v_angle, point[POINT_ANGLES]);
    for (new i; i < g_PointCount; i++)
        if (g_Points[i][POINT_SITE] == point[POINT_SITE] && PointsOverlap(g_Points[i], point))
        {
            console_print(id, "[Ретейк] Слишком близко к точке #%d.", i + 1);
            return PLUGIN_HANDLED;
        }

    g_Points[g_PointCount++] = point;
    if (!SavePoints())
    {
        g_PointCount--;
        console_print(id, "[Ретейк] Не удалось сохранить точку.");
        return PLUGIN_HANDLED;
    }
    UpdateSiteTargets();
    console_print(id, "[Ретейк] Точка #%d добавлена. Плент %c, сторона %s.",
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
        console_print(id, "[Ретейк] Такой точки нет. Номера показывает amx_retake_spawn_show.");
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
        console_print(id, "[Ретейк] Не удалось сохранить список.");
        return PLUGIN_HANDLED;
    }
    UpdateSiteTargets();
    console_print(id, "[Ретейк] Точка #%d удалена.", index + 1);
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

    fprintf(file, "; Точки ретейка. Плент T|CT x y z наклон поворот^n");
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
