#include <amxmodx>
#include <reapi>
#include <incom_music>

#define PLUGIN  "Incomsystem TTS"
#define VERSION "1.0"
#define AUTHOR  "Tonitaga"

#define REQUEST_FILE "addons/amxmodx/data/incom_tts/request.txt"
#define REQUEST_TEMP "addons/amxmodx/data/incom_tts/request.tmp"
#define STATUS_FILE  "addons/amxmodx/data/incom_tts/status.txt"
#define SOUND_FILE   "addons/amxmodx/data/incom_tts/voice.wav"

#define TASK_POLL     31000
#define POLL_INTERVAL 0.2
#define POLL_MAX      90
#define PLAYBACK_GUARD 7.0

new amx_incom_tts_enable;
new amx_incom_tts_cooldown;

new g_Busy;
new g_PollCount;
new g_LastUse;
new g_RequestPlayer;
new g_RequestId[32];
new Float:g_PlaybackUntil;

// The match announcer (incom_teamdm_shooting) owns the airwaves while it
// speaks: TTS playback waits for the series to end.
native bool:incom_announcer_busy();
const TASK_SPEAK = 31500;
new g_PendingSpeak[192];

public plugin_natives()
{
    set_native_filter("FilterSoundPreference");
}

public FilterSoundPreference(const name[], index, trap)
{
    return !trap && (equal(name, "incom_sound_enabled") || equal(name, "incom_announcer_busy")) ? PLUGIN_HANDLED : PLUGIN_CONTINUE;
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);

    register_clcmd("say", "OnSay");
    register_clcmd("say_team", "OnSay");

    register_dictionary("incom_tts.txt");

    mkdir("addons/amxmodx/data/incom_tts");
}

public plugin_cfg()
{
    bind_pcvar_num(
        create_cvar(
            "amx_incom_tts_enable", "1",
            .has_min = true, .min_val = 0.0,
            .has_max = true, .max_val = 1.0,
            .description = "Статус плагина^n\
                            0 - Отключен^n\
                            1 - Включен"
        ),
        amx_incom_tts_enable
    );

    bind_pcvar_num(
        create_cvar(
            "amx_incom_tts_cooldown", "10",
            .has_min = true, .min_val = 0.0,
            .has_max = true, .max_val = 120.0,
            .description = "Минимальное время между запросами /voice в секундах"
        ),
        amx_incom_tts_cooldown
    );

    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_tts.cfg^"");
    server_exec();
}

public plugin_end()
{
    FinishRequest();
}

public client_disconnected(playerId)
{
    if (g_RequestPlayer == playerId)
    {
        g_RequestPlayer = 0;
    }
}

public OnSay(playerId)
{
    new said[192];
    read_args(said, charsmax(said));
    remove_quotes(said);
    trim(said);

    if (!equali(said, "/voice", 6) || (said[6] != ' ' && said[6] != EOS))
    {
        return PLUGIN_CONTINUE;
    }

    if (!amx_incom_tts_enable)
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_DISABLED");
        return PLUGIN_HANDLED;
    }

    if (!has_vtc())
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_FAIL");
        return PLUGIN_HANDLED;
    }

    if (!is_user_connected(playerId))
    {
        return PLUGIN_HANDLED;
    }

    if (g_Busy || get_gametime() < g_PlaybackUntil)
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_BUSY");
        return PLUGIN_HANDLED;
    }

    new now = get_systime();
    new elapsed = now - g_LastUse;
    if (g_LastUse && elapsed < amx_incom_tts_cooldown)
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_COOLDOWN", amx_incom_tts_cooldown - elapsed);
        return PLUGIN_HANDLED;
    }

    new text[192];
    if (said[6] == ' ')
    {
        copy(text, charsmax(text), said[7]);
    }

    replace_string(text, charsmax(text), "^n", " ");
    replace_string(text, charsmax(text), "^r", " ");
    trim(text);

    if (text[0] == EOS)
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_USAGE");
        return PLUGIN_HANDLED;
    }

    if (!WriteRequest(text))
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_FAIL");
        return PLUGIN_HANDLED;
    }

    g_Busy = true;
    g_PollCount = 0;
    g_RequestPlayer = playerId;

    set_task(POLL_INTERVAL, "PollTtsStatus", TASK_POLL, .flags = "b");

    return PLUGIN_HANDLED;
}

