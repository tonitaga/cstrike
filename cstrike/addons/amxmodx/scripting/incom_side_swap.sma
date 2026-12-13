#include <amxmodx>
#include <reapi>

new g_RoundInterval;
new g_CompletedRounds;
new bool:g_RoundFinished;

public plugin_init()
{
    register_plugin("INCOM Automatic Side Swap", "1.0", "Tonitaga");

    new mapName[64];
    get_mapname(mapName, charsmax(mapName));
    if (!equali(mapName, "de_", 3) && !equali(mapName, "cs_", 3))
        return;

    g_RoundInterval = register_cvar("amx_incom_side_swap_rounds", "5");
    RegisterHookChain(RG_RoundEnd, "OnRoundEnd", true);
    RegisterHookChain(RG_CSGameRules_RestartRound, "OnRestartRound");
}

public plugin_cfg()
{
    if (!g_RoundInterval)
        return;
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_side_swap.cfg^"");
    server_exec();
}

public OnRoundEnd(WinStatus:status, ScenarioEventEndRound:event, Float:delay)
{
    if (event > ROUND_NONE && event < ROUND_GAME_COMMENCE
        && get_member_game(m_bGameStarted) && GetHookChainReturn(ATYPE_BOOL))
        g_RoundFinished = true;
}

public OnRestartRound()
{
    new bool:roundFinished = g_RoundFinished;
    g_RoundFinished = false;

    new interval = get_pcvar_num(g_RoundInterval);
    if (interval <= 0 || get_member_game(m_bCompleteReset))
    {
        g_CompletedRounds = 0;
        return;
    }
    if (!roundFinished || ++g_CompletedRounds < interval)
        return;

    g_CompletedRounds = 0;
    rg_swap_all_players();
    client_print_color(0, print_team_default, "^4[Смена сторон]^1 T и CT поменялись местами. Счёт перенесён вместе с командами.");
}
