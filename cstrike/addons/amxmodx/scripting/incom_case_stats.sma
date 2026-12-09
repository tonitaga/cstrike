#include <amxmodx>
#include <nvault>
#include <incom_case_stats>

#define CASE_STATS_MAX 2147483000

enum _:CaseStat
{
    StatCases,
    StatSnowflakes,
    StatTokens,
    StatLegendary,
    StatKnives
}

new g_Vault = INVALID_HANDLE;
new g_MotdUrl;

public plugin_natives()
{
    register_library("incom_case_stats");
    register_native("incom_case_stats_add", "NativeAddStats");
}

public plugin_init()
{
    register_plugin("INCOM Case Statistics", "1.0", "INCOMSYSTEM");
    register_clcmd("say /stats-case", "ShowCaseStats");
    register_clcmd("say_team /stats-case", "ShowCaseStats");
    g_MotdUrl = register_cvar("incom_case_stats_motd_url", "");

    g_Vault = nvault_open("incom_case_stats");
    if (g_Vault == INVALID_HANDLE)
        set_fail_state("Unable to open the lifetime case statistics vault");

    set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
}

// Компакция nvault: close сбрасывает буферизованный журнал на диск в .vault,
// чтобы резкое закрытие консоли (крестик / Ctrl+C) не теряло свежую статистику.
public VaultSync()
{
    if (g_Vault != INVALID_HANDLE)
    {
        nvault_close(g_Vault);
        g_Vault = nvault_open("incom_case_stats");
    }
}

bool:GetPlayerKey(id, key[], length)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id) || g_Vault == INVALID_HANDLE)
        return false;
    get_user_authid(id, key, length);
    return (equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6))
        && contain(key, ":") >= 0 && !equali(key, "STEAM_ID_PENDING");
}

LoadStats(const key[], stats[CaseStat])
{
    new record[96], values[5][16];
    if (!nvault_get(g_Vault, key, record, charsmax(record)))
        return;
    parse(record,
        values[StatCases], charsmax(values[]),
        values[StatSnowflakes], charsmax(values[]),
        values[StatTokens], charsmax(values[]),
        values[StatLegendary], charsmax(values[]),
        values[StatKnives], charsmax(values[]));
    for (new i; i < sizeof stats; i++)
        stats[i] = clamp(str_to_num(values[i]), 0, CASE_STATS_MAX);
}

SaveStats(const key[], const stats[CaseStat])
{
    new record[96];
    formatex(record, charsmax(record), "%d %d %d %d %d",
             stats[StatCases], stats[StatSnowflakes], stats[StatTokens],
             stats[StatLegendary], stats[StatKnives]);
    nvault_set(g_Vault, key, record);
}

public NativeAddStats(plugin, params)
{
    new id = get_param(1), key[40];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return 0;

    new deltas[CaseStat];
    for (new i; i < sizeof deltas; i++)
    {
        deltas[i] = get_param(i + 2);
        if (deltas[i] < 0)
            return 0;
    }
    new stats[CaseStat];
    LoadStats(key, stats);
    for (new i; i < sizeof stats; i++)
    {
        new room = CASE_STATS_MAX - stats[i];
        stats[i] = deltas[i] > room ? CASE_STATS_MAX : stats[i] + deltas[i];
    }
    SaveStats(key, stats);
    return 1;
}

public ShowCaseStats(id)
{
    new key[40], stats[CaseStat], url[256], address[511];
    if (!GetPlayerKey(id, key, charsmax(key)))
    {
        client_print_color(id, print_team_red, "^4[Статистика]^1 Личная статистика доступна после авторизации.");
        return PLUGIN_HANDLED;
    }
    LoadStats(key, stats);
    get_pcvar_string(g_MotdUrl, url, charsmax(url));
    trim(url);
    if (!url[0])
    {
        get_cvar_string("sv_downloadurl", url, charsmax(url));
        trim(url);
        if (!url[0] || strlen(url) > charsmax(url) - 25)
        {
            client_print_color(id, print_team_red, "^4[Статистика]^1 MOTD-страница временно недоступна.");
            return PLUGIN_HANDLED;
        }
        if (url[strlen(url) - 1] != '/')
            add(url, charsmax(url), "/");
        add(url, charsmax(url), "motd/newyear/index.html");
    }
    if ((!equali(url, "http://", 7) && !equali(url, "https://", 8)) || contain(url, "#") >= 0
        || strlen(url) + 72 > charsmax(address))
    {
        client_print_color(id, print_team_red, "^4[Статистика]^1 Неверно настроен адрес MOTD-страницы.");
        return PLUGIN_HANDLED;
    }
    formatex(address, charsmax(address), "%s%ccontentview=3&view=%d#!stats;%d;%d;%d;%d;%d",
             url, contain(url, "?") >= 0 ? '&' : '?', get_systime(),
             stats[StatCases], stats[StatSnowflakes], stats[StatTokens],
             stats[StatLegendary], stats[StatKnives]);
    show_motd(id, address, "Ваша статистика");
    return PLUGIN_HANDLED;
}
