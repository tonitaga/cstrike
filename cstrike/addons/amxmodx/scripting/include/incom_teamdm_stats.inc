#if defined _incom_teamdm_stats_included
    #endinput
#endif
#define _incom_teamdm_stats_included

const TEAMDM_HISTORY_LIMIT = 20;
const TEAMDM_HISTORY_PAGE = 3;
const TEAMDM_STATS_VERSION = 5;
const TEAMDM_STATS_MODES = sizeof MODE_NAMES;
const TEAMDM_LEGACY_STATS_MODES = TEAMDM_MODE_MEAT - TEAMDM_MODE_PLAIN + 1;
const TEAMDM_STATS_V3_MODES = TEAMDM_MODE_RETAKE - TEAMDM_MODE_PLAIN + 1;
const TEAMDM_STATS_V4_MODES = TEAMDM_MODE_BOMBARDMENT - TEAMDM_MODE_PLAIN + 1;

enum _:TeamDmRecord
{
    RECORD_MATCHES,
    RECORD_WINS,
    RECORD_PODIUMS,
    RECORD_BEST,
    RECORD_SECONDARY,
    RECORD_FASTEST,
    RECORD_BEST_MINE_KILLS
};

enum _:TeamDmHistory
{
    HISTORY_MODE,
    HISTORY_TIME,
    HISTORY_OUTCOME,
    HISTORY_SCORE,
    HISTORY_OTHER,
    HISTORY_PERSONAL,
    HISTORY_EXTRA,
    HISTORY_MINE_KILLS,
    HISTORY_MAP[32]
};

enum
{
    MATCH_INCOMPLETE,
    MATCH_VICTORY,
    MATCH_LOSS
};

new g_TeamDmStatsVault = INVALID_HANDLE;
new Float:g_StatsMatchStarted;

PurgeLegacyTeamDmStats()
{
    new const resetKey[] = "legacy_stats_reset";
    if (nvault_get(g_TeamDmStatsVault, resetKey))
        return;

    new dataDir[96], vaultPath[144], journalPath[144];
    get_localinfo("amxx_datadir", dataDir, charsmax(dataDir));
    formatex(vaultPath, charsmax(vaultPath), "%s/vault/incom_teamdm_stats.vault", dataDir);
    formatex(journalPath, charsmax(journalPath), "%s/vault/incom_teamdm_stats.journal", dataDir);
    if (file_exists(vaultPath) || file_exists(journalPath))
    {
        new legacyVault = nvault_open("incom_teamdm_stats");
        if (legacyVault == INVALID_HANDLE)
        {
            log_amx("Unable to clear the retired TeamDM statistics vault.");
            return;
        }
        nvault_prune(legacyVault, 0, 0);
        nvault_close(legacyVault);
        // An empty nVault has only its 10-byte header. Retry on the next map if the write failed.
        if (file_size(vaultPath) != 10 || file_size(journalPath) > 0)
        {
            log_amx("The retired TeamDM statistics vault was not cleared on disk.");
            return;
        }
    }

    nvault_pset(g_TeamDmStatsVault, resetKey, "1");
}

InitTeamDmStats()
{
    g_TeamDmStatsVault = nvault_open("incom_teamdm_match_stats");
    if (g_TeamDmStatsVault == INVALID_HANDLE)
        log_amx("Unable to open TeamDM match statistics vault.");
    else
        PurgeLegacyTeamDmStats();

    register_clcmd("say /stats-teamdm", "ShowTeamDmStatsMenu");
    register_clcmd("say_team /stats-teamdm", "ShowTeamDmStatsMenu");
}

CloseTeamDmStats()
{
    if (g_TeamDmStatsVault != INVALID_HANDLE)
    {
        nvault_close(g_TeamDmStatsVault);
        g_TeamDmStatsVault = INVALID_HANDLE;
    }
}

ReadTeamDmStatNumber(const data[], &position)
{
    if (position < 0)
        return 0;
    new token[16];
    position = argparse(data, position, token, charsmax(token));
    return max(0, str_to_num(token));
}

