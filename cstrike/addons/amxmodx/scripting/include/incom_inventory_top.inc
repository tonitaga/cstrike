#if defined _incom_inventory_top_included
    #endinput
#endif
#define _incom_inventory_top_included

#define INVENTORY_TOP_SIZE 15
#define INVENTORY_TOP_BATCH 24
#define TASK_INVENTORY_TOP 19371
#define INVENTORY_TOP_PERSONAL_LIMIT 105

new const INVENTORY_TOP_MOTD_HEADER[] = "<meta charset=utf-8><body bgcolor=#181c26 text=#e8edf5>";

enum _:InventoryTopAccount
{
    InventoryAccountKey[40],
    InventoryAccountName[MAX_NAME_LENGTH]
}

enum _:InventoryTopRow
{
    InventoryTopName[MAX_NAME_LENGTH],
    Float:InventoryTopValue,
    InventoryTopCases,
    InventoryTopLegendary,
    InventoryTopKnives
}

new Handle:g_InventoryTopDb = Empty_Handle;
new Array:g_InventoryTopAccounts = Invalid_Array, Array:g_InventoryTopValues = Invalid_Array;
new Trie:g_InventoryTopValuesByAccount = Invalid_Trie;
new bool:g_InventoryTopLoading;
new g_InventoryTopOffset, g_InventoryTopCount;
new g_InventoryTopWaiters[MAX_PLAYERS + 1];
new g_InventoryTopRows[INVENTORY_TOP_SIZE][InventoryTopRow];
new Float:g_InventoryTopPrices[GIFT_COLLECTION_SIZE];

