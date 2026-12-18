#include <amxmodx>
#include <nvault>
#include <incom_case_stats>
#include <incom_newyear_gifts>
#include <sqlx>

#define CASE_STATS_MAX 2147483000
#define CASE_HISTORY_LIMIT 200
#define CASE_HISTORY_PAGE_SIZE 7
#define CASE_HISTORY_DEFAULT_MASK 28

new const HISTORY_GROUPS[][] = {"Обычные", "Редкие", "Эпические", "Легендарное оружие", "Ножи"};

enum _:HistoryEntry
{
    HistoryCaseNumber,
    HistorySkin,
    HistoryCredit,
    HistoryTokens
}

enum _:CaseStat
{
    StatCases,
    StatSnowflakes,
    StatTokens,
    StatLegendary,
    StatKnives
}

new g_Vault = INVALID_HANDLE;
new g_MotdUrl, g_HistoryView;

#include <incom_inventory_top>

public plugin_natives()
{
    set_native_filter("FilterInventoryTopNatives");
    register_library("incom_case_stats");
    register_native("incom_case_stats_add", "NativeAddStats");
    register_native("incom_case_stats_record_openings", "NativeRecordOpenings");
    register_native("incom_case_stats_recent_skins", "NativeRecentSkins");
}

public plugin_init()
{
    register_plugin("INCOM Case Statistics", "1.0", "INCOMSYSTEM");
    register_clcmd("say /stats-case", "ShowCaseStatsMenu");
    register_clcmd("say_team /stats-case", "ShowCaseStatsMenu");
    register_clcmd("say /topinv", "RequestInventoryTop");
    register_clcmd("say_team /topinv", "RequestInventoryTop");
    g_MotdUrl = register_cvar("incom_case_stats_motd_url", "");

    g_Vault = nvault_open("incom_case_stats");
    if (g_Vault == INVALID_HANDLE)
        set_fail_state("Unable to open the lifetime case statistics vault");

    set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
    CloseInventoryTop();
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
}

public VaultSync()
{
    SyncStatsVault();
}

bool:SyncStatsVault()
{
    if (g_Vault == INVALID_HANDLE)
        return false;

    nvault_close(g_Vault);
    g_Vault = nvault_open("incom_case_stats");
    if (g_Vault == INVALID_HANDLE)
    {
        set_fail_state("Unable to reopen the lifetime case statistics vault");
        return false;
    }
    return true;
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

    new deltas[CaseStat], stats[CaseStat];
    if (!ReadStatDeltas(deltas))
        return 0;
    LoadStats(key, stats);
    AddStatDeltas(stats, deltas);
    SaveStats(key, stats);
    return params < 7 || !get_param(7) || SyncStatsVault();
}

bool:ReadStatDeltas(deltas[CaseStat])
{
    for (new i; i < sizeof deltas; i++)
    {
        deltas[i] = get_param(i + 2);
        if (deltas[i] < 0)
            return false;
    }
    return true;
}

AddStatDeltas(stats[CaseStat], const deltas[CaseStat])
{
    for (new i; i < sizeof stats; i++)
    {
        new room = CASE_STATS_MAX - stats[i];
        stats[i] = deltas[i] > room ? CASE_STATS_MAX : stats[i] + deltas[i];
    }
}

public NativeRecordOpenings(plugin, params)
{
    new id = get_param(1), key[40], deltas[CaseStat], stats[CaseStat];
    if (!GetPlayerKey(id, key, charsmax(key)) || !ReadStatDeltas(deltas)
        || deltas[StatCases] < 1 || deltas[StatCases] > CASE_HISTORY_LIMIT)
        return 0;

    new count = deltas[StatCases];
    new skins[CASE_HISTORY_LIMIT], groups[CASE_HISTORY_LIMIT], credits[CASE_HISTORY_LIMIT];
    get_array(7, skins, count);
    get_array(8, groups, count);
    get_array(9, credits, count);
    new tokens = get_param(10) != 0;

    LoadStats(key, stats);
    new mask = LoadHistoryMask(key), slot[56], record[48];
    count = min(count, CASE_STATS_MAX - stats[StatCases]);
    for (new i; i < count; i++)
    {
        new number = stats[StatCases] + i + 1;
        HistorySlotKey(key, number, slot, charsmax(slot));
        if (groups[i] < 0 || groups[i] >= sizeof HISTORY_GROUPS || !(mask & (1 << groups[i]))
            || skins[i] < 0 || skins[i] > 65535 || credits[i] < 0)
        {
            nvault_remove(g_Vault, slot);
            continue;
        }
        formatex(record, charsmax(record), "%d %d %d %d", number, skins[i], credits[i], tokens);
        nvault_set(g_Vault, slot, record);
    }
    AddStatDeltas(stats, deltas);
    SaveStats(key, stats);
    return SyncStatsVault();
}