LoadTeamDmProfile(const auth[], records[TEAMDM_STATS_MODES][TeamDmRecord],
    history[TEAMDM_HISTORY_LIMIT][TeamDmHistory])
{
    // The full profile is one versioned vault value so history and records are saved together.
    static data[4096];
    for (new mode; mode < TEAMDM_STATS_MODES; mode++)
        arrayset(records[mode], 0, TeamDmRecord);
    if (!nvault_get(g_TeamDmStatsVault, auth, data, charsmax(data)))
        return 0;

    new position, version = ReadTeamDmStatNumber(data, position);
    if (version < 1 || version > TEAMDM_STATS_VERSION)
        return 0;

    new recordFields = version == 1 ? RECORD_BEST_MINE_KILLS : TeamDmRecord;
    new storedModes = TEAMDM_STATS_MODES;
    if (version < 3)
        storedModes = TEAMDM_LEGACY_STATS_MODES;
    else if (version == 3)
        storedModes = TEAMDM_STATS_V3_MODES;
    else if (version == 4)
        storedModes = TEAMDM_STATS_V4_MODES;
    for (new mode; mode < storedModes; mode++)
        for (new stat; stat < recordFields; stat++)
            records[mode][stat] = ReadTeamDmStatNumber(data, position);

    new count = min(ReadTeamDmStatNumber(data, position), TEAMDM_HISTORY_LIMIT);
    new historyFields = version == 1 ? HISTORY_MINE_KILLS : HISTORY_MAP;
    for (new i; i < count; i++)
    {
        history[i][HISTORY_MINE_KILLS] = 0;
        for (new field; field < historyFields; field++)
            history[i][field] = ReadTeamDmStatNumber(data, position);
        if (position < 0)
            return i;
        position = argparse(data, position, history[i][HISTORY_MAP], 31);
        if (history[i][HISTORY_MODE] < TEAMDM_MODE_PLAIN || history[i][HISTORY_MODE] >= TEAMDM_MODE_PLAIN + storedModes
            || !history[i][HISTORY_MAP])
            return i;
    }
    return count;
}

SaveTeamDmProfile(const auth[], const records[TEAMDM_STATS_MODES][TeamDmRecord],
    const history[TEAMDM_HISTORY_LIMIT][TeamDmHistory], count)
{
    static data[4096];
    new length = num_to_str(TEAMDM_STATS_VERSION, data, charsmax(data));
    for (new mode; mode < TEAMDM_STATS_MODES; mode++)
        for (new stat; stat < TeamDmRecord; stat++)
            length += formatex(data[length], charsmax(data) - length, " %d", records[mode][stat]);
    length += formatex(data[length], charsmax(data) - length, " %d", count);

    for (new i; i < count; i++)
    {
        for (new field; field < HISTORY_MAP; field++)
            length += formatex(data[length], charsmax(data) - length, " %d", history[i][field]);
        length += formatex(data[length], charsmax(data) - length, " ^"%s^"", history[i][HISTORY_MAP]);
    }
    nvault_set(g_TeamDmStatsVault, auth, data);
}