public PollTtsStatus()
{
    g_PollCount++;

    if (file_exists(STATUS_FILE))
    {
        new line[64];
        new file = fopen(STATUS_FILE, "rt");
        if (file)
        {
            fgets(file, line, charsmax(line));
            fclose(file);
        }

        delete_file(STATUS_FILE);
        new requestId[32], result[8];
        if (parse(line, requestId, charsmax(requestId), result, charsmax(result)) != 2
            || !equal(requestId, g_RequestId))
            return;

        FinishRequest();
        if (equal(result, "OK") && file_exists(SOUND_FILE))
        {
            g_PlaybackUntil = get_gametime() + PLAYBACK_GUARD;
            g_LastUse = get_systime();

            new name[32];
            if (g_RequestPlayer && is_user_connected(g_RequestPlayer))
            {
                get_user_name(g_RequestPlayer, name, charsmax(name));
            }
            else
            {
                copy(name, charsmax(name), "-");
            }

            PlayTtsToAll(name);
        }
        else if (g_RequestPlayer && is_user_connected(g_RequestPlayer))
        {
            client_print_color(g_RequestPlayer, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_FAIL");
        }

        return;
    }

    if (g_PollCount >= POLL_MAX)
    {
        FinishRequest();

        if (g_RequestPlayer && is_user_connected(g_RequestPlayer))
        {
            client_print_color(g_RequestPlayer, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_TTS", LANG_PLAYER, "TTS_HELPER");
        }
    }
}

stock FinishRequest()
{
    g_Busy = false;
    if (file_exists(REQUEST_FILE))
        delete_file(REQUEST_FILE);

    if (task_exists(TASK_POLL))
    {
        remove_task(TASK_POLL);
    }
}

stock PlayTtsToAll(const name[])
{
    if (!has_vtc())
    {
        return;
    }

    // The match announcer owns the airwaves: speech waits for the series.
    if (incom_announcer_busy())
    {
        copy(g_PendingSpeak, charsmax(g_PendingSpeak), name);
        if (!task_exists(TASK_SPEAK))
            set_task(0.5, "RetrySpeak", TASK_SPEAK);
        return;
    }

    new players[MAX_PLAYERS], num;
    get_players(players, num, "ch");

    for (new i = 0; i < num; i++)
    {
        new id = players[i];
        if (get_member(id, m_iJoiningState) != JOINED
            || (LibraryExists("incom_music", LibType_Library) && !incom_sound_enabled(id, INCOM_SOUND_TTS)))
            continue;
        VTC_PlaySound(id, SOUND_FILE);
        client_print(id, print_center, "%L", id, "TTS_PLAYING", name);
    }
}

public RetrySpeak()
{
    if (!g_PendingSpeak[0])
        return;
    if (incom_announcer_busy())
    {
        set_task(0.5, "RetrySpeak", TASK_SPEAK);
        return;
    }
    new name[192];
    copy(name, charsmax(name), g_PendingSpeak);
    g_PendingSpeak[0] = 0;
    PlayTtsToAll(name);
}

stock bool:WriteRequest(const text[])
{
    if (file_exists(STATUS_FILE))
    {
        delete_file(STATUS_FILE);
    }

    if (file_exists(REQUEST_FILE))
    {
        delete_file(REQUEST_FILE);
    }

    formatex(g_RequestId, charsmax(g_RequestId), "%d-%d", get_systime(), random_num(1, 2000000000));
    new file = fopen(REQUEST_TEMP, "wt");
    if (!file)
        return false;

    fprintf(file, "%s^n%s", g_RequestId, text);
    fclose(file);
    return rename_file(REQUEST_TEMP, REQUEST_FILE, 1) != 0;
}
