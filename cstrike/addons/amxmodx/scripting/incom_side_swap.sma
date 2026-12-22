#include <amxmodx>
#include <fakemeta>
#include <reapi>
#include <map_manager>
#include <incom_retake>

#define PLUGIN  "INCOM Automatic Side Swap"
#define VERSION "2.0"
#define AUTHOR  "Tonitaga"

const RESULT_SECONDS = 7;
const TASK_NEXT_MAP = 29260;
const MOTD_MAX = 1536;
const MONEY_MAX = 16000;

new g_RoundInterval, g_StartMoney, g_WinRounds, g_RoundStartMoney;
new g_CompletedRounds, g_PendingWin;
// Round wins follow the players: [1] = terrorists, [2] = counter-terrorists.
new g_Wins[3];
new g_Kills[MAX_PLAYERS + 1], g_Plants[MAX_PLAYERS + 1], g_Defuses[MAX_PLAYERS + 1];
new bool:g_RoundFinished, bool:g_MatchWon;
new g_Motd[MOTD_MAX], g_NextMap[32];

public plugin_natives()
{
    set_native_filter("NativeFilter");
}

public NativeFilter(const name[], index, trap)
{
    if (!trap && equal(name, "incom_retake_active"))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

bool:RetakeActive()
{
    return LibraryExists("incom_retake", LibType_Library) && incom_retake_active();
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);

    new mapName[64];
    get_mapname(mapName, charsmax(mapName));
    if (!equali(mapName, "de_", 3) && !equali(mapName, "cs_", 3))
        return;

    g_RoundInterval = register_cvar("amx_incom_side_swap_rounds", "6");
    g_StartMoney = register_cvar("amx_incom_side_swap_start_money", "0");
    g_WinRounds = register_cvar("amx_incom_side_swap_win_rounds", "13");
    RegisterHookChain(RG_RoundEnd, "OnRoundEnd", true);
    RegisterHookChain(RG_CSGameRules_RestartRound, "OnRestartRound");
    RegisterHookChain(RG_PlantBomb, "OnBombPlanted", true);
    RegisterHookChain(RG_CGrenade_DefuseBombEnd, "OnBombDefused", true);
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "OnPlayerTakeDamage");
    register_event("DeathMsg", "OnDeathMessage", "a");
    register_forward(FM_CmdStart, "OnPlayerCommand");
}

public plugin_cfg()
{
    if (!g_RoundInterval)
        return;
    g_RoundStartMoney = get_cvar_pointer("mp_startmoney");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_side_swap.cfg^"");
    server_exec();
}

public OnRoundEnd(WinStatus:status, ScenarioEventEndRound:event, Float:delay)
{
    if (RetakeActive())
        return;
    if (event > ROUND_NONE && event < ROUND_GAME_COMMENCE
        && get_member_game(m_bGameStarted) && GetHookChainReturn(ATYPE_BOOL))
    {
        g_RoundFinished = true;
        g_PendingWin = _:status;
    }
}

public OnRestartRound()
{
    if (RetakeActive())
    {
        remove_task(TASK_NEXT_MAP);
        g_RoundFinished = false;
        g_PendingWin = _:WINSTATUS_NONE;
        ResetMatch();
        return;
    }

    new bool:roundFinished = g_RoundFinished;
    new WinStatus:winStatus = WinStatus:g_PendingWin;
    g_RoundFinished = false;
    g_PendingWin = _:WINSTATUS_NONE;

    if (get_member_game(m_bCompleteReset))
    {
        // A full restart starts a fresh match.
        ResetMatch();
        return;
    }

    if (winStatus == WINSTATUS_TERRORISTS)
        g_Wins[1]++;
    else if (winStatus == WINSTATUS_CTS)
        g_Wins[2]++;

    if (MatchEnded())
        return;

    new interval = get_pcvar_num(g_RoundInterval);
    if (interval <= 0)
        return;
    if (!roundFinished || ++g_CompletedRounds < interval)
        return;

    g_CompletedRounds = 0;
    SwapSides();
}

