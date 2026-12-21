#if defined _incom_case_history_sql_included
    #endinput
#endif
#define _incom_case_history_sql_included

const CASE_HISTORY_LEGACY_SLOTS = 200;
const CASE_HISTORY_RANGES = 4;
const CASE_HISTORY_CHUNK = CASE_HISTORY_RANGES * CASE_HISTORY_PAGE_SIZE;
new Handle:g_CaseHistoryDb = Empty_Handle;

enum _:CaseHistoryInsert
{
    HISTORY_INSERT_ERROR,
    HISTORY_INSERT_OK,
    HISTORY_INSERT_CONFLICT
};

Handle:CaseHistoryQuery(const formatString[], any:...)
{
    new statement[512];
    vformat(statement, charsmax(statement), formatString, 2);
    new Handle:query = SQL_PrepareQuery(g_CaseHistoryDb, "%s", statement);
    if (SQL_Execute(query))
        return query;

    new error[160];
    SQL_QueryError(query, error, charsmax(error));
    log_amx("Case history SQLite: %s", error);
    SQL_FreeHandle(query);
    return Empty_Handle;
}

bool:CaseHistoryExec(const formatString[], any:...)
{
    new statement[512];
    vformat(statement, charsmax(statement), formatString, 2);
    new Handle:query = CaseHistoryQuery("%s", statement);
    if (query == Empty_Handle)
        return false;
    SQL_FreeHandle(query);
    return true;
}

bool:OpenCaseHistoryDb()
{
    if (!SQL_SetAffinity("sqlite"))
        return false;
    if (g_CaseHistoryDb != Empty_Handle)
        return true;

    new errno, error[160];
    new Handle:tuple = SQL_MakeDbTuple("", "", "", "incom_case_history");
    g_CaseHistoryDb = SQL_Connect(tuple, errno, error, charsmax(error));
    SQL_FreeHandle(tuple);
    if (g_CaseHistoryDb == Empty_Handle)
    {
        log_amx("Could not open case history SQLite (%d): %s", errno, error);
        return false;
    }

    if (CaseHistoryExec("CREATE TABLE IF NOT EXISTS case_history (auth TEXT NOT NULL, case_no INTEGER NOT NULL, skin INTEGER NOT NULL, credit INTEGER NOT NULL, tokens INTEGER NOT NULL, PRIMARY KEY (auth, case_no))")
        && CaseHistoryExec("CREATE TABLE IF NOT EXISTS case_history_accounts (auth TEXT PRIMARY KEY NOT NULL, last_case INTEGER NOT NULL)"))
        return true;

    SQL_FreeHandle(g_CaseHistoryDb);
    g_CaseHistoryDb = Empty_Handle;
    return false;
}

InsertHistoryRow(const auth[], const row[HistoryEntry])
{
    new Handle:query = CaseHistoryQuery("INSERT OR IGNORE INTO case_history (auth, case_no, skin, credit, tokens) VALUES ('%s',%d,%d,%d,%d)",
        auth, row[HistoryCaseNumber], row[HistorySkin], row[HistoryCredit], row[HistoryTokens]);
    if (query == Empty_Handle)
        return HISTORY_INSERT_ERROR;
    new changed = SQL_AffectedRows(query);
    SQL_FreeHandle(query);
    if (changed)
        return HISTORY_INSERT_OK;

    // Keep an identical retry, but never silently discard a different reward.
    query = CaseHistoryQuery("SELECT skin,credit,tokens FROM case_history WHERE auth = '%s' AND case_no = %d",
        auth, row[HistoryCaseNumber]);
    if (query == Empty_Handle)
        return HISTORY_INSERT_ERROR;
    new bool:matches = SQL_MoreResults(query) && SQL_ReadResult(query, 0) == row[HistorySkin]
        && SQL_ReadResult(query, 1) == row[HistoryCredit] && SQL_ReadResult(query, 2) == row[HistoryTokens];
    SQL_FreeHandle(query);
    return matches ? HISTORY_INSERT_OK : HISTORY_INSERT_CONFLICT;
}