SaveTeamDmMatch(Array:players, bool:mapEnded, winningTeam)
{
    if (g_TeamDmStatsVault == INVALID_HANDLE || g_Mode < TEAMDM_MODE_PLAIN || g_Mode == TEAMDM_MODE_RETAKE)
        return;

    new bool:solo = g_Mode == TEAMDM_MODE_ARMS || SoloFragsMode(g_Mode);
    new count = ArraySize(players), playedAt = get_systime();
    new elapsed = max(1, floatround(get_gametime() - g_StatsMatchStarted));
    new row[MatchPlayer], entry[TeamDmHistory], map[32];
    get_mapname(map, charsmax(map));
    copy(entry[HISTORY_MAP], charsmax(map), map);
    entry[HISTORY_MODE] = g_Mode;
    entry[HISTORY_TIME] = playedAt;

    for (new place; place < count; place++)
    {
        ArrayGetArray(players, place, row);
        new team = row[MATCH_TEAM];
        if (!row[MATCH_AUTH] || (!solo && team != 1 && team != 2))
            continue;

        new bool:won = solo ? place == 0 : team == winningTeam;
        entry[HISTORY_OUTCOME] = mapEnded ? MATCH_INCOMPLETE : (won ? MATCH_VICTORY : MATCH_LOSS);
        entry[HISTORY_MINE_KILLS] = row[MATCH_MINE_KILLS];
        if (solo)
        {
            entry[HISTORY_SCORE] = place + 1;
            entry[HISTORY_OTHER] = count;
        }
        else if (g_Mode == TEAMDM_MODE_PLAIN)
        {
            entry[HISTORY_SCORE] = g_TeamKills[team];
            entry[HISTORY_OTHER] = g_TeamKills[3 - team];
        }
        else
        {
            entry[HISTORY_SCORE] = g_ObjectiveScore[team];
            entry[HISTORY_OTHER] = g_ObjectiveScore[3 - team];
        }

        new best, secondary;
        switch (g_Mode)
        {
            case TEAMDM_MODE_ARMS:
            {
                best = row[MATCH_PEAK];
                entry[HISTORY_PERSONAL] = row[MATCH_STAGE];
                entry[HISTORY_EXTRA] = row[MATCH_STAGE_KILLS];
            }
            case TEAMDM_MODE_FLAG, TEAMDM_MODE_POINTS:
            {
                best = entry[HISTORY_PERSONAL] = row[MATCH_OBJECTIVES];
                secondary = entry[HISTORY_EXTRA] = row[MATCH_POINTS];
            }
            default:
            {
                best = entry[HISTORY_PERSONAL] = row[MATCH_KILLS];
                secondary = row[MATCH_DAMAGE];
                entry[HISTORY_EXTRA] = row[MATCH_DEATHS];
            }
        }
        RecordTeamDmMatch(row[MATCH_AUTH], entry, best, secondary, elapsed);
    }
}

RecordTeamDmMatch(const auth[], const entry[TeamDmHistory], best, secondary, elapsed)
{
    static records[TEAMDM_STATS_MODES][TeamDmRecord], history[TEAMDM_HISTORY_LIMIT][TeamDmHistory];
    new count = LoadTeamDmProfile(auth, records, history);
    new mode = entry[HISTORY_MODE] - TEAMDM_MODE_PLAIN;
    records[mode][RECORD_MATCHES]++;
    if (entry[HISTORY_OUTCOME] == MATCH_VICTORY)
    {
        records[mode][RECORD_WINS]++;
        if (entry[HISTORY_MODE] == TEAMDM_MODE_ARMS
            && (!records[mode][RECORD_FASTEST] || elapsed < records[mode][RECORD_FASTEST]))
            records[mode][RECORD_FASTEST] = elapsed;
    }
    if ((entry[HISTORY_MODE] == TEAMDM_MODE_ARMS || SoloFragsMode(entry[HISTORY_MODE]))
        && entry[HISTORY_OUTCOME] != MATCH_INCOMPLETE && entry[HISTORY_SCORE] <= 3)
        records[mode][RECORD_PODIUMS]++;
    records[mode][RECORD_BEST] = max(records[mode][RECORD_BEST], best);
    records[mode][RECORD_SECONDARY] = max(records[mode][RECORD_SECONDARY], secondary);
    records[mode][RECORD_BEST_MINE_KILLS] = max(records[mode][RECORD_BEST_MINE_KILLS], entry[HISTORY_MINE_KILLS]);

    count = min(count + 1, TEAMDM_HISTORY_LIMIT);
    for (new i = count - 1; i > 0; i--)
        history[i] = history[i - 1];
    history[0] = entry;
    SaveTeamDmProfile(auth, records, history, count);
}