public FilterInventoryTopNatives(const name[], index, trap)
{
    if (!trap && (equal(name, "incom_inventory_prices") || equal(name, "incom_inventory_value")))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public RequestInventoryTop(id)
{
    new key[40], table[64], query[256];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return PLUGIN_HANDLED;

    if (!g_InventoryTopLoading)
    {
        if (!LibraryExists("incom_newyear_gifts", LibType_Library)
            || !incom_inventory_prices(g_InventoryTopPrices, sizeof g_InventoryTopPrices)
            || !GetInventoryTopTable(table, charsmax(table)))
        {
            client_print_color(id, print_team_red, "^4[Статистика]^1 Топ инвентарей временно недоступен.");
            return PLUGIN_HANDLED;
        }

        g_InventoryTopLoading = true;
        g_InventoryTopCount = 0;
        formatex(query, charsmax(query), "SELECT steamid, name FROM `%s` WHERE steamid LIKE 'STEAM_%%' OR steamid LIKE 'VALVE_%%' ORDER BY last_join DESC, id DESC", table);
        SQL_ThreadQuery(g_InventoryTopDb, "OnInventoryTopAccounts", query);
    }
    if (g_InventoryTopAccounts != Invalid_Array)
    {
        new account[InventoryTopAccount];
        copy(account[InventoryAccountKey], charsmax(account[InventoryAccountKey]), key);
        get_user_name(id, account[InventoryAccountName], charsmax(account[InventoryAccountName]));
        AddInventoryTopAccount(account);
    }
    g_InventoryTopWaiters[id] = get_user_userid(id);
    return PLUGIN_HANDLED;
}

bool:GetInventoryTopTable(table[], length)
{
    new type[12], host[64], user[64], pass[64], db[64];
    if (!cvar_exists("csstats_sql_table"))
        return false;
    get_cvar_string("csstats_sql_table", table, length);
    if (!table[0])
        return false;
    for (new i; table[i]; i++)
        if (!isalnum(table[i]) && table[i] != '_')
            return false;

    if (g_InventoryTopDb == Empty_Handle)
    {
        get_cvar_string("csstats_sql_type", type, charsmax(type));
        if (!SQL_SetAffinity(type))
            return false;
        get_cvar_string("csstats_sql_host", host, charsmax(host));
        get_cvar_string("csstats_sql_user", user, charsmax(user));
        get_cvar_string("csstats_sql_pass", pass, charsmax(pass));
        get_cvar_string("csstats_sql_db", db, charsmax(db));
        g_InventoryTopDb = SQL_MakeDbTuple(host, user, pass, db);
    }
    return g_InventoryTopDb != Empty_Handle;
}

public OnInventoryTopAccounts(failState, Handle:query, const error[], errorCode, const data[], size, Float:queueTime)
{
    if (failState != TQUERY_SUCCESS)
    {
        log_amx("Unable to read inventory ranking account names (%d): %s", errorCode, error);
        FinishInventoryTop(false);
        return;
    }

    new account[InventoryTopAccount];
    g_InventoryTopAccounts = ArrayCreate(InventoryTopAccount);
    g_InventoryTopValues = ArrayCreate();
    g_InventoryTopValuesByAccount = TrieCreate();
    for (new id = 1; id <= MaxClients; id++)
        if (GetPlayerKey(id, account[InventoryAccountKey], charsmax(account[InventoryAccountKey])))
        {
            get_user_name(id, account[InventoryAccountName], charsmax(account[InventoryAccountName]));
            AddInventoryTopAccount(account);
        }

    while (SQL_MoreResults(query))
    {
        SQL_ReadResult(query, 0, account[InventoryAccountKey], charsmax(account[InventoryAccountKey]));
        SQL_ReadResult(query, 1, account[InventoryAccountName], charsmax(account[InventoryAccountName]));
        if ((equali(account[InventoryAccountKey], "STEAM_", 6) || equali(account[InventoryAccountKey], "VALVE_", 6))
            && contain(account[InventoryAccountKey], ":") >= 0)
            AddInventoryTopAccount(account);
        SQL_NextRow(query);
    }

    g_InventoryTopOffset = 0;
    set_task(0.1, "ProcessInventoryTopAccounts", TASK_INVENTORY_TOP, .flags = "b");
}

AddInventoryTopAccount(const account[InventoryTopAccount])
{
    if (TrieSetCell(g_InventoryTopValuesByAccount, account[InventoryAccountKey], 0, false))
        ArrayPushArray(g_InventoryTopAccounts, account);
}

public ProcessInventoryTopAccounts()
{
    new account[InventoryTopAccount];
    new size = ArraySize(g_InventoryTopAccounts);
    new stop = min(size, g_InventoryTopOffset + INVENTORY_TOP_BATCH);
    for (; g_InventoryTopOffset < stop; g_InventoryTopOffset++)
    {
        ArrayGetArray(g_InventoryTopAccounts, g_InventoryTopOffset, account);
        new Float:value = incom_inventory_value(account[InventoryAccountKey], g_InventoryTopPrices, sizeof g_InventoryTopPrices);
        if (value > 0.0)
        {
            TrieSetCell(g_InventoryTopValuesByAccount, account[InventoryAccountKey], _:value);
            ArrayPushCell(g_InventoryTopValues, _:value);
            InsertInventoryTopRow(account, value);
        }
    }
    if (g_InventoryTopOffset == size)
        FinishInventoryTop(true);
}

InsertInventoryTopRow(const account[InventoryTopAccount], Float:value)
{
    new place, row[InventoryTopRow], stats[CaseStat];
    while (place < g_InventoryTopCount && value <= g_InventoryTopRows[place][InventoryTopValue])
        place++;
    if (place == INVENTORY_TOP_SIZE)
        return;

    LoadStats(account[InventoryAccountKey], stats);
    copy(row[InventoryTopName], charsmax(row[InventoryTopName]), account[InventoryAccountName]);
    row[InventoryTopValue] = value;
    row[InventoryTopCases] = stats[StatCases];
    row[InventoryTopLegendary] = stats[StatLegendary];
    row[InventoryTopKnives] = stats[StatKnives];

    g_InventoryTopCount = min(g_InventoryTopCount + 1, INVENTORY_TOP_SIZE);
    for (new i = g_InventoryTopCount - 1; i > place; i--)
        for (new field; field < InventoryTopRow; field++)
            g_InventoryTopRows[i][field] = g_InventoryTopRows[i - 1][field];
    for (new field; field < InventoryTopRow; field++)
        g_InventoryTopRows[place][field] = row[field];
}

FinishInventoryTop(bool:success)
{
    static table[1536], motd[1536];
    new personal[INVENTORY_TOP_PERSONAL_LIMIT + 1];
    remove_task(TASK_INVENTORY_TOP);
    if (g_InventoryTopAccounts != Invalid_Array)
        ArrayDestroy(g_InventoryTopAccounts);
    g_InventoryTopLoading = false;

    if (success)
    {
        if (g_InventoryTopCount > 1)
            SortADTArray(g_InventoryTopValues, Sort_Descending, Sort_Float);
        FormatInventoryTop(table, charsmax(motd) - charsmax(INVENTORY_TOP_MOTD_HEADER) - INVENTORY_TOP_PERSONAL_LIMIT);
    }
    for (new id = 1; id <= MaxClients; id++)
    {
        new userid = g_InventoryTopWaiters[id];
        g_InventoryTopWaiters[id] = 0;
        if (!userid || !is_user_connected(id) || get_user_userid(id) != userid)
            continue;
        if (success)
        {
            FormatInventoryTopPersonal(id, personal, charsmax(personal));
            formatex(motd, charsmax(motd), "%s%s%s", INVENTORY_TOP_MOTD_HEADER, personal, table);
            show_motd(id, motd, "Топ инвентарей");
        }
        else
            client_print_color(id, print_team_red, "^4[Статистика]^1 Топ инвентарей временно недоступен.");
    }
    ClearInventoryTopValues();
}

FormatInventoryTopPersonal(id, text[], limit)
{
    new key[40], Float:value;
    if (!GetPlayerKey(id, key, charsmax(key))
        || !TrieGetCell(g_InventoryTopValuesByAccount, key, value) || value <= 0.0)
    {
        copy(text, limit, "<p>Ваш инвентарь пока вне рейтинга.</p>");
        return;
    }

    new count = ArraySize(g_InventoryTopValues), first = 0, end = count;
    // The first equal value gives all players with this value the same rank.
    while (first < end)
    {
        new middle = (first + end) / 2;
        if (Float:ArrayGetCell(g_InventoryTopValues, middle) > value)
            first = middle + 1;
        else
            end = middle;
    }
    formatex(text, limit, "<p>Ваше место <b>%d</b> из %d · %.2f жет.</p>", first + 1, count, value);
}

FormatInventoryTop(motd[], limit)
{
    if (!g_InventoryTopCount)
    {
        copy(motd, limit, "В рейтинге пока нет игроков со скинами.");
        return;
    }

    new columns[INVENTORY_TOP_SIZE][104], required;
    new length = copy(motd, limit, "<table width=100%><tr bgcolor=#303a50><th>#<th>Имя<th>Кейсы<th>Жетоны<th>Легендарки<th>Ножи");
    for (new i; i < g_InventoryTopCount; i++)
    {
        required += 14 + formatex(columns[i], charsmax(columns[]), "<td>%d<td>%.2f<td>%d<td>%d",
            g_InventoryTopRows[i][InventoryTopCases], g_InventoryTopRows[i][InventoryTopValue],
            g_InventoryTopRows[i][InventoryTopLegendary], g_InventoryTopRows[i][InventoryTopKnives]);
    }
    // Reserve room for all rows even when nicknames contain HTML-sensitive characters.
    new nameLimit = min(96, max(0, (limit - length - required - 8) / g_InventoryTopCount));
    new name[97], rank = 1;
    for (new i; i < g_InventoryTopCount; i++)
    {
        if (i > 0 && g_InventoryTopRows[i][InventoryTopValue] != g_InventoryTopRows[i - 1][InventoryTopValue])
            rank = i + 1;
        EncodeInventoryTopName(g_InventoryTopRows[i][InventoryTopName], name, nameLimit);
        length += formatex(motd[length], limit - length, "<tr><td>%d<td>%s%s", rank, name, columns[i]);
    }
    add(motd, limit, "</table>");
}

EncodeInventoryTopName(const input[], output[], limit)
{
    new length;
    for (new i; input[i] && length < limit; )
    {
        new ch = input[i] & 255;
        if (ch == '<' || ch == '>' || ch == '&')
        {
            new size = ch == '&' ? 5 : 4;
            if (length + size > limit)
                break;
            length += copy(output[length], limit - length, ch == '<' ? "&lt;" : ch == '>' ? "&gt;" : "&amp;");
            i++;
            continue;
        }
        new end = i + 1;
        if (ch >= 192)
            while ((input[end] & 192) == 128)
                end++;
        if (length + end - i > limit)
            break;
        while (i < end)
            output[length++] = input[i++];
    }
    output[length] = 0;
}

ClearInventoryTopValues()
{
    if (g_InventoryTopValues != Invalid_Array)
        ArrayDestroy(g_InventoryTopValues);
    if (g_InventoryTopValuesByAccount != Invalid_Trie)
        TrieDestroy(g_InventoryTopValuesByAccount);
}

CloseInventoryTop()
{
    ClearInventoryTopValues();
    if (g_InventoryTopAccounts != Invalid_Array)
        ArrayDestroy(g_InventoryTopAccounts);
    if (g_InventoryTopDb != Empty_Handle)
        SQL_FreeHandle(g_InventoryTopDb);
}