bool:ReadVaultHistoryRow(const slot[], row[HistoryEntry])
{
    new text[48], values[HistoryEntry][12];
    if (!nvault_get(g_Vault, slot, text, charsmax(text))
        || parse(text, values[0], 11, values[1], 11, values[2], 11, values[3], 11) != HistoryEntry)
        return false;
    for (new i; i < HistoryEntry; i++)
        row[i] = str_to_num(values[i]);
    return 0 < row[HistoryCaseNumber] <= CASE_STATS_MAX && row[HistorySkin] >= 0 && row[HistorySkin] <= 65535
        && row[HistoryCredit] >= 0 && (row[HistoryTokens] == 0 || row[HistoryTokens] == 1);
}

bool:ImportLegacyCaseHistory(const key[], const auth[], &lastCase)
{
    if (!CaseHistoryExec("BEGIN"))
        return false;
    new slot[64], row[HistoryEntry], bool:ok = true;
    for (new i; i < CASE_HISTORY_LEGACY_SLOTS && ok; i++)
    {
        formatex(slot, charsmax(slot), "history:%s:%d", key, i);
        if (!ReadVaultHistoryRow(slot, row) || (row[HistoryCaseNumber] - 1) % CASE_HISTORY_LEGACY_SLOTS != i)
            continue;
        ok = InsertHistoryRow(auth, row) == HISTORY_INSERT_OK;
        lastCase = max(lastCase, row[HistoryCaseNumber]);
    }
    if (ok && CaseHistoryExec("INSERT INTO case_history_accounts (auth,last_case) VALUES ('%s',%d)", auth, lastCase)
        && CaseHistoryExec("COMMIT"))
        return true;
    CaseHistoryExec("ROLLBACK");
    return false;
}

ReadPendingHistoryHead(const key[], rangeKey[], length, &head, &last)
{
    new record[24], first[12], end[12];
    formatex(rangeKey, length, "history_pending:%s", key);
    head = last = 0;
    if (nvault_get(g_Vault, rangeKey, record, charsmax(record))
        && parse(record, first, charsmax(first), end, charsmax(end)) == 2)
    {
        head = str_to_num(first);
        last = str_to_num(end);
    }
}

SavePendingHistoryHead(const rangeKey[], head, last)
{
    new record[24];
    if (!head && !last)
    {
        nvault_remove(g_Vault, rangeKey);
        return;
    }
    formatex(record, charsmax(record), "%d %d", head, last);
    nvault_set(g_Vault, rangeKey, record);
}

QueuePendingCaseHistory(const key[], const rows[][HistoryEntry], count, lastCase)
{
    new rangeKey[64], record[56], slot[80], head, last;
    ReadPendingHistoryHead(key, rangeKey, charsmax(rangeKey), head, last);
    for (new i; i < count; i++)
    {
        new number = rows[i][HistoryCaseNumber];
        formatex(slot, charsmax(slot), "history_pending_row:%s:%d", key, number);
        formatex(record, charsmax(record), "%d %d %d %d %d", number, rows[i][HistorySkin],
            rows[i][HistoryCredit], rows[i][HistoryTokens], head);
        nvault_set(g_Vault, slot, record);
        head = number;
    }
    SavePendingHistoryHead(rangeKey, head, max(last, lastCase));
}

bool:ReadPendingHistoryRow(const slot[], number, row[HistoryEntry], &next)
{
    new text[56], values[5][12];
    if (!nvault_get(g_Vault, slot, text, charsmax(text))
        || parse(text, values[0], 11, values[1], 11, values[2], 11, values[3], 11, values[4], 11) != 5)
        return false;
    for (new i; i < HistoryEntry; i++)
        row[i] = str_to_num(values[i]);
    next = str_to_num(values[4]);
    return row[HistoryCaseNumber] == number && 0 <= next < number;
}

WriteRecentCaseHistory(const key[], const rows[][HistoryEntry], count)
{
    new slot[64], record[48];
    for (new i; i < count; i++)
    {
        new number = rows[i][HistoryCaseNumber];
        formatex(slot, charsmax(slot), "history_recent:%s:%d", key, (number - 1) % CASE_RECENT_SKINS_WINDOW);
        formatex(record, charsmax(record), "%d %d %d %d", number, rows[i][HistorySkin],
            rows[i][HistoryCredit], rows[i][HistoryTokens]);
        nvault_set(g_Vault, slot, record);
    }
}

