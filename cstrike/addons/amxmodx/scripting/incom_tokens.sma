#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <nvault>
#include <incom_tokens>
#include <incom_currency_admin>
#include <incom_case_stats>
#include <incom_boost>

#pragma dynamic 16384

#define TOKEN_MAX_BALANCE 2000000000
#define TOKEN_QUEUE_SIZE (CASE_STOCK_MAX + 1)
#define TOKEN_WALLET_SIZE (76 + TOKEN_CASE_COUNT * (CASE_STOCK_MAX + TOKEN_CASE_SLOTS * 7))

new g_Vault = INVALID_HANDLE;
new g_Enabled, g_KillReward, g_KillCooldown, g_MinPlayers, g_BotVictims, g_BalanceLimit, g_Notify;

public plugin_natives()
{
    register_library("incom_tokens");
    register_native("incom_tokens_balance", "NativeTokenBalance");
    register_native("incom_tokens_limit", "NativeTokenLimit");
    register_native("incom_tokens_credit", "NativeTokenCredit");
    register_native("incom_tokens_admin_adjust", "NativeAdminAdjustTokens");
    register_native("incom_tokens_palette_load", "NativePaletteLoad");
    register_native("incom_tokens_palette_commit", "NativePaletteCommit");
    register_native("incom_tokens_case_load", "NativeCaseLoad");
    register_native("incom_tokens_case_commit", "NativeCaseCommit");
    register_native("incom_tokens_case_load_counts", "NativeCaseLoadCounts");
    register_native("incom_tokens_case_commit_counts", "NativeCaseCommitCounts");
    register_native("incom_tokens_case_transfer_skin", "NativeCaseTransferSkin");
}

LoadWallet(const key[], &balance, &lastReward, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS])
{
    new record[TOKEN_WALLET_SIZE], amount[16], stamp[16], mask[16], updated;
    if (!nvault_lookup(g_Vault, key, record, charsmax(record), updated))
        return;
    new heritage = contain(record, "|");
    if (heritage >= 0)
        record[heritage++] = 0;
    new extras = -1;
    if (heritage > 0)
    {
        new separator = contain(record[heritage], "|");
        if (separator >= 0)
        {
            extras = heritage + separator;
            record[extras++] = 0;
        }
    }
    new fields = parse(record, amount, charsmax(amount), stamp, charsmax(stamp),
                       mask, charsmax(mask), queues[TOKEN_CASE_PALETTE], TOKEN_QUEUE_SIZE - 1);
    balance = clamp(str_to_num(amount), 0, TOKEN_MAX_BALANCE);
    lastReward = fields > 1 ? str_to_num(stamp) : updated;
    owned[TOKEN_CASE_PALETTE] = str_to_num(mask);
    if (heritage > 0)
    {
        mask[0] = 0;
        parse(record[heritage], mask, charsmax(mask), queues[TOKEN_CASE_HERITAGE], TOKEN_QUEUE_SIZE - 1);
        owned[TOKEN_CASE_HERITAGE] = str_to_num(mask);
    }
    // Old records have only the ownership mask, which represents one copy per set bit.
    for (new type; type < TOKEN_CASE_COUNT; type++)
        for (new slot; slot < TOKEN_CASE_SLOTS; slot++)
        {
            new extra;
            if (extras > 0 && record[extras])
            {
                extra = clamp(str_to_num(record[extras]), 0, TOKEN_CASE_SKIN_LIMIT - 1);
                while (record[extras] && record[extras] != ' ')
                    extras++;
                if (record[extras])
                    extras++;
            }
            counts[type][slot] = (owned[type] & (1 << slot)) ? 1 + extra : 0;
        }
}

