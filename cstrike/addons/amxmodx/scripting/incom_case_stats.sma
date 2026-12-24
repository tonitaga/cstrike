#include <amxmodx>
#include <nvault>
#include <incom_case_stats>
#include <incom_newyear_gifts>
#include <incom_tokens>
#include <sqlx>

#pragma dynamic 16384

#define CASE_STATS_MAX 2147483000
#define CASE_OPENING_BATCH_LIMIT CASE_STOCK_MAX
#define CASE_RECENT_SKINS_WINDOW 200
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
new g_HistoryBoundary[MAX_PLAYERS + 1], bool:g_HistoryNewer[MAX_PLAYERS + 1];

#include <incom_case_history_sql>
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
    set_task(10.0, "RetryPendingCaseHistory", .flags = "b");
}

public plugin_end()
{
    CloseInventoryTop();
    if (g_CaseHistoryDb != Empty_Handle && SQL_SetAffinity("sqlite"))
        SQL_FreeHandle(g_CaseHistoryDb);
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
}

public VaultSync()
{
    SyncStatsVault();
}

public RetryPendingCaseHistory()
{
    static current;
    new key[40], auth[80], rangeKey[64], head, last;
    for (new seen; seen < MaxClients; seen++)
    {
        current = current % MaxClients + 1;
        if (!GetPlayerKey(current, key, charsmax(key)))
            continue;
        ReadPendingHistoryHead(key, rangeKey, charsmax(rangeKey), head, last);
        if (!last)
            continue;
        PrepareCaseHistory(key, auth, charsmax(auth), last);
        break;
    }
}

public client_disconnected(id)
{
    g_HistoryBoundary[id] = 0;
    g_HistoryNewer[id] = false;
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
    new id = get_param(1), key[40], auth[80], deltas[CaseStat], stats[CaseStat];
    if (!GetPlayerKey(id, key, charsmax(key)) || !ReadStatDeltas(deltas)
        || deltas[StatCases] < 1 || deltas[StatCases] > CASE_OPENING_BATCH_LIMIT)
        return 0;

    new count = deltas[StatCases];
    new skins[CASE_OPENING_BATCH_LIMIT], groups[CASE_OPENING_BATCH_LIMIT], credits[CASE_OPENING_BATCH_LIMIT];
    get_array(7, skins, count);
    get_array(8, groups, count);
    get_array(9, credits, count);
    new tokens = get_param(10) != 0;

    LoadStats(key, stats);
    new rangeKey[64], head, last;
    ReadPendingHistoryHead(key, rangeKey, charsmax(rangeKey), head, last);
    new previous = max(stats[StatCases], last);
    new bool:connected = PrepareCaseHistory(key, auth, charsmax(auth), previous);
    stats[StatCases] = previous;
    new mask = LoadHistoryMask(key), rows[CASE_OPENING_BATCH_LIMIT][HistoryEntry], recorded;
    count = min(count, CASE_STATS_MAX - previous);
    for (new i; i < count; i++)
    {
        if (groups[i] < 0 || groups[i] >= sizeof HISTORY_GROUPS || !(mask & (1 << groups[i]))
            || skins[i] < 0 || skins[i] > 65535 || credits[i] < 0)
            continue;
        rows[recorded][HistoryCaseNumber] = previous + i + 1;
        rows[recorded][HistorySkin] = skins[i];
        rows[recorded][HistoryCredit] = credits[i];
        rows[recorded][HistoryTokens] = tokens;
        recorded++;
    }
    AddStatDeltas(stats, deltas);
    if (count)
    {
        QueuePendingCaseHistory(key, rows, recorded, stats[StatCases]);
        WriteRecentCaseHistory(key, rows, recorded);
    }
    SaveStats(key, stats);
    // Persist the case sequence and outbox before SQLite can commit them.
    if (!SyncStatsVault())
        return 0;
    if (count && connected)
        FlushPendingCaseHistory(key, auth, stats[StatCases]);
    return 1;
}

