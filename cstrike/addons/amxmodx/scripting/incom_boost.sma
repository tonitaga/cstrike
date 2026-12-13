#include <amxmodx>
#include <nvault>
#include <aes_v>

#define PLUGIN "INCOM Boost"
#define VERSION "1.2"
#define AUTHOR "INCOMSYSTEM"

#define DURATION_ENDMAP -1
#define DURATION_TRIAL (3 * 24 * 60 * 60)
#define DURATION_WEEK (7 * 24 * 60 * 60)
#define PRICE_MAP_END 200
#define PRICE_WEEK 1500
#define FIRST_PRESTIGE_INDEX 17
#define MAX_PRESTIGE 100
#define PRESTIGE_STEP 5
#define CURRENCY_SUBSCRIPTION_BONUS 25

enum _:BoostType
{
    BOOST_CURRENCY,
    BOOST_XP,
    BOOST_COUNT
};

new const BOOST_NAMES[BOOST_COUNT][] = {"Усилитель валюты", "VIP-ускоритель XP"};

new g_Enable[BOOST_COUNT], g_Expires[MAX_PLAYERS + 1][BOOST_COUNT];
new bool:g_TrialUsed[MAX_PLAYERS + 1][BOOST_COUNT];
new g_Vault = INVALID_HANDLE;
new Trie:g_MapSubscriptions;

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);

    RegisterChatCommand("/boost", "OnBoostStatusCommand");
    RegisterChatCommand("/boostinfo", "OnBoostInfoCommand");
    RegisterChatCommand("/boosttrial", "public_IncomBoostTrial");
    RegisterChatCommand("/boostmap", "OnBoostPurchaseMapEnd");
    RegisterChatCommand("/boostweek", "OnBoostPurchaseWeek");
    RegisterChatCommand("/xpboost", "OnXpBoostStatusCommand");
    RegisterChatCommand("/xpboosttrial", "public_IncomXpBoostTrial");
    RegisterChatCommand("/xpboostmap", "OnXpBoostPurchaseMapEnd");
    RegisterChatCommand("/xpboostweek", "OnXpBoostPurchaseWeek");

    g_Enable[BOOST_CURRENCY] = register_cvar("amx_incom_boost_enable", "1");
    g_Enable[BOOST_XP] = register_cvar("amx_incom_xp_boost_enable", "1");
    g_MapSubscriptions = TrieCreate();
    VaultSync();
}

RegisterChatCommand(const command[], const callback[])
{
    new fullCommand[32];
    formatex(fullCommand, charsmax(fullCommand), "say %s", command);
    register_clcmd(fullCommand, callback);
    formatex(fullCommand, charsmax(fullCommand), "say_team %s", command);
    register_clcmd(fullCommand, callback);
}

public plugin_cfg()
{
    server_cmd("exec ^"addons/amxmodx/configs/incom_boost.cfg^"");
    server_exec();
    set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
    TrieDestroy(g_MapSubscriptions);
}

public VaultSync()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
    g_Vault = nvault_open("incom_boost");
    if (g_Vault == INVALID_HANDLE)
        log_amx("Unable to open the boost vault");
}

public plugin_natives()
{
    register_library("incom_boost");
    register_native("incom_boost_active", "NativeBoostActive");
    register_native("incom_boost_increase_reward", "NativeIncreaseReward");
    register_native("incom_xp_boost_active", "NativeXpBoostActive");
}

public client_putinserver(id)
{
    LoadBoosts(id);
}

public client_authorized(id)
{
    if (is_user_connected(id))
        LoadBoosts(id);
}

public client_disconnected(id)
{
    arrayset(g_Expires[id], 0, BOOST_COUNT);
    arrayset(g_TrialUsed[id], false, BOOST_COUNT);
}

public NativeBoostActive(plugin, params)
{
    return IsBoostActive(get_param(1), BOOST_CURRENCY);
}

public NativeXpBoostActive(plugin, params)
{
    return IsBoostActive(get_param(1), BOOST_XP);
}

bool:IsBoostActive(id, type)
{
    return id >= 1 && id <= MaxClients && is_user_connected(id)
        && get_pcvar_num(g_Enable[type]) != 0
        && (g_Expires[id][type] == DURATION_ENDMAP || g_Expires[id][type] > get_systime());
}