SaveWallet(const key[], balance, lastReward, const queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], const owned[TOKEN_CASE_COUNT], const counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS])
{
    new record[TOKEN_WALLET_SIZE];
    new length = formatex(record, charsmax(record), "%d %d %d %s|%d %s", balance, lastReward,
                          owned[TOKEN_CASE_PALETTE], queues[TOKEN_CASE_PALETTE], owned[TOKEN_CASE_HERITAGE], queues[TOKEN_CASE_HERITAGE]);
    new last = -1;
    for (new type; type < TOKEN_CASE_COUNT; type++)
        for (new slot; slot < TOKEN_CASE_SLOTS; slot++)
            if (counts[type][slot] > 1)
                last = type * TOKEN_CASE_SLOTS + slot;
    for (new i; i <= last; i++)
        length += formatex(record[length], charsmax(record) - length, "%c%d", i ? ' ' : '|',
                           max(0, counts[i / TOKEN_CASE_SLOTS][i % TOKEN_CASE_SLOTS] - 1));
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
    new key[40], balance, stamp, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    get_string(1, key, charsmax(key));
    LoadWallet(key, balance, stamp, queues, owned, counts);
    return balance;
}

public NativeTokenCredit(plugin, params)
{
    new id = get_param(1), amount = get_param(2), key[40];
    if (amount <= 0 || g_Vault == INVALID_HANDLE || !g_Enabled || !get_pcvar_num(g_Enabled)
        || !GetTokenKey(id, key, charsmax(key)))
        return 0;

    new balance, stamp, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    LoadWallet(key, balance, stamp, queues, owned, counts);
    new award = min(amount, max(0, TokenLimit() - balance));
    if (award)
    {
        SaveWallet(key, balance + award, stamp, queues, owned, counts);
        incom_case_stats_add(get_param(1), 0, 0, award, 0, 0);
    }
    return award;
}

public NativeAdminAdjustTokens(plugin, params)
{
    if (g_Vault == INVALID_HANDLE)
        return 0;

    new key[40], mode = get_param(2), amount = get_param(3);
    get_string(1, key, charsmax(key));
    if (amount < 0 || amount > 2000000000 || mode < CURRENCY_ADD || mode > CURRENCY_SET
        || !IsCurrencyAuthKey(key))
        return 0;

    new oldBalance, stamp, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    LoadWallet(key, oldBalance, stamp, queues, owned, counts);
    new limit = TokenLimit(), newBalance;
    switch (mode)
    {
        case CURRENCY_ADD:
            newBalance = oldBalance >= limit || amount > limit - oldBalance ? oldBalance : oldBalance + amount;
        case CURRENCY_TAKE: newBalance = max(0, oldBalance - amount);
        case CURRENCY_SET: newBalance = min(amount, limit);
    }
    if (newBalance != oldBalance)
        SaveWallet(key, newBalance, stamp, queues, owned, counts);

    set_param_byref(4, oldBalance);
    set_param_byref(5, newBalance);
    return 1;
}

bool:IsCurrencyAuthKey(const key[])
{
    if (!((equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6)) && !equali(key, "STEAM_ID_PENDING")))
        return false;

    new colons;
    for (new i = 6; key[i]; i++)
    {
        if (key[i] == ':')
            colons++;
        else if (key[i] < '0' || key[i] > '9')
            return false;
    }
    return colons == 2;
}

public NativePaletteLoad(plugin, params)
{
    return ReadTokenCase(TOKEN_CASE_PALETTE, 0);
}

public NativeCaseLoad(plugin, params)
{
    return ReadTokenCase(get_param(2), 1);
}

public NativeCaseLoadCounts(plugin, params)
{
    return ReadTokenCase(get_param(2), 1, true);
}

ReadTokenCase(type, offset, bool:withCounts = false)
{
    if (type < 0 || type >= TOKEN_CASE_COUNT)
        return 0;
    new key[40], balance, stamp, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    get_string(1, key, charsmax(key));
    LoadWallet(key, balance, stamp, queues, owned, counts);
    set_string(2 + offset, queues[type], get_param(3 + offset));
    if (withCounts)
        set_array(4 + offset, counts[type], TOKEN_CASE_SLOTS);
    else
        set_param_byref(4 + offset, owned[type]);
    return balance;
}

public NativePaletteCommit(plugin, params)
{
    return UpdateTokenCase(TOKEN_CASE_PALETTE, 0);
}

public NativeCaseCommit(plugin, params)
{
    return UpdateTokenCase(get_param(2), 1);
}

public NativeCaseCommitCounts(plugin, params)
{
    return UpdateTokenCase(get_param(2), 1, true);
}