// Scores follow the player's squad. Outcome is -1/0/1 for unfinished/loss/win.
public incom_retake_player_result(const auth[], score, otherScore, outcome, kills, defuses)
{
    if (g_TeamDmStatsVault == INVALID_HANDLE)
        return;

    if (contain(auth, ":") < 0 || !(equali(auth, "STEAM_", 6) || equali(auth, "VALVE_", 6)))
        return;

    new entry[TeamDmHistory];
    entry[HISTORY_MODE] = TEAMDM_MODE_RETAKE;
    entry[HISTORY_TIME] = get_systime();
    entry[HISTORY_OUTCOME] = outcome < 0 ? MATCH_INCOMPLETE : (outcome ? MATCH_VICTORY : MATCH_LOSS);
    entry[HISTORY_SCORE] = score;
    entry[HISTORY_OTHER] = otherScore;
    entry[HISTORY_PERSONAL] = kills;
    entry[HISTORY_EXTRA] = defuses;
    get_mapname(entry[HISTORY_MAP], 31);
    RecordTeamDmMatch(auth, entry, entry[HISTORY_PERSONAL], entry[HISTORY_EXTRA], 0);
}

bool:CanViewTeamDmStats(id)
{
    return IsHuman(id) && g_TeamDmStatsVault != INVALID_HANDLE && g_MatchAuth[id][0]
        && !IsVoteActive() && !is_vote_started();
}