// The match ends when one side reaches the configured number of round wins.
bool:MatchEnded()
{
    new limit = clamp(get_pcvar_num(g_WinRounds), 0, 100);
    if (!limit || (g_Wins[1] < limit && g_Wins[2] < limit))
        return false;
    if (g_MatchWon)
        return true;

    g_MatchWon = true;
    FinishMatch();
    return true;
}

SwapSides()
{
    rg_swap_all_players();
    client_print(0, print_center, "T и CT поменялись сторонами");

    // The players carry their wins to the opposite side with them.
    new swap = g_Wins[1];
    g_Wins[1] = g_Wins[2];
    g_Wins[2] = swap;

    // Factory money: 0 follows the map's mp_startmoney (1200 in this build).
    new money = clamp(get_pcvar_num(g_StartMoney), 0, MONEY_MAX);
    if (!money && g_RoundStartMoney)
        money = clamp(get_pcvar_num(g_RoundStartMoney), 0, MONEY_MAX);
    if (!money)
        money = 800;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!is_user_connected(id))
            continue;
        new TeamName:team = get_member(id, m_iTeam);
        if (team == TEAM_TERRORIST || team == TEAM_CT)
            set_member(id, m_iAccount, money);
    }
}

ResetMatch()
{
    g_CompletedRounds = 0;
    g_Wins[1] = g_Wins[2] = 0;
    arrayset(g_Kills, 0, sizeof g_Kills);
    arrayset(g_Plants, 0, sizeof g_Plants);
    arrayset(g_Defuses, 0, sizeof g_Defuses);
    g_MatchWon = false;
}

public OnDeathMessage()
{
    if (g_MatchWon || RetakeActive())
        return;
    new killer = read_data(1), victim = read_data(2);
    if (killer < 1 || killer > MaxClients || killer == victim || !is_user_connected(killer))
        return;
    g_Kills[killer]++;
}

public OnBombPlanted(planter, Float:start[3], Float:velocity[3])
{
    if (!g_MatchWon && !RetakeActive() && 1 <= planter <= MaxClients && is_user_connected(planter))
        g_Plants[planter]++;
}

public OnBombDefused(grenade, player, bool:defused)
{
    if (defused && !g_MatchWon && !RetakeActive() && 1 <= player <= MaxClients && is_user_connected(player))
        g_Defuses[player]++;
}

FinishMatch()
{
    new winner = g_Wins[1] >= g_Wins[2] ? 1 : 2;
    BuildMatchMotd(winner);
    for (new id = 1; id <= MaxClients; id++)
        if (is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id))
            show_motd(id, g_Motd, "Итоги матча");
    set_task(float(RESULT_SECONDS), "AdvanceAfterResult", TASK_NEXT_MAP);
}

BuildMatchMotd(winner)
{
    new rawName[MAX_NAME_LENGTH], name[75], value[16];
    new len = formatex(g_Motd, charsmax(g_Motd),
        "<meta charset=utf-8><style>body{background:#10182b;color:#e8f2ff;font:14px Segoe UI,Verdana,sans-serif;text-align:center}h1{color:#ffd55d;font-size:34px;margin:6px 0}table{margin:auto;width:90%%;border-collapse:collapse;background:#1a2945;font:14px Segoe UI,Verdana,sans-serif}td,th{padding:5px;border-bottom:1px solid #375071}.first{background:#694815;color:#fff4bb;font-size:19px;font-weight:bold}</style><b>МАТЧ ЗАВЕРШЁН</b><h1>%s</h1><p>Террористы %d : %d Спецназ</p><table><tr><th>Достижение</th><th>Игрок</th><th>Значение</th></tr>",
        winner == 1 ? "Террористы" : "Спецназ", g_Wins[1], g_Wins[2]);

    new best;
    best = FindLeader(g_Kills);
    if (best)
    {
        get_user_name(best, rawName, charsmax(rawName));
        EscapeMotdName(rawName, name, charsmax(name));
        num_to_str(g_Kills[best], value, charsmax(value));
        len += formatex(g_Motd[len], charsmax(g_Motd) - len,
            "<tr class=first><td>Больше всех убийств</td><td>%s</td><td>%s</td></tr>", name, value);
    }
    best = FindLeader(g_Plants);
    if (best)
    {
        get_user_name(best, rawName, charsmax(rawName));
        EscapeMotdName(rawName, name, charsmax(name));
        num_to_str(g_Plants[best], value, charsmax(value));
        len += formatex(g_Motd[len], charsmax(g_Motd) - len,
            "<tr><td>Больше всех заложил бомбу</td><td>%s</td><td>%s</td></tr>", name, value);
    }
    best = FindLeader(g_Defuses);
    if (best)
    {
        get_user_name(best, rawName, charsmax(rawName));
        EscapeMotdName(rawName, name, charsmax(name));
        num_to_str(g_Defuses[best], value, charsmax(value));
        len += formatex(g_Motd[len], charsmax(g_Motd) - len,
            "<tr><td>Больше всех разминировал</td><td>%s</td><td>%s</td></tr>", name, value);
    }
    add(g_Motd, charsmax(g_Motd), "</table>");
}