PrestigeBonus(id)
{
    new prestige = clamp(aes_get_player_level(id) - FIRST_PRESTIGE_INDEX + 1, 0, MAX_PRESTIGE);
    return (prestige / PRESTIGE_STEP) * PRESTIGE_STEP;
}

CurrencyBonus(id)
{
    return PrestigeBonus(id) + (IsBoostActive(id, BOOST_CURRENCY) ? CURRENCY_SUBSCRIPTION_BONUS : 0);
}

public NativeIncreaseReward(plugin, params)
{
    new id = get_param(1), amount = get_param(2);
    new multiplier, quotient, remainder, total, extra;

    if (amount <= 0 || id < 1 || id > MaxClients || !is_user_connected(id)
        || is_user_bot(id) || is_user_hltv(id))
        return amount;

    multiplier = 100 + CurrencyBonus(id);
    quotient = amount / 100;
    remainder = (amount % 100) * multiplier;
    if (quotient > cellmax / multiplier)
        return cellmax;

    total = quotient * multiplier;
    extra = remainder / 100;
    // Preserve the expected bonus for rewards smaller than one currency unit.
    if (remainder % 100 && random_num(1, 100) <= remainder % 100)
        extra++;
    return total + min(extra, cellmax - total);
}

public OnBoostStatusCommand(id)
{
    PrintBoostStatus(id, BOOST_CURRENCY);
    client_print_color(id, print_team_default, "^4[Усилитель]^1 Бонус престижа ^3%d%%^1. Общий бонус ^3%d%%^1.",
        PrestigeBonus(id), CurrencyBonus(id));
}

public OnBoostInfoCommand(id)
{
    client_print_color(id, print_team_default,
        "^4[Усилитель]^1 Подписка даёт +25%% к бонусу престижа за заработанные снежинки и жетоны.");
}

public OnXpBoostStatusCommand(id)
{
    PrintBoostStatus(id, BOOST_XP);
    client_print_color(id, print_team_default, "^4[VIP-ускоритель XP]^1 Даёт +50%% к заработанному опыту AES.");
}

public OnBoostPurchaseMapEnd(id)
{
    PurchaseBoost(id, BOOST_CURRENCY, DURATION_ENDMAP, PRICE_MAP_END);
}

public OnBoostPurchaseWeek(id)
{
    PurchaseBoost(id, BOOST_CURRENCY, DURATION_WEEK, PRICE_WEEK);
}

public OnXpBoostPurchaseMapEnd(id)
{
    PurchaseBoost(id, BOOST_XP, DURATION_ENDMAP, PRICE_MAP_END);
}

public OnXpBoostPurchaseWeek(id)
{
    PurchaseBoost(id, BOOST_XP, DURATION_WEEK, PRICE_WEEK);
}

PurchaseBoost(id, type, duration, price)
{
    new key[40], points;
    if (!CanActivateBoost(id, type, false, key, charsmax(key)))
        return;

    points = aes_get_player_bonus(id);
    if (points < price)
    {
        client_print_color(id, print_team_default,
            "^4[%s]^1 Не хватает очков ANEW. Нужно ^3%d^1.", BOOST_NAMES[type], price);
        return;
    }

    if (aes_set_player_bonus(id, points - price) == AES_RT_YES)
        ActivateBoost(id, type, duration, false, key);
}

public public_IncomBoostUntilMapEnd(id)
{
    return GrantMenuBoost(id, BOOST_CURRENCY, DURATION_ENDMAP, false);
}

public public_IncomBoostOneWeek(id)
{
    return GrantMenuBoost(id, BOOST_CURRENCY, DURATION_WEEK, false);
}

public public_IncomBoostTrial(id)
{
    return GrantMenuBoost(id, BOOST_CURRENCY, DURATION_TRIAL, true);
}

public public_IncomXpBoostUntilMapEnd(id)
{
    return GrantMenuBoost(id, BOOST_XP, DURATION_ENDMAP, false);
}