ReadRecentCaseHistory(const key[], latest, skins[], limit)
{
    new slot[64], row[HistoryEntry], count;
    for (new number = latest, floor = max(0, latest - CASE_RECENT_SKINS_WINDOW); number > floor && count < limit; number--)
    {
        formatex(slot, charsmax(slot), "history_recent:%s:%d", key, (number - 1) % CASE_RECENT_SKINS_WINDOW);
        if (!ReadVaultHistoryRow(slot, row) || row[HistoryCaseNumber] != number)
        {
            formatex(slot, charsmax(slot), "history:%s:%d", key, (number - 1) % CASE_HISTORY_LEGACY_SLOTS);
            if (!ReadVaultHistoryRow(slot, row) || row[HistoryCaseNumber] != number)
                continue;
        }
        if (row[HistoryCredit])
            continue;
        new bool:seen;
        for (new i; i < count; i++)
            if (skins[i] == row[HistorySkin])
            {
                seen = true;
                break;
            }
        if (!seen)
            skins[count++] = row[HistorySkin];
    }
    return count;
}

bool:FinishCaseHistoryTransaction(const auth[], lastCase, bool:ok)
{
    if (ok && CaseHistoryExec("UPDATE case_history_accounts SET last_case = MAX(last_case,%d) WHERE auth = '%s'", lastCase, auth)
        && CaseHistoryExec("COMMIT"))
        return true;
    CaseHistoryExec("ROLLBACK");
    return false;
}

bool:FlushPendingCaseHistory(const key[], const auth[], &lastCase)
{
    new rangeKey[64], slot[80], head, last, row[HistoryEntry];
    ReadPendingHistoryHead(key, rangeKey, charsmax(rangeKey), head, last);
    if (last < 1 || last > CASE_STATS_MAX)
        return true;
    if (!CaseHistoryExec("BEGIN"))
        return false;

    // Traverse saved drops only, in bounded batches even after a long outage.
    new drained[64], bool:conflicts[64], count, bool:ok = true;
    while (head && count < sizeof drained && ok)
    {
        formatex(slot, charsmax(slot), "history_pending_row:%s:%d", key, head);
        new next;
        new result = ReadPendingHistoryRow(slot, head, row, next) ? InsertHistoryRow(auth, row) : HISTORY_INSERT_ERROR;
        ok = result != HISTORY_INSERT_ERROR;
        conflicts[count] = result == HISTORY_INSERT_CONFLICT;
        drained[count++] = head;
        head = next;
    }
    if (!FinishCaseHistoryTransaction(auth, last, ok))
        return false;

    // Keep an admin-recoverable copy if restored data reused a case number.
    new conflictKey[80], record[56];
    for (new i; i < count; i++)
    {
        formatex(slot, charsmax(slot), "history_pending_row:%s:%d", key, drained[i]);
        if (conflicts[i] && nvault_get(g_Vault, slot, record, charsmax(record)))
        {
            formatex(conflictKey, charsmax(conflictKey), "history_conflict:%s:%d", key, drained[i]);
            nvault_set(g_Vault, conflictKey, record);
            log_amx("Conflicting case history for opening #%d retained in nVault", drained[i]);
        }
    }

    // Move the outbox cursor only after its transaction commits.
    SavePendingHistoryHead(rangeKey, head, head ? last : 0);
    for (new i; i < count; i++)
    {
        formatex(slot, charsmax(slot), "history_pending_row:%s:%d", key, drained[i]);
        nvault_remove(g_Vault, slot);
    }
    lastCase = max(lastCase, last);
    return true;
}

bool:PrepareCaseHistory(const key[], auth[], length, &lastCase)
{
    if (!OpenCaseHistoryDb())
        return false;
    if (SQL_QuoteString(g_CaseHistoryDb, auth, length, key) < 0)
        return false;

    new Handle:query = CaseHistoryQuery("SELECT last_case FROM case_history_accounts WHERE auth = '%s'", auth);
    if (query == Empty_Handle)
        return false;
    new bool:imported = SQL_MoreResults(query) != 0;
    if (imported)
        lastCase = max(lastCase, SQL_ReadResult(query, 0));
    SQL_FreeHandle(query);
    if (!imported && !ImportLegacyCaseHistory(key, auth, lastCase))
        return false;
    FlushPendingCaseHistory(key, auth, lastCase);
    return true;
}