public NativeCaseTransferSkin(plugin, params)
{
    new type = get_param(3), slot = get_param(4);
    if (g_Vault == INVALID_HANDLE || type < 0 || type >= TOKEN_CASE_COUNT || slot < 0 || slot >= TOKEN_CASE_SLOTS)
        return false;

    new keys[2][40], balances[2], stamps[2];
    new queues[2][TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[2][TOKEN_CASE_COUNT], counts[2][TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    get_string(1, keys[0], charsmax(keys[]));
    get_string(2, keys[1], charsmax(keys[]));
    if (!keys[0][0] || !keys[1][0] || equal(keys[0], keys[1]))
        return false;

    for (new account; account < sizeof keys; account++)
        LoadWallet(keys[account], balances[account], stamps[account], queues[account], owned[account], counts[account]);
    if (!counts[0][type][slot] || counts[1][type][slot] >= TOKEN_CASE_SKIN_LIMIT)
        return false;

    if (--counts[0][type][slot] == 0)
        owned[0][type] &= ~(1 << slot);
    counts[1][type][slot]++;
    owned[1][type] |= 1 << slot;
    for (new account; account < sizeof keys; account++)
        SaveWallet(keys[account], balances[account], stamps[account], queues[account], owned[account], counts[account]);
    return SyncTokenVault();
}

bool:UpdateTokenCase(type, offset, bool:withCounts = false)
{
    if (type < 0 || type >= TOKEN_CASE_COUNT)
        return false;
    new key[40], balance, stamp, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    get_string(1, key, charsmax(key));
    LoadWallet(key, balance, stamp, queues, owned, counts);
    new delta = get_param(2 + offset);
    if (delta < -balance)
        return false;
    get_string(3 + offset, queues[type], TOKEN_QUEUE_SIZE - 1);
    owned[type] = 0;
    if (withCounts)
        get_array(4 + offset, counts[type], TOKEN_CASE_SLOTS);
    else
    {
        new mask = get_param(4 + offset);
        for (new slot; slot < TOKEN_CASE_SLOTS; slot++)
            counts[type][slot] = (mask & (1 << slot)) ? max(1, counts[type][slot]) : 0;
    }
    for (new slot; slot < TOKEN_CASE_SLOTS; slot++)
    {
        counts[type][slot] = clamp(counts[type][slot], 0, TOKEN_CASE_SKIN_LIMIT);
        if (counts[type][slot])
            owned[type] |= 1 << slot;
    }
    if (delta > 0)
        delta = min(delta, max(0, TokenLimit() - balance));
    SaveWallet(key, balance + delta, stamp, queues, owned, counts);
    return SyncTokenVault();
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
    set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
}

// Компакция nvault: close сбрасывает буферизованный журнал на диск в .vault,
// чтобы резкое закрытие консоли (крестик / Ctrl+C) не теряло свежие записи.
bool:SyncTokenVault()
{
    if (g_Vault == INVALID_HANDLE)
        return false;
    nvault_close(g_Vault);
    g_Vault = nvault_open("incom_tokens");
    if (g_Vault == INVALID_HANDLE)
    {
        set_fail_state("Unable to reopen the token wallet");
        return false;
    }
    return true;
}

public VaultSync()
{
    SyncTokenVault();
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
        new balance, stamp, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
        LoadWallet(key, balance, stamp, queues, owned, counts);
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

    reward = incom_boost_increase_reward(killer, reward);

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

    new timestamp, balance, queues[TOKEN_CASE_COUNT][TOKEN_QUEUE_SIZE], owned[TOKEN_CASE_COUNT], counts[TOKEN_CASE_COUNT][TOKEN_CASE_SLOTS];
    LoadWallet(key, balance, timestamp, queues, owned, counts);

    // Keep the cooldown across map changes and reconnects.
    new now = get_systime(), cooldown = max(0, get_pcvar_num(g_KillCooldown));
    if (cooldown && timestamp > 0 && timestamp <= now && now - timestamp < cooldown)
        return;

    new award = min(reward, max(0, TokenLimit() - balance));
    if (!award)
        return;

    SaveWallet(key, balance + award, now, queues, owned, counts);
    incom_case_stats_add(killer, 0, 0, award, 0, 0);
    if (get_pcvar_num(g_Notify))
        client_print_color(killer, print_team_default, "^4[Жетоны]^1 За убийство ^4+%d^1. Баланс: ^4%d^1.",
                           award, balance + award);
}