public public_IncomXpBoostOneWeek(id)
{
    return GrantMenuBoost(id, BOOST_XP, DURATION_WEEK, false);
}

public public_IncomXpBoostTrial(id)
{
    return GrantMenuBoost(id, BOOST_XP, DURATION_TRIAL, true);
}

bool:GrantMenuBoost(id, type, duration, bool:trial)
{
    new key[40];
    if (!CanActivateBoost(id, type, trial, key, charsmax(key)))
        return false;
    ActivateBoost(id, type, duration, trial, key);
    return true;
}

bool:CanActivateBoost(id, type, bool:trial, key[], length)
{
    if (!get_pcvar_num(g_Enable[type]) || g_Vault == INVALID_HANDLE || get_cvar_num("aes_track_pause")
        || !GetBoostKey(id, key, length))
    {
        client_print_color(id, print_team_default, "^4[%s]^1 Подписка сейчас недоступна.", BOOST_NAMES[type]);
        return false;
    }
    if (aes_get_player_exp(id) < 0.0)
    {
        client_print_color(id, print_team_default, "^4[%s]^1 Дождитесь загрузки профиля AES.", BOOST_NAMES[type]);
        return false;
    }
    if (IsBoostActive(id, type))
    {
        client_print_color(id, print_team_default, "^4[%s]^1 Подписка уже активна.", BOOST_NAMES[type]);
        return false;
    }
    if (trial && g_TrialUsed[id][type])
    {
        client_print_color(id, print_team_default, "^4[%s]^1 Пробный период уже использован.", BOOST_NAMES[type]);
        return false;
    }
    return true;
}

ActivateBoost(id, type, duration, bool:trial, const key[])
{
    if (duration == DURATION_ENDMAP)
    {
        new mask;
        TrieGetCell(g_MapSubscriptions, key, mask);
        TrieSetCell(g_MapSubscriptions, key, mask | (1 << type));
        g_Expires[id][type] = DURATION_ENDMAP;
    }
    else
    {
        g_Expires[id][type] = get_systime() + duration;
        if (trial)
            g_TrialUsed[id][type] = true;

        new record[64];
        formatex(record, charsmax(record), "%d %d %d %d",
            max(0, g_Expires[id][BOOST_CURRENCY]), g_TrialUsed[id][BOOST_CURRENCY],
            max(0, g_Expires[id][BOOST_XP]), g_TrialUsed[id][BOOST_XP]);
        nvault_set(g_Vault, key, record);
    }
    PrintBoostStatus(id, type);
}

LoadBoosts(id)
{
    new key[40], record[64], fields[4][16], mask;
    if (!GetBoostKey(id, key, charsmax(key)))
        return;

    // Older records have only the first two fields for the currency subscription.
    if (g_Vault != INVALID_HANDLE && nvault_get(g_Vault, key, record, charsmax(record)))
        parse(record, fields[0], 15, fields[1], 15, fields[2], 15, fields[3], 15);

    TrieGetCell(g_MapSubscriptions, key, mask);
    for (new type; type < BOOST_COUNT; type++)
    {
        g_Expires[id][type] = (mask & (1 << type)) ? DURATION_ENDMAP : str_to_num(fields[type * 2]);
        g_TrialUsed[id][type] = str_to_num(fields[type * 2 + 1]) != 0;
    }
}

bool:GetBoostKey(id, key[], length)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id))
        return false;

    get_user_authid(id, key, length);
    return (equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6)) && contain(key, ":") >= 0;
}

PrintBoostStatus(id, type)
{
    if (!IsBoostActive(id, type))
    {
        client_print_color(id, print_team_default, "^4[%s]^1 Подписка не активна.", BOOST_NAMES[type]);
        return;
    }
    if (g_Expires[id][type] == DURATION_ENDMAP)
    {
        client_print_color(id, print_team_default, "^4[%s]^1 Активен до конца карты.", BOOST_NAMES[type]);
        return;
    }

    new minutes = (g_Expires[id][type] - get_systime() + 59) / 60;
    client_print_color(id, print_team_default, "^4[%s]^1 Активен ещё ^3%d ч %d мин^1.",
        BOOST_NAMES[type], minutes / 60, minutes % 60);
}