public NativeRecentSkins(plugin, params)
{
    new id = get_param(1), limit = clamp(get_param(3), 0, CASE_HISTORY_LIMIT);
    new key[40], stats[CaseStat], entry[HistoryEntry], skins[CASE_HISTORY_LIMIT], count;
    if (!limit || !GetPlayerKey(id, key, charsmax(key)))
        return 0;

    LoadStats(key, stats);
    new latest = stats[StatCases], stop = max(0, latest - CASE_HISTORY_LIMIT);
    for (new number = latest; number > stop && count < limit; number--)
    {
        if (!LoadHistoryEntry(key, number, entry) || entry[HistoryCredit])
            continue;
        new bool:seen;
        for (new i; i < count; i++)
            if (skins[i] == entry[HistorySkin])
            {
                seen = true;
                break;
            }
        if (!seen)
            skins[count++] = entry[HistorySkin];
    }
    if (count)
        set_array(2, skins, count);
    return count;
}

HistorySlotKey(const key[], number, slot[], length)
{
    formatex(slot, length, "history:%s:%d", key, (number - 1) % CASE_HISTORY_LIMIT);
}

bool:LoadHistoryEntry(const key[], number, entry[HistoryEntry])
{
    new slot[56], text[48], values[HistoryEntry][12];
    HistorySlotKey(key, number, slot, charsmax(slot));
    if (!nvault_get(g_Vault, slot, text, charsmax(text))
        || parse(text, values[0], 11, values[1], 11, values[2], 11, values[3], 11) != HistoryEntry)
        return false;
    for (new i; i < HistoryEntry; i++)
        entry[i] = str_to_num(values[i]);
    return entry[HistoryCaseNumber] == number;
}

LoadHistoryMask(const key[])
{
    new setting[56], value[8];
    formatex(setting, charsmax(setting), "history_filter:%s", key);
    if (!nvault_get(g_Vault, setting, value, charsmax(value)))
        return CASE_HISTORY_DEFAULT_MASK;
    return str_to_num(value) & ((1 << sizeof HISTORY_GROUPS) - 1);
}