public NativeRecentSkins(plugin, params)
{
    new id = get_param(1), limit = clamp(get_param(3), 0, CASE_RECENT_SKINS_WINDOW);
    new key[40], stats[CaseStat], skins[CASE_RECENT_SKINS_WINDOW];
    if (!limit || !GetPlayerKey(id, key, charsmax(key)))
        return 0;

    LoadStats(key, stats);
    new count = ReadRecentCaseHistory(key, stats[StatCases], skins, limit);
    if (count)
        set_array(2, skins, count);
    return count;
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
        case 1: ShowHistoryPages(id, g_HistoryBoundary[id] ? g_HistoryBoundary[id] : CASE_STATS_MAX, g_HistoryNewer[id]);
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

bool:ReadCaseHistoryForPlayer(id, auth[], length)
{
    new key[40], stats[CaseStat];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return false;
    LoadStats(key, stats);
    new lastCase = stats[StatCases];
    if (PrepareCaseHistory(key, auth, length, lastCase))
    {
        if (lastCase > stats[StatCases])
        {
            stats[StatCases] = lastCase;
            SaveStats(key, stats);
        }
        return true;
    }
    client_print_color(id, print_team_red, "^4[Статистика]^1 История выпадений временно недоступна.");
    return false;
}

ShowHistoryPages(id, boundary = CASE_STATS_MAX, bool:newer = false)
{
    new auth[80];
    if (!ReadCaseHistoryForPlayer(id, auth, charsmax(auth)))
        return PLUGIN_HANDLED;

    new Handle:query;
    if (newer)
        query = CaseHistoryQuery("SELECT case_no FROM case_history WHERE auth = '%s' AND case_no > %d ORDER BY case_no ASC LIMIT %d",
            auth, boundary, CASE_HISTORY_CHUNK + 1);
    else
        query = CaseHistoryQuery("SELECT case_no FROM case_history WHERE auth = '%s' AND case_no <= %d ORDER BY case_no DESC LIMIT %d",
            auth, boundary, CASE_HISTORY_CHUNK + 1);
    if (query == Empty_Handle)
        return PLUGIN_HANDLED;

    new numbers[CASE_HISTORY_CHUNK], count;
    while (count < sizeof numbers && SQL_MoreResults(query))
    {
        numbers[count++] = SQL_ReadResult(query, 0);
        SQL_NextRow(query);
    }
    new bool:extra = SQL_MoreResults(query) != 0;
    SQL_FreeHandle(query);
    if (!count)
        return ShowCaseHistory(id, 0);

    g_HistoryBoundary[id] = boundary;
    g_HistoryNewer[id] = newer;
    new bool:hasNewer = newer ? extra : boundary < CASE_STATS_MAX;
    new bool:hasOlder = newer || extra;
    if (count <= CASE_HISTORY_PAGE_SIZE && !hasNewer && !hasOlder)
        return ShowCaseHistory(id, numbers[0], numbers[count - 1]);

    new first = numbers[newer ? count - 1 : 0], last = numbers[newer ? 0 : count - 1];
    new menu = menu_create("\yИстория выпадений^n\wВыбери диапазон номеров кейсов", "SelectHistoryPage");
    new info[16];
    if (hasNewer)
    {
        formatex(info, charsmax(info), "n%d", first);
        menu_additem(menu, "Более новые выпадения", info);
        menu_additem(menu, "К последним выпадениям", "latest");
    }
    for (new i; i < count; i += CASE_HISTORY_PAGE_SIZE)
    {
        new end = min(i + CASE_HISTORY_PAGE_SIZE, count) - 1;
        AddHistoryPage(menu, numbers[newer ? count - 1 - i : i], numbers[newer ? count - 1 - end : end]);
    }
    if (hasOlder)
    {
        formatex(info, charsmax(info), "o%d", last - 1);
        menu_additem(menu, "Более старые выпадения", info);
    }
    menu_setprop(menu, MPROP_EXITNAME, "Назад");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

AddHistoryPage(menu, first, last)
{
    new info[24], label[80];
    if (first == last)
        formatex(label, charsmax(label), "Кейс #%d", first);
    else
        formatex(label, charsmax(label), "Кейсы #%d–#%d", last, first);
    formatex(info, charsmax(info), "%d:%d", first, last);
    menu_additem(menu, label, info);
}

public SelectHistoryPage(id, menu, item)
{
    new info[24], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (item == MENU_EXIT)
        return ShowCaseStatsMenu(id);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "latest"))
        return ShowHistoryPages(id);
    if (info[0] == 'n' || info[0] == 'o')
        return ShowHistoryPages(id, str_to_num(info[1]), info[0] == 'n');
    new first[12], last[12];
    strtok2(info, first, charsmax(first), last, charsmax(last), ':');
    return ShowCaseHistory(id, str_to_num(first), str_to_num(last));
}

ShowCaseHistory(id, first, last = 1)
{
    new auth[80], url[256], address[511], row[40];
    if (!GetCaseStatsUrl(id, url, charsmax(url)) || !ReadCaseHistoryForPlayer(id, auth, charsmax(auth)))
        return PLUGIN_HANDLED;

    formatex(address, charsmax(address), "%s%cview=%d-%d#!history;",
        url, contain(url, "?") >= 0 ? '&' : '?', get_systime(), ++g_HistoryView);
    if (first)
    {
        new Handle:query = CaseHistoryQuery("SELECT case_no, skin, credit, tokens FROM case_history WHERE auth = '%s' AND case_no BETWEEN %d AND %d ORDER BY case_no DESC LIMIT %d",
            auth, last, first, CASE_HISTORY_PAGE_SIZE);
        if (query == Empty_Handle)
            return PLUGIN_HANDLED;
        while (SQL_MoreResults(query))
        {
            formatex(row, charsmax(row), "%d,%d,%d,%d;", SQL_ReadResult(query, 0), SQL_ReadResult(query, 1),
                SQL_ReadResult(query, 2), SQL_ReadResult(query, 3));
            if (strlen(address) + strlen(row) > charsmax(address))
                break;
            add(address, charsmax(address), row);
            SQL_NextRow(query);
        }
        SQL_FreeHandle(query);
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