FindLeader(const counters[])
{
    new best, bestValue;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!is_user_connected(id) || is_user_hltv(id) || counters[id] <= bestValue)
            continue;
        best = id;
        bestValue = counters[id];
    }
    return best;
}

EscapeMotdName(const source[], target[], maxlength)
{
    new i, len;
    for (; source[i] && len <= maxlength - 5; i++)
    {
        switch (source[i])
        {
            case '&': len += copy(target[len], maxlength - len, "&amp;");
            case '<': len += copy(target[len], maxlength - len, "&lt;");
            case '>': len += copy(target[len], maxlength - len, "&gt;");
            default: target[len++] = source[i];
        }
    }

    // Drop an incomplete UTF-8 character at the byte limit.
    while (i > 0 && (source[i] & 0xC0) == 0x80)
    {
        i--;
        len--;
    }
    target[len] = 0;
}

public AdvanceAfterResult()
{
    if (g_NextMap[0] && is_map_valid(g_NextMap))
    {
        server_cmd("changelevel ^"%s^"", g_NextMap);
        return;
    }
    if (!is_vote_started())
        mapm_start_vote(VOTE_BY_CMD);
}

public mapm_can_be_extended(type)
{
    return g_MatchWon ? EXTEND_BLOCKED : EXTEND_ALLOWED;
}

public mapm_vote_canceled(type)
{
    if (!g_MatchWon || task_exists(TASK_NEXT_MAP))
        return;

    new current[32], fallback[32];
    get_mapname(current, charsmax(current));
    get_cvar_string("amx_nextmap", fallback, charsmax(fallback));
    if (is_map_valid(fallback) && !equali(current, fallback))
    {
        copy(g_NextMap, charsmax(g_NextMap), fallback);
        set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
    }
}

public mapm_vote_finished(const map[], type, totalVotes)
{
    new current[32];
    get_mapname(current, charsmax(current));
    if (equali(current, map) || !is_map_valid(map))
    {
        g_NextMap[0] = 0;
        if (g_MatchWon && !task_exists(TASK_NEXT_MAP))
            set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
        return;
    }
    copy(g_NextMap, charsmax(g_NextMap), map);
    if (g_MatchWon && !task_exists(TASK_NEXT_MAP))
        set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
}

public client_putinserver(id)
{
    // Late joiners during the result screen still see the match statistics.
    if (g_MatchWon && !is_user_bot(id) && !is_user_hltv(id))
        show_motd(id, g_Motd, "Итоги матча");
}

public OnPlayerCommand(id, command, seed)
{
    if (!g_MatchWon || !is_user_alive(id))
        return FMRES_IGNORED;

    set_uc(command, UC_ForwardMove, 0.0);
    set_uc(command, UC_SideMove, 0.0);
    set_uc(command, UC_UpMove, 0.0);
    set_uc(command, UC_Buttons, 0);
    set_uc(command, UC_Impulse, 0);
    new Float:velocity[3];
    set_entvar(id, var_velocity, velocity);
    return FMRES_HANDLED;
}

public OnPlayerTakeDamage(victim, inflictor, attacker, Float:damage, damageBits)
{
    if (!g_MatchWon)
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}