public ShowTeamDmStatsMenu(id)
{
    if (!CanViewTeamDmStats(id))
    {
        if (IsHuman(id) && !IsVoteActive() && !is_vote_started())
            client_print_color(id, print_team_default, "^4[TeamDM]^1 Личная статистика сейчас недоступна.");
        return PLUGIN_HANDLED;
    }

    new menu = menu_create("\yМатчи и рекорды", "SelectTeamDmStats");
    menu_additem(menu, "История матчей");
    menu_additem(menu, "Личные рекорды");
    menu_setprop(menu, MPROP_EXITNAME, "Назад");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectTeamDmStats(id, menu, item)
{
    menu_destroy(menu);
    if (!CanViewTeamDmStats(id))
        return PLUGIN_HANDLED;

    if (item == MENU_EXIT)
        client_cmd(id, "say /menu-stats");
    else if (item == 0)
        ShowTeamDmHistoryMenu(id);
    else if (item == 1)
        ShowTeamDmRecordsMenu(id);
    return PLUGIN_HANDLED;
}

ShowTeamDmHistoryMenu(id)
{
    static records[TEAMDM_STATS_MODES][TeamDmRecord], history[TEAMDM_HISTORY_LIMIT][TeamDmHistory];
    new count = LoadTeamDmProfile(g_MatchAuth[id], records, history);
    if (count <= TEAMDM_HISTORY_PAGE)
    {
        ShowTeamDmHistoryMotd(id, history, count, 0);
        return;
    }

    new menu = menu_create("\yИстория матчей^n\wОт новых матчей к старым", "SelectTeamDmHistoryPage");
    new label[52];
    for (new first; first < count; first += TEAMDM_HISTORY_PAGE)
    {
        formatex(label, charsmax(label), "Матчи %d–%d", first + 1, min(count, first + TEAMDM_HISTORY_PAGE));
        menu_additem(menu, label);
    }
    menu_setprop(menu, MPROP_EXITNAME, "Назад");
    menu_display(id, menu);
}

public SelectTeamDmHistoryPage(id, menu, item)
{
    menu_destroy(menu);
    if (!CanViewTeamDmStats(id))
        return PLUGIN_HANDLED;
    if (item == MENU_EXIT)
        return ShowTeamDmStatsMenu(id);

    static records[TEAMDM_STATS_MODES][TeamDmRecord], history[TEAMDM_HISTORY_LIMIT][TeamDmHistory];
    new count = LoadTeamDmProfile(g_MatchAuth[id], records, history);
    ShowTeamDmHistoryMotd(id, history, count, item);
    return PLUGIN_HANDLED;
}

ShowTeamDmRecordsMenu(id)
{
    new menu = menu_create("\yЛичные рекорды", "SelectTeamDmRecords");
    for (new i; i < TEAMDM_STATS_MODES; i++)
        menu_additem(menu, MODE_NAMES[i]);
    menu_setprop(menu, MPROP_EXITNAME, "Назад");
    menu_display(id, menu);
}

public SelectTeamDmRecords(id, menu, item)
{
    menu_destroy(menu);
    if (!CanViewTeamDmStats(id))
        return PLUGIN_HANDLED;
    if (item == MENU_EXIT)
        return ShowTeamDmStatsMenu(id);
    if (item < 0 || item >= TEAMDM_STATS_MODES)
        return PLUGIN_HANDLED;

    static records[TEAMDM_STATS_MODES][TeamDmRecord], history[TEAMDM_HISTORY_LIMIT][TeamDmHistory];
    LoadTeamDmProfile(g_MatchAuth[id], records, history);
    ShowTeamDmRecordMotd(id, item, records[item]);
    return PLUGIN_HANDLED;
}

new const TEAMDM_STATS_STYLE[] = "<meta charset=utf-8><style>body{background:#10182b;color:#e8f2ff;font:14px Verdana}h2,b{color:#ffd55d}table{width:100%;border-collapse:collapse}td{padding:5px;border-bottom:1px solid #375071}small{color:#afc7e9}</style>";

ShowTeamDmHistoryMotd(id, const history[TEAMDM_HISTORY_LIMIT][TeamDmHistory], count, page)
{
    new motd[1536], map[160], date[20], result[52], personal[100];
    new first = clamp(page, 0, max(0, count - 1) / TEAMDM_HISTORY_PAGE) * TEAMDM_HISTORY_PAGE;
    new last = min(count, first + TEAMDM_HISTORY_PAGE);
    new length = formatex(motd, charsmax(motd), "%s<h2>Мои матчи</h2>", TEAMDM_STATS_STYLE);
    if (!count)
        add(motd, charsmax(motd), "<p>Завершённых матчей пока нет.</p>");
    else
    {
        length += formatex(motd[length], charsmax(motd) - length,
            "<small>Матчи %d–%d из %d</small><table>", first + 1, last, count);
        for (new i = first; i < last; i++)
        {
            EscapeMotdName(history[i][HISTORY_MAP], map, charsmax(map));
            format_time(date, charsmax(date), "%d.%m.%Y %H:%M", history[i][HISTORY_TIME]);
            FormatTeamDmHistoryRow(history[i], result, charsmax(result), personal, charsmax(personal));
            new outcome = history[i][HISTORY_OUTCOME];
            new outcomeName[48];
            copy(outcomeName, charsmax(outcomeName),
                outcome == MATCH_VICTORY ? "Победа" : (outcome == MATCH_LOSS ? "Поражение" : "Цель не достигнута"));
            if (history[i][HISTORY_MODE] == TEAMDM_MODE_RETAKE)
            {
                length += formatex(motd[length], charsmax(motd) - length,
                    "<tr><td><b>%s</b><br>%s<br><small>%s</small><td>%s<br><small>%s</small>",
                    MODE_NAMES[TEAMDM_MODE_RETAKE - TEAMDM_MODE_PLAIN], map, date, result, outcomeName);
                continue;
            }
            length += formatex(motd[length], charsmax(motd) - length,
                "<tr><td><b>%s</b><br>%s<br><small>%s</small><td>%s<br>%s<br><small>%s · мины %d</small>",
                MODE_NAMES[history[i][HISTORY_MODE] - TEAMDM_MODE_PLAIN], map, date, result, personal,
                outcomeName, history[i][HISTORY_MINE_KILLS]);
        }
        add(motd, charsmax(motd), "</table>");
    }
    show_motd(id, motd, "Мои матчи");
}

FormatTeamDmHistoryRow(const entry[TeamDmHistory], result[], resultLen, personal[], personalLen)
{
    new mode = entry[HISTORY_MODE], value = entry[HISTORY_PERSONAL], extra = entry[HISTORY_EXTRA];
    if (mode == TEAMDM_MODE_ARMS || SoloFragsMode(mode))
        formatex(result, resultLen, "Место %d из %d", entry[HISTORY_SCORE], entry[HISTORY_OTHER]);
    else
        formatex(result, resultLen, "Счёт %d:%d", entry[HISTORY_SCORE], entry[HISTORY_OTHER]);

    switch (mode)
    {
        case TEAMDM_MODE_ARMS: FormatTeamDmStage(value, extra, personal, personalLen);
        case TEAMDM_MODE_FLAG: formatex(personal, personalLen, "Доставок: %d", value);
        case TEAMDM_MODE_POINTS: formatex(personal, personalLen, "Захваты %d · очки %d,%02d",
            value, extra / TEAMDM_POINT_PRECISION, extra % TEAMDM_POINT_PRECISION);
        case TEAMDM_MODE_RETAKE: personal[0] = 0;
        default: formatex(personal, personalLen, "Убийства %d · смерти %d", value, extra);
    }
}

FormatTeamDmStage(stage, kills, output[], length)
{
    stage = clamp(stage, 0, KNIFE_STAGE);
    if (stage == KNIFE_STAGE)
        formatex(output, length, "Этап %d · %s", stage + 1, ARMS_LABELS[stage]);
    else
        formatex(output, length, "Этап %d · %s %d/%d", stage + 1, ARMS_LABELS[stage], kills, KILLS_PER_WEAPON);
}

ShowTeamDmRecordMotd(id, modeIndex, const record[TeamDmRecord])
{
    new motd[1536], value[100];
    formatex(motd, charsmax(motd), "%s<h2>%s</h2>", TEAMDM_STATS_STYLE, MODE_NAMES[modeIndex]);
    if (!record[RECORD_MATCHES])
        add(motd, charsmax(motd), "<p>Завершённых матчей в этом режиме пока нет.</p>");
    else
    {
        format(motd, charsmax(motd), "%s<table><tr><td>Матчи<td>%d<tr><td>Победы<td>%d", motd,
            record[RECORD_MATCHES], record[RECORD_WINS]);
        new mode = modeIndex + TEAMDM_MODE_PLAIN;
        if (mode != TEAMDM_MODE_RETAKE)
            format(motd, charsmax(motd), "%s<tr><td>Рекорд убийств подарками<td>%d", motd, record[RECORD_BEST_MINE_KILLS]);
        if (mode == TEAMDM_MODE_ARMS || SoloFragsMode(mode))
            format(motd, charsmax(motd), "%s<tr><td>Финишей в топ-3<td>%d", motd, record[RECORD_PODIUMS]);

        switch (mode)
        {
            case TEAMDM_MODE_ARMS:
            {
                FormatTeamDmStage(record[RECORD_BEST] / KILLS_PER_WEAPON, record[RECORD_BEST] % KILLS_PER_WEAPON,
                    value, charsmax(value));
                format(motd, charsmax(motd), "%s<tr><td>Лучший прогресс<td>%s", motd, value);
                if (record[RECORD_FASTEST])
                    format(motd, charsmax(motd), "%s<tr><td>Быстрейшая победа<td>%d:%02d", motd,
                        record[RECORD_FASTEST] / 60, record[RECORD_FASTEST] % 60);
            }
            case TEAMDM_MODE_FLAG:
                format(motd, charsmax(motd), "%s<tr><td>Рекорд доставок<td>%d", motd, record[RECORD_BEST]);
            case TEAMDM_MODE_POINTS:
                format(motd, charsmax(motd), "%s<tr><td>Рекорд захватов<td>%d<tr><td>Рекорд личных очков<td>%d,%02d", motd,
                    record[RECORD_BEST], record[RECORD_SECONDARY] / TEAMDM_POINT_PRECISION,
                    record[RECORD_SECONDARY] % TEAMDM_POINT_PRECISION);
            case TEAMDM_MODE_RETAKE:
                format(motd, charsmax(motd), "%s<tr><td>Рекорд убийств<td>%d<tr><td>Рекорд обезвреживаний C4<td>%d", motd,
                    record[RECORD_BEST], record[RECORD_SECONDARY]);
            default:
                format(motd, charsmax(motd), "%s<tr><td>Рекорд убийств<td>%d<tr><td>Рекорд урона<td>%d", motd,
                    record[RECORD_BEST], record[RECORD_SECONDARY]);
        }
        add(motd, charsmax(motd), "</table>");
    }
    show_motd(id, motd, MODE_NAMES[modeIndex]);
}
