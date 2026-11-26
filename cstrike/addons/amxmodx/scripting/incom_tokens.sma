#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <nvault>

#define TOKEN_MAX_BALANCE 2000000000
#define TOKEN_QUEUE_SIZE 51

new g_Vault = INVALID_HANDLE;
new g_Enabled, g_KillReward, g_KillCooldown, g_MinPlayers, g_BotVictims, g_BalanceLimit, g_Notify;

public plugin_natives()
{
    register_library("incom_tokens");
    register_native("incom_tokens_balance", "NativeTokenBalance");
    register_native("incom_tokens_limit", "NativeTokenLimit");
    register_native("incom_tokens_palette_load", "NativePaletteLoad");
    register_native("incom_tokens_palette_commit", "NativePaletteCommit");
}

LoadWallet(const key[], &balance, &lastReward, queue[TOKEN_QUEUE_SIZE], &owned)
{
    new record[96], amount[16], stamp[16], mask[16], updated;
    if (!nvault_lookup(g_Vault, key, record, charsmax(record), updated))
        return;
    new fields = parse(record, amount, charsmax(amount), stamp, charsmax(stamp),
                       mask, charsmax(mask), queue, TOKEN_QUEUE_SIZE - 1);
    balance = clamp(str_to_num(amount), 0, TOKEN_MAX_BALANCE);
    lastReward = fields > 1 ? str_to_num(stamp) : updated;
    owned = str_to_num(mask);
}

SaveWallet(const key[], balance, lastReward, const queue[], owned)
{
    new record[96];
    formatex(record, charsmax(record), "%d %d %d %s", balance, lastReward, owned, queue);
    nvault_set(g_Vault, key, record);
}

TokenLimit()
{
    new limit = clamp(get_pcvar_num(g_BalanceLimit), 0, TOKEN_MAX_BALANCE);
    return limit ? limit : TOKEN_MAX_BALANCE;
}

public NativeTokenLimit(plugin, params)
{
    return TokenLimit();
}

public NativeTokenBalance(plugin, params)
{
    new key[40], balance, stamp, queue[TOKEN_QUEUE_SIZE], owned;
    get_string(1, key, charsmax(key));
    LoadWallet(key, balance, stamp, queue, owned);
    return balance;
}

public NativePaletteLoad(plugin, params)
{
    new key[40], balance, stamp, queue[TOKEN_QUEUE_SIZE], owned;
    get_string(1, key, charsmax(key));
    LoadWallet(key, balance, stamp, queue, owned);
    set_string(2, queue, get_param(3));
    set_param_byref(4, owned);
    return balance;
}

public NativePaletteCommit(plugin, params)
{
    new key[40], balance, stamp, previous[TOKEN_QUEUE_SIZE], owned;
    get_string(1, key, charsmax(key));
    LoadWallet(key, balance, stamp, previous, owned);
    new delta = get_param(2);
    if (delta < -balance)
        return false;
    new queue[TOKEN_QUEUE_SIZE];
    get_string(3, queue, charsmax(queue));
    if (delta > 0)
        delta = min(delta, max(0, TokenLimit() - balance));
    SaveWallet(key, balance + delta, stamp, queue, get_param(4));
    return true;
}

public plugin_init()
{
    register_plugin("INCOM Tokens", "1.0", "INCOMSYSTEM");
    g_Enabled = register_cvar("incom_tokens_enabled", "1");
    g_KillReward = register_cvar("incom_tokens_kill_reward", "3");
    g_KillCooldown = register_cvar("incom_tokens_kill_cooldown", "10");
    g_MinPlayers = register_cvar("incom_tokens_min_players", "0");
    g_BotVictims = register_cvar("incom_tokens_bot_victims", "0");
    g_BalanceLimit = register_cvar("incom_tokens_balance_limit", "0");
    g_Notify = register_cvar("incom_tokens_notify", "1");

    register_event("DeathMsg", "OnDeath", "a", "1>0");
    register_clcmd("say /tokens", "ShowTokens");
    register_clcmd("say_team /tokens", "ShowTokens");

    g_Vault = nvault_open("incom_tokens");
    if (g_Vault == INVALID_HANDLE)
        set_fail_state("Unable to open the token wallet");
}

public plugin_cfg()
{
    new configs[128];
    get_configsdir(configs, charsmax(configs));
    server_cmd("exec ^"%s/incom_tokens.cfg^"", configs);
    server_exec();
}

public plugin_end()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
}

bool:GetTokenKey(id, key[], length)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id))
        return false;
    get_user_authid(id, key, length);
    return (equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6)) && contain(key, ":") >= 0;
}

public ShowTokens(id)
{
    new key[40];
    if (GetTokenKey(id, key, charsmax(key)))
    {
        new balance, stamp, queue[TOKEN_QUEUE_SIZE], owned;
        LoadWallet(key, balance, stamp, queue, owned);
        client_print_color(id, print_team_default, "^4[Жетоны]^1 Баланс: ^4%d^1.", balance);
    }
    else
        client_print_color(id, print_team_default, "^4[Жетоны]^1 Баланс доступен после авторизации.");
    return PLUGIN_HANDLED;
}

public OnDeath()
{
    if (!get_pcvar_num(g_Enabled))
        return;

    new reward = clamp(get_pcvar_num(g_KillReward), 0, TOKEN_MAX_BALANCE);
    if (!reward)
        return;

    new killer = read_data(1), victim = read_data(2), key[40];
    if (killer == victim || !GetTokenKey(killer, key, charsmax(key)) || !is_user_connected(victim)
        || is_user_hltv(victim) || (is_user_bot(victim) && !get_pcvar_num(g_BotVictims)))
        return;

    new CsTeams:team = cs_get_user_team(killer), CsTeams:enemy = cs_get_user_team(victim);
    if (!((team == CS_TEAM_T && enemy == CS_TEAM_CT) || (team == CS_TEAM_CT && enemy == CS_TEAM_T)))
        return;

    new minimum = clamp(get_pcvar_num(g_MinPlayers), 0, MaxClients);
    if (minimum)
    {
        new players[MAX_PLAYERS], count, humans;
        get_players(players, count, "ch");
        for (new i = 0; i < count; i++)
        {
            new CsTeams:playerTeam = cs_get_user_team(players[i]);
            if (playerTeam == CS_TEAM_T || playerTeam == CS_TEAM_CT)
                humans++;
        }
        if (humans < minimum)
            return;
    }

    new timestamp, balance, queue[TOKEN_QUEUE_SIZE], owned;
    LoadWallet(key, balance, timestamp, queue, owned);

    // Keep the cooldown across map changes and reconnects.
    new now = get_systime(), cooldown = max(0, get_pcvar_num(g_KillCooldown));
    if (cooldown && timestamp > 0 && timestamp <= now && now - timestamp < cooldown)
        return;

    new award = min(reward, max(0, TokenLimit() - balance));
    if (!award)
        return;

    SaveWallet(key, balance + award, now, queue, owned);
    if (get_pcvar_num(g_Notify))
        client_print_color(killer, print_team_default, "^4[Жетоны]^1 За убийство ^4+%d^1. Баланс: ^4%d^1.",
                           award, balance + award);
}