public ShowCaseStatsMenu(id)
{
    new key[40];
    if (!GetPlayerKey(id, key, charsmax(key)))
    {
        client_print_color(id, print_team_red, "^4[Статистика]^1 Личная статистика доступна после авторизации.");
        return PLUGIN_HANDLED;
    }
    new menu = menu_create("\yСтатистика кейсов", "SelectCaseStatsMenu");
    menu_additem(menu, "Общая статистика");
    menu_additem(menu, "История выпадений");
    menu_additem(menu, "Настройки истории");
    menu_setprop(menu, MPROP_EXITNAME, "Закрыть");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCaseStatsMenu(id, menu, item)
{
    menu_destroy(menu);
    switch (item)
    {
        case 0: ShowCaseStats(id);
        case 1: ShowHistoryPages(id);
        case 2: ShowHistorySettings(id);
    }
    return PLUGIN_HANDLED;
}

ShowHistorySettings(id)
{
    new key[40];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return;
    new menu = menu_create("\yИстория выпадений^n\wЧто записывать при новых открытиях", "SelectHistorySetting");
    new mask = LoadHistoryMask(key), label[80];
    for (new i; i < sizeof HISTORY_GROUPS; i++)
    {
        formatex(label, charsmax(label), "%s \y[%s]", HISTORY_GROUPS[i], mask & (1 << i) ? "Вкл" : "Выкл");
        menu_additem(menu, label);
    }
    menu_additem(menu, "\dНазад");
    menu_setprop(menu, MPROP_EXITNAME, "Закрыть");
    menu_display(id, menu);
}

public SelectHistorySetting(id, menu, item)
{
    menu_destroy(menu);
    if (item == sizeof HISTORY_GROUPS)
        return ShowCaseStatsMenu(id);
    new key[40], setting[56], value[8];
    if (item < 0 || item >= sizeof HISTORY_GROUPS || !GetPlayerKey(id, key, charsmax(key)))
        return PLUGIN_HANDLED;
    formatex(setting, charsmax(setting), "history_filter:%s", key);
    num_to_str(LoadHistoryMask(key) ^ (1 << item), value, charsmax(value));
    nvault_set(g_Vault, setting, value);
    if (SyncStatsVault())
        ShowHistorySettings(id);
    return PLUGIN_HANDLED;
}

ShowHistoryPages(id)
{
    new key[40], stats[CaseStat], entry[HistoryEntry];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return;
    LoadStats(key, stats);
    new pageCount, first, last, latest;
    new menu = menu_create("\yИстория выпадений^n\wВыбери диапазон номеров кейсов", "SelectHistoryPage");
    for (new number = stats[StatCases], stop = max(0, number - CASE_HISTORY_LIMIT); number > stop; number--)
    {
        if (!LoadHistoryEntry(key, number, entry))
            continue;
        if (!latest)
            latest = number;
        if (pageCount == 0)
            first = number;
        last = number;
        if (++pageCount == CASE_HISTORY_PAGE_SIZE)
        {
            AddHistoryPage(menu, first, last);
            pageCount = 0;
        }
    }
    if (pageCount)
        AddHistoryPage(menu, first, last);
    if (menu_items(menu) <= 1)
    {
        menu_destroy(menu);
        ShowCaseHistory(id, latest);
        return;
    }
    menu_additem(menu, "\dНазад", "back");
    menu_setprop(menu, MPROP_BACKNAME, "Пред. страница");
    menu_setprop(menu, MPROP_NEXTNAME, "След. страница");
    menu_setprop(menu, MPROP_EXITNAME, "Закрыть");
    menu_display(id, menu);
}

AddHistoryPage(menu, first, last)
{
    new info[16], label[80];
    if (first == last)
        formatex(label, charsmax(label), "Кейс #%d", first);
    else
        formatex(label, charsmax(label), "Кейсы #%d–#%d", last, first);
    num_to_str(first, info, charsmax(info));
    menu_additem(menu, label, info);
}

public SelectHistoryPage(id, menu, item)
{
    new info[16], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowCaseStatsMenu(id);
    return ShowCaseHistory(id, str_to_num(info));
}

ShowCaseHistory(id, first)
{
    new key[40], stats[CaseStat], entry[HistoryEntry], url[256], address[511], row[40];
    if (!GetPlayerKey(id, key, charsmax(key)) || !GetCaseStatsUrl(id, url, charsmax(url)))
        return PLUGIN_HANDLED;
    LoadStats(key, stats);
    formatex(address, charsmax(address), "%s%cview=%d-%d#!history;",
        url, contain(url, "?") >= 0 ? '&' : '?', get_systime(), ++g_HistoryView);
    for (new number = min(first, stats[StatCases]), stop = max(0, stats[StatCases] - CASE_HISTORY_LIMIT), count;
         number > stop && count < CASE_HISTORY_PAGE_SIZE; number--)
    {
        if (!LoadHistoryEntry(key, number, entry))
            continue;
        formatex(row, charsmax(row), "%d,%d,%d,%d;", number,
            entry[HistorySkin], entry[HistoryCredit], entry[HistoryTokens]);
        if (strlen(address) + strlen(row) > charsmax(address))
            break;
        add(address, charsmax(address), row);
        count++;
    }
    show_motd(id, address, "История выпадений");
    return PLUGIN_HANDLED;
}

ShowCaseStats(id)
{
    new key[40], stats[CaseStat], url[256], address[511];
    if (!GetPlayerKey(id, key, charsmax(key)) || !GetCaseStatsUrl(id, url, charsmax(url)))
        return PLUGIN_HANDLED;
    LoadStats(key, stats);
    formatex(address, charsmax(address), "%s%ccontentview=3&view=%d#!stats;%d;%d;%d;%d;%d",
             url, contain(url, "?") >= 0 ? '&' : '?', get_systime(),
             stats[StatCases], stats[StatSnowflakes], stats[StatTokens],
             stats[StatLegendary], stats[StatKnives]);
    show_motd(id, address, "Ваша статистика");
    return PLUGIN_HANDLED;
}

bool:GetCaseStatsUrl(id, url[], length)
{
    get_pcvar_string(g_MotdUrl, url, length);
    trim(url);
    if (!url[0])
    {
        get_cvar_string("sv_downloadurl", url, length);
        trim(url);
        if (!url[0] || strlen(url) > length - 25)
        {
            client_print_color(id, print_team_red, "^4[Статистика]^1 MOTD-страница временно недоступна.");
            return false;
        }
        if (url[strlen(url) - 1] != '/')
            add(url, length, "/");
        add(url, length, "motd/newyear/index.html");
    }
    if ((!equali(url, "http://", 7) && !equali(url, "https://", 8)) || contain(url, "#") >= 0
        || strlen(url) + 72 > 510)
    {
        client_print_color(id, print_team_red, "^4[Статистика]^1 Неверно настроен адрес MOTD-страницы.");
        return false;
    }
    return true;
}
