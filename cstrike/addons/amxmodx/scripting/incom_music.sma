#include <amxmodx>
#include <incom_hud>
#include <amxmisc>
#include <reapi>
#include <nvault>
#include <aes_v>
#include <incom_music>

#define PLUGIN  "Incomsystem music"
#define VERSION "5.1"
#define AUTHOR  "Tonitaga"

new amx_incom_music_enable;
new amx_incom_music_request_timeout;
new amx_incom_music_request_enable;

#define MAX_STR_LENGTH 256
#define ADMIN_FLAG ADMIN_IMMUNITY

#define MUSIC_COMMAND_SAY           "say /music"
#define MUSIC_COMMAND_SAY_TEAM      "say_team /music"
#define MUSIC_STOP_COMMAND_SAY      "say /stop_music"
#define MUSIC_STOP_COMMAND_SAY_TEAM "say_team /stop_music"

new g_SongRequested = false;
new g_SongRequestCounter = 0;
new g_CurrentSong[73], g_CurrentRequester[32], g_WaveSong[73];
new g_QueueMenu[MAX_PLAYERS + 1];
new Trie:g_MusicTitles;
new g_ActiveTrackPath[MAX_STR_LENGTH];
native bool:is_vote_started();

new const g_SondRequestTaskId = 20000;

const SONG_QUEUE_LIMIT = 5;
const SONGS_PER_PAGE = 5;
new g_CatalogStart[MAX_PLAYERS + 1], g_SongPage[MAX_PLAYERS + 1];
enum _:SongRequest
{
    RequestSerial,
    RequestPlayer,
    RequestSong,
    RequestPrice,
    RequestAuth[40]
};
new g_SongQueue[SONG_QUEUE_LIMIT][SongRequest], g_QueueCount, g_RequestSerial;

// Идентификаторы секций
enum Sections {
    MUSIC_NONE_SECTION,
    MUSIC_GREETING_SECTION,
    MUSIC_ROUNDEND_SECTION,
    MUSIC_CATALOG_SECTION,
    MUSIC_WAVE_SECTION,
    MUSIC_WAVE_CLIPS_SECTION
};

// Текущая обрабатываемая секция
new Sections:g_CurrentIniSection = MUSIC_NONE_SECTION;

// Динамические массивы для звуков и их названий
new Array:g_RoundendSounds;
new g_GreetingPath[MAX_STR_LENGTH];

#define MUSIC_WAVE_DEFAULT_TRACKS 10
#define MUSIC_WAVE_MAX_TRACKS 32
#define MUSIC_WAVE_ORDER_SIZE (MUSIC_WAVE_MAX_TRACKS * 11 + 1)
#define MUSIC_WAVE_AUDIO_TASK 20990

new Array:g_CatalogNames, Array:g_CatalogSongs, Array:g_CatalogPaths, Array:g_CatalogOwners;
new Array:g_WaveAnnouncements;
new Trie:g_WaveClips;
new g_IniCatalog = -1;
new g_WaveCatalog = -1;
new g_WaveSource[MAX_STR_LENGTH], g_WaveName[MAX_STR_LENGTH];
new g_AnnouncementSeconds = 8, g_WaveClipSeconds = 18;
new g_WaveLast, g_WaveStep = -1, g_WaveReadyAt, g_LastAnnouncement = -1;
new g_WaveOrder[MUSIC_WAVE_MAX_TRACKS];
new g_WaveTrackCount, g_WaveSongs = MUSIC_WAVE_DEFAULT_TRACKS, g_WaveLength;
new g_MusicVault = INVALID_HANDLE, g_WaveInterval, g_MusicPrice;
new const SOUND_OPTION_NAMES[INCOM_SOUND_COUNT][] = {"Музыка", "Озвучка /voice", "Звуки серий", "Текущая песня на HUD"};
const SOUND_DEFAULT_MUTED = 1 << INCOM_SOUND_STREAK;
new g_SoundMuted[MAX_PLAYERS + 1], bool:g_SoundFromCatalog[MAX_PLAYERS + 1];
new g_EventMusicOwner[MAX_PLAYERS + 1];
// Announcer interplay: interrupted playback resumes after the series ends.
new bool:g_MusicPausedByAnnouncer;
new g_PausedWaveSeconds;
new g_LastMusicFile[MAX_PLAYERS + 1][MAX_STR_LENGTH];
new Float:g_LastMusicAt[MAX_PLAYERS + 1];
new g_PendingMusicFile[MAX_PLAYERS + 1][MAX_STR_LENGTH];
new g_PendingMusicOwner[MAX_PLAYERS + 1];

public FilterMapVoteNative(const name[], index, trap)
{
    return !trap && equal(name, "is_vote_started") ? PLUGIN_HANDLED : PLUGIN_CONTINUE;
}

public plugin_natives()
{
    set_native_filter("FilterMapVoteNative");
    register_library("incom_music");
    register_native("incom_music_wave_active", "NativeMusicWaveActive");
    register_native("incom_sound_enabled", "NativeSoundEnabled");
    register_native("incom_music_play_event", "NativePlayEventMusic");
    register_native("incom_music_stop_event", "NativeStopEventMusic");
}

public NativeMusicWaveActive(plugin, params)
{
    return WaveActive();
}

public NativePlayEventMusic(plugin, params)
{
    if (WaveActive() || IsSongAlreadyRequested())
        return 0;

    new sound[MAX_STR_LENGTH];
    get_string(1, sound, charsmax(sound));
    PlayMusicFile(0, sound, plugin + 1);
    return 1;
}

public NativeStopEventMusic(plugin, params)
{
    for (new id = 1; id <= MaxClients; id++)
        if (g_EventMusicOwner[id] == plugin + 1)
            StopSound(id);
    return 1;
}

public NativeSoundEnabled(plugin, params)
{
    new id = get_param(1), option = get_param(2);
    return id >= 1 && id <= MaxClients && option >= 0 && option < INCOM_SOUND_COUNT && SoundEnabled(id, option);
}

bool:SoundEnabled(id, option)
{
    return !(g_SoundMuted[id] & (1 << option));
}

public plugin_init() 
{
    register_plugin(PLUGIN, VERSION, AUTHOR)
    
    register_logevent("round_end", 2, "1=Round_End")

    register_clcmd(MUSIC_COMMAND_SAY, "ShowCatalogMenu")
    register_clcmd(MUSIC_COMMAND_SAY_TEAM, "ShowCatalogMenu")
    register_clcmd(MUSIC_STOP_COMMAND_SAY, "HandleStopSound")
    register_clcmd(MUSIC_STOP_COMMAND_SAY_TEAM, "HandleStopSound")

    register_clcmd("say /sound-settings", "OpenSoundSettings");
    register_clcmd("say_team /sound-settings", "OpenSoundSettings");
    register_dictionary("incom_music.txt")
}

public plugin_cfg()
{
    bind_pcvar_num(
        create_cvar(
            "amx_incom_music_enable", "1",
            .has_min = true, .min_val = 0.0,
            .has_max = true, .max_val = 1.0,
            .description = "Статус плагина^n\
                            0 - Отключен^n\
                            1 - Включен"
        ),
        amx_incom_music_enable
    );

    bind_pcvar_num(
        create_cvar(
            "amx_incom_music_request_timeout", "60",
            .has_min = true, .min_val = 30.0,
            .has_max = true, .max_val = 180.0,
            .description = "Время воспроизведения заказа до следующей песни или волны, в секундах"
        ),
        amx_incom_music_request_timeout
    );

    bind_pcvar_num(
        create_cvar(
            "amx_incom_music_request_enable", "1",
            .has_min = true, .min_val = 0.0,
            .has_max = true, .max_val = 1.0,
            .description = "Возможность заказать песню^n\
                            0 - Отключен^n\
                            1 - Включен"
        ),
        amx_incom_music_request_enable
    );

    g_MusicPrice = register_cvar("amx_incom_music_catalog_price", "10");
    g_WaveInterval = register_cvar("amx_incom_music_wave_minutes", "20");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_music.cfg^"");
    server_exec();

    g_MusicVault = nvault_open("incom_music");
    if (g_MusicVault == INVALID_HANDLE)
        log_amx("Unable to open music vault");
    else
        LoadWave();
    set_task(1.0, "UpdateMusic", .flags = "b");
}

public plugin_precache()
{
    g_RoundendSounds = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogNames = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogSongs = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogPaths = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogOwners = ArrayCreate(1);
    g_MusicTitles = TrieCreate();
    g_WaveClips = TrieCreate();
    g_WaveAnnouncements = ArrayCreate(MAX_STR_LENGTH);
    LoadMusicConfig();
}

public plugin_end()
{
    if (g_MusicVault != INVALID_HANDLE)
        nvault_close(g_MusicVault);
    g_MusicVault = INVALID_HANDLE;
    ArrayDestroy(g_CatalogNames);
    ArrayDestroy(g_CatalogSongs);
    ArrayDestroy(g_CatalogPaths);
    ArrayDestroy(g_CatalogOwners);
    TrieDestroy(g_MusicTitles);
    TrieDestroy(g_WaveClips);
    ArrayDestroy(g_WaveAnnouncements);
    ArrayDestroy(g_RoundendSounds);
}

stock LoadMusicConfig()
{
    new INIParser:parser = INI_CreateParser();

    INI_SetParseEnd(parser, "OnIniParseEnd");
    INI_SetReaders(parser, "OnIniKeyValue", "OnIniNewSection");

    new bool:result = INI_ParseFile(parser, "addons/amxmodx/configs/incom_music.ini");
    if(!result)
    {
        server_print("[IncomMusic] Failed to read ini file")
    }

    INI_DestroyParser(parser);
}

public OnIniNewSection(INIParser:handle, const section[], bool:invalid_tokens, bool:close_bracket, bool:extra_tokens, curtok, any:data)
{
    g_IniCatalog = -1;
    if (equali(section, "catalog:", 8))
    {
        new title[MAX_STR_LENGTH];
        copy(title, charsmax(title), section[8]);
        trim(title);
        g_CurrentIniSection = MUSIC_NONE_SECTION;
        if (title[0] && FindCatalog(title) < 0)
        {
            g_IniCatalog = ArraySize(g_CatalogNames);
            ArrayPushString(g_CatalogNames, title);
            g_CurrentIniSection = MUSIC_CATALOG_SECTION;
        }
    }
    else if (equali(section, "wave"))
        g_CurrentIniSection = MUSIC_WAVE_SECTION;
    else if (equali(section, "wave_clips"))
        g_CurrentIniSection = MUSIC_WAVE_CLIPS_SECTION;
    else if (equali(section, "greeting"))
        g_CurrentIniSection = MUSIC_GREETING_SECTION;
    else if (equali(section, "roundend"))
        g_CurrentIniSection = MUSIC_ROUNDEND_SECTION;
    else
        g_CurrentIniSection = MUSIC_NONE_SECTION;

    return true;
}

public OnIniKeyValue(INIParser:handle, const key[], const value[], bool:invalid_tokens, bool:equal_token, bool:quotes, curtok, any:data)
{
    new quotelessKey[MAX_STR_LENGTH], quotelessValue[MAX_STR_LENGTH];

    copy(quotelessKey, charsmax(quotelessKey), key);
    copy(quotelessValue, charsmax(quotelessValue), value);

    remove_quotes(quotelessKey);
    remove_quotes(quotelessValue);

    switch(g_CurrentIniSection)
    {
        case MUSIC_CATALOG_SECTION:
        {
            if (quotelessKey[0] && ValidMusicFile(quotelessValue))
            {
                TrieSetString(g_MusicTitles, quotelessValue, quotelessKey);
                ArrayPushString(g_CatalogSongs, quotelessKey);
                ArrayPushString(g_CatalogPaths, quotelessValue);
                ArrayPushCell(g_CatalogOwners, g_IniCatalog);
                PrecacheMusicFile(quotelessValue);
            }
        }
        case MUSIC_WAVE_SECTION:
        {
            if (equali(quotelessKey, "name"))
                copy(g_WaveName, charsmax(g_WaveName), quotelessValue);
            else if (equali(quotelessKey, "catalog"))
                copy(g_WaveSource, charsmax(g_WaveSource), quotelessValue);
            else if (equali(quotelessKey, "tracks"))
                g_WaveSongs = clamp(str_to_num(quotelessValue), 1, MUSIC_WAVE_MAX_TRACKS);
            else if (equali(quotelessKey, "announcement") && ValidMusicFile(quotelessValue))
            {
                ArrayPushString(g_WaveAnnouncements, quotelessValue);
                PrecacheMusicFile(quotelessValue);
            }
            else if (equali(quotelessKey, "announcement_seconds"))
                g_AnnouncementSeconds = clamp(str_to_num(quotelessValue), 1, 120);
            else if (equali(quotelessKey, "clip_seconds"))
                g_WaveClipSeconds = clamp(str_to_num(quotelessValue), 1, 60);
        }
        case MUSIC_WAVE_CLIPS_SECTION:
        {
            if (ValidMusicFile(quotelessKey) && ValidMusicFile(quotelessValue))
            {
                TrieSetString(g_WaveClips, quotelessKey, quotelessValue);
                PrecacheMusicFile(quotelessValue);
            }
        }
        case MUSIC_GREETING_SECTION:
        {
            if (equali(quotelessKey, "track") && ValidMusicFile(quotelessValue))
            {
                copy(g_GreetingPath, charsmax(g_GreetingPath), quotelessValue);
                PrecacheMusicFile(quotelessValue);
            }
        }
        case MUSIC_ROUNDEND_SECTION:
        {
            if (ValidMusicFile(quotelessValue))
            {
                TrieSetString(g_MusicTitles, quotelessValue, quotelessKey);
                ArrayPushString(g_RoundendSounds, quotelessValue);
                PrecacheMusicFile(quotelessValue);
            }
        }
    }

    return true;
}

public OnIniParseEnd(INIParser:handle, bool:halted, any:data)
{
    if (halted)
        return;
    if (g_WaveSource[0] == '#')
        g_WaveCatalog = str_to_num(g_WaveSource[1]) - 1;
    else
        g_WaveCatalog = FindCatalog(g_WaveSource);
    if (g_WaveCatalog < 0 || g_WaveCatalog >= ArraySize(g_CatalogNames))
        g_WaveCatalog = -1;
    for (new i; i < ArraySize(g_CatalogOwners); i++)
        if (g_WaveCatalog >= 0 && ArrayGetCell(g_CatalogOwners, i) == g_WaveCatalog)
            g_WaveTrackCount++;

}

public client_connect(playerId)
{
    g_QueueMenu[playerId] = -1;
    g_CatalogStart[playerId] = 0;
    g_SongPage[playerId] = 0;
    g_SoundMuted[playerId] = SOUND_DEFAULT_MUTED;
    g_SoundFromCatalog[playerId] = false;
}

public client_authorized(playerId, const authId[])
{
    if (g_MusicVault != INVALID_HANDLE && IsMusicAuth(authId))
    {
        new record[12];
        nvault_get(g_MusicVault, authId, record, charsmax(record));
        if (equal(record, "v1 ", 3))
            g_SoundMuted[playerId] = str_to_num(record[3]) & ((1 << INCOM_SOUND_COUNT) - 1);
        else if (str_to_num(record))
            g_SoundMuted[playerId] |= 1 << INCOM_SOUND_MUSIC;
    }

    if (amx_incom_music_enable && SoundEnabled(playerId, INCOM_SOUND_MUSIC) && !WaveActive() && g_GreetingPath[0])
    {
        StopSound(playerId);
        PlayMusicFile(playerId, g_GreetingPath);
    }
}

public client_disconnected(playerId)
{
    for (new i; i < g_QueueCount; i++)
        if (g_SongQueue[i][RequestPlayer] == playerId)
        {
            RemoveSongRequest(i);
            break;
        }
    StopSound(playerId);
}

public client_putinserver(playerId)
{
    StopSound(playerId);
}

public round_end()
{
    if (amx_incom_music_enable)
    {
        if (WaveActive())
            return;
        // Пока песня запрошена, то песни конца раунда не будет
        if (IsSongAlreadyRequested())
        {
            return;
        }

        // Останавливаем музыку у всех
        StopSound(0);

        // Запускаем новую через 0.1с
        set_task(0.1, "PlayRoundEndSound")
    }
}

public PlayRoundEndSound()
{
    if (WaveActive() || IsSongAlreadyRequested())
        return;
    new size = ArraySize(g_RoundendSounds);
    if (size > 0)
    {
        new sound[MAX_STR_LENGTH];
        ArrayGetString(g_RoundendSounds, random_num(0, size - 1), sound, charsmax(sound));
        PlayMusicFile(0, sound);
    }
}

PlayMusicFile(playerId, const sound[], eventOwner = 0)
{
    // The match announcer owns the sound channel: hold the file until it ends.
    if (g_MusicPausedByAnnouncer)
    {
        QueueMusicFile(playerId, sound, eventOwner);
        return;
    }
    new command[MAX_STR_LENGTH + 32];
    formatex(command, charsmax(command), "mp3 play sound/%s", sound);

    if (playerId)
    {
        if (SoundEnabled(playerId, INCOM_SOUND_MUSIC) && !is_user_bot(playerId) && !is_user_hltv(playerId))
        {
            g_EventMusicOwner[playerId] = eventOwner;
            copy(g_LastMusicFile[playerId], charsmax(g_LastMusicFile[]), sound);
            g_LastMusicAt[playerId] = get_gametime();
            client_cmd(playerId, command);
        }
        return;
    }
    for (new target = 1; target <= MaxClients; target++)
        if (is_user_connected(target) && SoundEnabled(target, INCOM_SOUND_MUSIC) && !is_user_bot(target) && !is_user_hltv(target))
        {
            g_EventMusicOwner[target] = eventOwner;
            copy(g_LastMusicFile[target], charsmax(g_LastMusicFile[]), sound);
            g_LastMusicAt[target] = get_gametime();
            client_cmd(target, command);
        }
}

// Holds a file for after the announcer series instead of cutting into it.
QueueMusicFile(playerId, const sound[], eventOwner)
{
    if (playerId)
    {
        if (is_user_connected(playerId) && SoundEnabled(playerId, INCOM_SOUND_MUSIC)
            && !is_user_bot(playerId) && !is_user_hltv(playerId))
        {
            copy(g_PendingMusicFile[playerId], charsmax(g_PendingMusicFile[]), sound);
            g_PendingMusicOwner[playerId] = eventOwner;
        }
        return;
    }
    for (new target = 1; target <= MaxClients; target++)
        if (is_user_connected(target) && SoundEnabled(target, INCOM_SOUND_MUSIC)
            && !is_user_bot(target) && !is_user_hltv(target))
        {
            copy(g_PendingMusicFile[target], charsmax(g_PendingMusicFile[]), sound);
            g_PendingMusicOwner[target] = eventOwner;
        }
}

// The match announcer calls these via callfunc when its series starts and
// ends: music pauses for the series and resumes right after it is over,
// without racing the first clip.
public OnAnnouncerStarted(Float:total)
{
    if (g_MusicPausedByAnnouncer)
        return;

    g_MusicPausedByAnnouncer = true;
    // The step already points to the next clip, including -1 during the final one.
    if (task_exists(MUSIC_WAVE_AUDIO_TASK))
    {
        g_PausedWaveSeconds = g_WaveSong[0] ? g_WaveClipSeconds : g_AnnouncementSeconds;
        remove_task(MUSIC_WAVE_AUDIO_TASK);
    }
    for (new id = 1; id <= MaxClients; id++)
    {
        g_PendingMusicFile[id][0] = 0;
        g_PendingMusicOwner[id] = 0;
        if (!is_user_connected(id))
            continue;
        if (g_LastMusicFile[id][0] && get_gametime() - g_LastMusicAt[id] < 600.0)
        {
            copy(g_PendingMusicFile[id], charsmax(g_PendingMusicFile[]), g_LastMusicFile[id]);
            g_PendingMusicOwner[id] = g_EventMusicOwner[id];
        }
    }
    arrayset(g_EventMusicOwner, 0, sizeof g_EventMusicOwner);
}

public OnAnnouncerFinished()
{
    if (!g_MusicPausedByAnnouncer)
        return;
    g_MusicPausedByAnnouncer = false;
    if (g_PausedWaveSeconds)
    {
        if (amx_incom_music_enable && get_pcvar_num(g_WaveInterval) > 0 && g_MusicVault != INVALID_HANDLE)
            ScheduleWaveAudio(g_PausedWaveSeconds);
        else
            StopSound(0);
        g_PausedWaveSeconds = 0;
    }
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!g_PendingMusicFile[id][0] || !is_user_connected(id))
            continue;
        new file[MAX_STR_LENGTH], owner = g_PendingMusicOwner[id];
        copy(file, charsmax(file), g_PendingMusicFile[id]);
        g_PendingMusicFile[id][0] = 0;
        g_PendingMusicOwner[id] = 0;
        PlayMusicFile(id, file, owner);
    }
}

public HandleStopSound(playerId)
{
    if (!WaveActive() && (get_user_flags(playerId) & ADMIN_FLAG))
    {
        StopSound(0);

        if (!IsSongAlreadyRequested())
        {
            return;
        }

        SetSongRequested(false);
        client_print_color(playerId, print_team_default, "^4[Музыка]^1 Воспроизведение остановлено.");
        CheckMusicSchedule();
    }
    else
    {
        StopSound(playerId);
    }
}

stock StopSound(playerId)
{
    if (playerId)
    {
        g_EventMusicOwner[playerId] = 0;
        g_LastMusicFile[playerId][0] = 0;
        g_LastMusicAt[playerId] = 0.0;
        g_PendingMusicFile[playerId][0] = 0;
        g_PendingMusicOwner[playerId] = 0;
    }
    else
    {
        arrayset(g_EventMusicOwner, 0, sizeof g_EventMusicOwner);
        for (new id = 1; id <= MaxClients; id++)
        {
            g_LastMusicFile[id][0] = 0;
            g_LastMusicAt[id] = 0.0;
            g_PendingMusicFile[id][0] = 0;
            g_PendingMusicOwner[id] = 0;
        }
    }

    // An mp3 stop issued while the announcer speaks would cut the series;
    // playback state is already cleared, the mp3 channel is the announcer's.
    if (g_MusicPausedByAnnouncer)
        return;

    client_cmd(playerId, "mp3 stop");
}

stock IsSongAlreadyRequested()
{
    return g_SongRequested;
}

stock SetSongRequested(value)
{
    new data[1];

    data[0] = value;
    SetSongRequestedData(data);
}

public SetSongRequestedData(data[])
{
    new value = data[0];

    g_SongRequested = value;
    if (task_exists(g_SondRequestTaskId))
    {
        remove_task(g_SondRequestTaskId);
    }

    if (value)
    {
        g_SongRequestCounter = amx_incom_music_request_timeout;
        set_task(1.0, "PollSongRequest", g_SondRequestTaskId, .flags="b");
        return;
    }
}

public PollSongRequest()
{
    --g_SongRequestCounter;
    if (g_SongRequestCounter <= 0)
    {
        SetSongRequested(false);
        CheckMusicSchedule();
    }
}

public pointBonus_RequestSong(playerId)
{
    ShowCatalogMenu(playerId);
    // AES treats a true return as a completed purchase.
    return false;
}

PrecacheMusicFile(const path[])
{
    new file[MAX_STR_LENGTH + 8];
    formatex(file, charsmax(file), "sound/%s", path);
    precache_generic(file);
}

bool:ValidMusicFile(const path[])
{
    if (!path[0] || contain(path, "..") >= 0 || !equal(path[strlen(path) - min(4, strlen(path))], ".mp3"))
        return false;
    for (new i; path[i]; i++)
    {
        new ch = path[i];
        if (!isalnum(ch) && ch != '/' && ch != '_' && ch != '-' && ch != '.')
            return false;
    }
    new file[MAX_STR_LENGTH + 8];
    formatex(file, charsmax(file), "sound/%s", path);
    if (file_exists(file))
        return true;
    log_amx("Missing music file: %s", file);
    return false;
}

FindCatalog(const name[])
{
    new title[MAX_STR_LENGTH];
    for (new i; i < ArraySize(g_CatalogNames); i++)
    {
        ArrayGetString(g_CatalogNames, i, title, charsmax(title));
        if (equali(title, name))
            return i;
    }
    return -1;
}

bool:IsMusicAuth(const auth[])
{
    return (equal(auth, "STEAM_", 6) || equal(auth, "VALVE_", 6)) && contain(auth, ":") >= 0;
}

CatalogPrice(id)
{
    return is_user_admin(id) ? 0 : clamp(get_pcvar_num(g_MusicPrice), 0, 100000);
}

public ShowCatalogMenu(id)
{
    new title[256], label[MAX_STR_LENGTH], data[24], catalogName[96];
    new menu, price, total, start, end, catalog, pages, first, next, len;
    if (is_user_bot(id) || is_user_hltv(id))
        return PLUGIN_HANDLED;

    total = ArraySize(g_CatalogOwners);
    start = g_CatalogStart[id];
    end = start;
    price = CatalogPrice(id);
    menu = menu_create("INCOM Music", "SelectCatalogSong");
    menu_setprop(menu, MPROP_PERPAGE, 0);
    menu_setprop(menu, MPROP_EXIT, MEXIT_FORCE);
    menu_setprop(menu, MPROP_EXITNAME, "Выход");

    if (total)
    {
        // Valid songs are appended in catalog order. Empty catalogs have no rows.
        catalog = ArrayGetCell(g_CatalogOwners, start);
        while (end < total && ArrayGetCell(g_CatalogOwners, end) == catalog)
            end++;
        pages = (end - start + SONGS_PER_PAGE - 1) / SONGS_PER_PAGE;
        first = start + g_SongPage[id] * SONGS_PER_PAGE;
        ArrayGetString(g_CatalogNames, catalog, catalogName, charsmax(catalogName));
        len = formatex(title, charsmax(title), "\y%s \d(%d/%d)^n", catalogName, g_SongPage[id] + 1, pages);
        if (price)
            formatex(title[len], charsmax(title) - len, "\wЗаказать за \y%d ANEW \w· Баланс: \y%d", price, max(0, aes_get_player_bonus(id)));
        else
            copy(title[len], charsmax(title) - len, "\wЗаказ бесплатно");

        for (new song = first; song < min(first + SONGS_PER_PAGE, end); song++)
        {
            ArrayGetString(g_CatalogSongs, song, label, charsmax(label));
            formatex(data, charsmax(data), "%d %d", song, price);
            menu_additem(menu, label, data);
        }
    }
    else
        copy(title, charsmax(title), "\yМузыка^n\dНет доступных песен.");

    menu_setprop(menu, MPROP_TITLE, title);
    for (new slot = menu_items(menu); slot < SONGS_PER_PAGE; slot++)
        menu_addblank2(menu);

    if (end - start < total)
    {
        next = end == total ? 0 : end;
        ArrayGetString(g_CatalogNames, ArrayGetCell(g_CatalogOwners, next), catalogName, charsmax(catalogName));
        formatex(label, charsmax(label), "\yКаталог: \w%s", catalogName);
        formatex(data, charsmax(data), "catalog %d", next);
        menu_additem(menu, label, data);
    }
    else
        menu_addblank2(menu);
    formatex(label, charsmax(label), "Очередь \y%d/%d", g_QueueCount, SONG_QUEUE_LIMIT);
    menu_additem(menu, label, "queue");
    menu_additem(menu, "Настройки звука", "sound");
    if (pages > 1)
    {
        next = (g_SongPage[id] + 1) % pages;
        formatex(data, charsmax(data), "page %d", next);
        menu_additem(menu, next ? "Дальше" : "На первую страницу", data);
    }
    else
        menu_addblank2(menu);

    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public UpdateMusic()
{
    new menu, activeMenu;
    CheckMusicSchedule();
    UpdateMusicHud();
    for (new id = 1; id <= MaxClients; id++)
    {
        if (g_QueueMenu[id] < 0 || !is_user_connected(id))
            continue;
        player_menu_info(id, menu, activeMenu);
        if (activeMenu == g_QueueMenu[id])
            ShowSongQueue(id);
    }
}

bool:MapVoteUsesMusicHud()
{
    return LibraryExists("map_manager_core", LibType_Library) && is_vote_started();
}

UpdateMusicHud()
{
    new players[MAX_PLAYERS], count, id, title[96], playing[192];
    new Float:now = get_gametime();

    // Map Manager uses channel 4 for its countdown and optional vote results.
    if (!amx_incom_music_enable || g_MusicPausedByAnnouncer || MapVoteUsesMusicHud())
        return;

    if (IsSongAlreadyRequested())
        formatex(playing, charsmax(playing), "%s^nЗаказал: %s  ·  %d сек.", g_CurrentSong, g_CurrentRequester, g_SongRequestCounter);
    else if (WaveActive() && task_exists(MUSIC_WAVE_AUDIO_TASK))
    {
        if (g_WaveSong[0])
            formatex(playing, charsmax(playing), "%s^nМузыкальная волна  ·  %d сек.", g_WaveSong, max(0, g_WaveReadyAt - get_systime()));
        else
            copy(playing, charsmax(playing), g_WaveName);
    }

    get_players(players, count, "ch");
    set_hudmessage(168, 226, 242, -1.0, 0.045, 0, 0.0, 1.35, 0.0, 0.0, HUD_MUSIC);
    for (new i; i < count; i++)
    {
        id = players[i];
        if (!g_LastMusicFile[id][0] || !SoundEnabled(id, INCOM_SOUND_MUSIC) || !SoundEnabled(id, INCOM_SOUND_MUSIC_HUD))
            continue;

        if (playing[0] && equal(g_LastMusicFile[id], g_ActiveTrackPath))
            show_hudmessage(id, "%s", playing);
        else if (g_EventMusicOwner[id])
            show_hudmessage(id, "Bhop");
        // The client sends no end notification for greetings or round-end clips.
        else if (now - g_LastMusicAt[id] < 5.0 && TrieGetString(g_MusicTitles, g_LastMusicFile[id], title, charsmax(title)))
            show_hudmessage(id, "%s", title);
    }
}

FormatNowPlaying(title[], length)
{
    if (g_MusicPausedByAnnouncer)
        return copy(title, length, "\yМузыка на паузе: идёт объявление^n");
    if (IsSongAlreadyRequested())
        return formatex(title, length, "\yСейчас играет \w· Осталось \y%d сек.^n\w%s^n\dЗаказал: \w%s^n",
            g_SongRequestCounter, g_CurrentSong, g_CurrentRequester);
    if (WaveActive())
    {
        if (g_WaveSong[0] && task_exists(MUSIC_WAVE_AUDIO_TASK))
            return formatex(title, length, "\yМузыкальная волна \w· Осталось \y%d сек.^n\w%s^n",
                max(0, g_WaveReadyAt - get_systime()), g_WaveSong);
        return copy(title, length, "\yМузыкальная волна^n");
    }
    return copy(title, length, "\dСейчас нет активного заказа.^n");
}

ShowSongQueue(id)
{
    new title[890], song[73], playerName[32], cancelData[12], menu, len, owner;
    len = FormatNowPlaying(title, charsmax(title));
    len += formatex(title[len], charsmax(title) - len, "^n\yОчередь песен \w(%d/%d)^n", g_QueueCount, SONG_QUEUE_LIMIT);
    if (!g_QueueCount)
        add(title, charsmax(title), "^n\dОчередь пуста.^n");

    for (new i; i < g_QueueCount; i++)
    {
        owner = g_SongQueue[i][RequestPlayer];
        get_user_name(owner, playerName, charsmax(playerName));
        replace_all(playerName, charsmax(playerName), "\", "/");
        ArrayGetString(g_CatalogSongs, g_SongQueue[i][RequestSong], song, charsmax(song));
        len += formatex(title[len], charsmax(title) - len, "\y%d. \w%s^n    %s%s^n",
            i + 1, song, owner == id ? "\y" : "\d", playerName);
        if (owner == id)
            num_to_str(g_SongQueue[i][RequestSerial], cancelData, charsmax(cancelData));
    }

    menu = menu_create("INCOM Music Queue", "SelectSongQueue");
    menu_setprop(menu, MPROP_TITLE, title);
    if (cancelData[0])
        menu_additem(menu, "Убрать свою песню", cancelData);
    menu_additem(menu, "Обновить", "refresh");
    menu_additem(menu, "Назад", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    g_QueueMenu[id] = menu;
    return PLUGIN_HANDLED;
}

public SelectSongQueue(id, menu, item)
{
    new data[12], access, serial;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, data, charsmax(data));
    g_QueueMenu[id] = -1;
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(data, "back"))
        return ShowCatalogMenu(id);
    if (equal(data, "refresh"))
        return ShowSongQueue(id);

    // The queue may have advanced while this menu was open.
    serial = str_to_num(data);
    for (new i; i < g_QueueCount; i++)
    {
        if (g_SongQueue[i][RequestPlayer] != id || g_SongQueue[i][RequestSerial] != serial)
            continue;
        RemoveSongRequest(i);
        client_print_color(id, print_team_default, "^4[Музыка]^1 Вы убрали свою песню из очереди.");
        return ShowSongQueue(id);
    }
    client_print_color(id, print_team_default, "^4[Музыка]^1 Этой песни уже нет в очереди.");
    return ShowSongQueue(id);
}

public OpenSoundSettings(id)
{
    g_SoundFromCatalog[id] = false;
    return ShowSoundSettings(id);
}

ShowSoundSettings(id)
{
    if (is_user_bot(id) || is_user_hltv(id))
        return PLUGIN_HANDLED;

    new menu = menu_create("\yНастройки звука", "SelectSoundSetting");
    new label[80], info[8];
    for (new option; option < INCOM_SOUND_COUNT; option++)
    {
        formatex(label, charsmax(label), "%s: \y%s", SOUND_OPTION_NAMES[option], SoundEnabled(id, option) ? "ВКЛ" : "ВЫКЛ");
        num_to_str(option, info, charsmax(info));
        menu_additem(menu, label, info);
    }
    menu_additem(menu, "Остановить музыку", "stop");
    menu_additem(menu, "Назад", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectSoundSetting(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
    {
        if (g_SoundFromCatalog[id])
            return ShowCatalogMenu(id);
        client_cmd(id, "say /menu-music");
        return PLUGIN_HANDLED;
    }

    if (equal(info, "stop"))
    {
        HandleStopSound(id);
        return ShowSoundSettings(id);
    }

    new auth[40], record[12], option = str_to_num(info);
    get_user_authid(id, auth, charsmax(auth));
    if (g_MusicVault == INVALID_HANDLE || !IsMusicAuth(auth))
    {
        client_print_color(id, print_team_default, "^4[Звук]^1 Настройка доступна после авторизации.");
        return ShowSoundSettings(id);
    }
    g_SoundMuted[id] ^= 1 << option;
    formatex(record, charsmax(record), "v1 %d", g_SoundMuted[id]);
    nvault_set(g_MusicVault, auth, record);
    if (option == INCOM_SOUND_MUSIC && !SoundEnabled(id, option))
        StopSound(id);
    if (option == INCOM_SOUND_MUSIC_HUD && !SoundEnabled(id, option) && !MapVoteUsesMusicHud())
        ClearIncomHud(id, HUD_MUSIC);
    return ShowSoundSettings(id);
}

public SelectCatalogSong(id, menu, item)
{
    new data[24], action[12], value[12], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, data, charsmax(data));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(data, "queue"))
        return ShowSongQueue(id);
    if (equal(data, "sound"))
    {
        g_SoundFromCatalog[id] = true;
        return ShowSoundSettings(id);
    }
    if (parse(data, action, charsmax(action), value, charsmax(value)) != 2)
        return PLUGIN_HANDLED;
    if (equal(action, "catalog"))
    {
        g_CatalogStart[id] = str_to_num(value);
        g_SongPage[id] = 0;
        return ShowCatalogMenu(id);
    }
    if (equal(action, "page"))
    {
        g_SongPage[id] = str_to_num(value);
        return ShowCatalogMenu(id);
    }
    return RequestCatalogSong(id, str_to_num(action), str_to_num(value));
}

bool:CanRequestSong(id, const auth[])
{
    if (!amx_incom_music_enable)
        client_print_color(id, print_team_default, "^4[Музыка]^1 Музыка на сервере отключена.");
    else if (!amx_incom_music_request_enable)
        client_print_color(id, print_team_default, "^4[Музыка]^1 Заказы песен на сервере отключены.");
    else if (WaveActive())
        client_print_color(id, print_team_default, "^4[Музыка]^1 Сейчас идёт ^3музыкальная волна^1. Заказать песню можно после её окончания.");
    else
    {
        for (new i; i < g_QueueCount; i++)
            if (g_SongQueue[i][RequestPlayer] == id || (IsMusicAuth(auth) && equal(g_SongQueue[i][RequestAuth], auth)))
            {
                client_print_color(id, print_team_default, "^4[Музыка]^1 Ваша песня уже в очереди. Место ^3%d^1.", i + 1);
                return false;
            }
        if (g_QueueCount >= SONG_QUEUE_LIMIT)
        {
            client_print_color(id, print_team_default, "^4[Музыка]^1 Все ^3%d^1 мест в очереди заняты. Попробуйте позже.", SONG_QUEUE_LIMIT);
            return false;
        }
        return true;
    }

    return false;
}

RequestCatalogSong(id, songId, price)
{
    new auth[40];
    if (price != CatalogPrice(id))
    {
        client_print_color(id, print_team_default, "^4[Музыка]^1 Цена изменилась. Выберите песню ещё раз.");
        return ShowCatalogMenu(id);
    }
    get_user_authid(id, auth, charsmax(auth));
    if (!CanRequestSong(id, auth))
        return ShowCatalogMenu(id);

    if (!CheckSongPayment(id, price, false))
        return ShowCatalogMenu(id);

    g_SongQueue[g_QueueCount][RequestSerial] = ++g_RequestSerial;
    g_SongQueue[g_QueueCount][RequestPlayer] = id;
    g_SongQueue[g_QueueCount][RequestSong] = songId;
    g_SongQueue[g_QueueCount][RequestPrice] = price;
    copy(g_SongQueue[g_QueueCount][RequestAuth], charsmax(auth), auth);
    g_QueueCount++;
    CheckMusicSchedule();
    if (g_QueueCount && g_SongQueue[g_QueueCount - 1][RequestPlayer] == id)
        client_print_color(id, print_team_default, "^4[Музыка]^1 Песня добавлена в очередь. Ваше место ^3%d^1.", g_QueueCount);
    return PLUGIN_HANDLED;
}

bool:CheckSongPayment(id, price, bool:charge)
{
    new points;
    if (!price)
        return true;
    points = aes_get_player_bonus(id);
    if (points < 0)
        client_print_color(id, print_team_default, "^4[Музыка]^1 Баланс ANEW пока недоступен. Попробуйте позже.");
    else if (points < price)
        client_print_color(id, print_team_default, "^4[Музыка]^1 Не хватает ANEW. Нужно ^3%d^1, у вас ^3%d^1.", price, points);
    else if (charge && aes_set_player_bonus(id, points - price) != AES_RT_YES)
        client_print_color(id, print_team_default, "^4[Музыка]^1 Не удалось списать ANEW. Попробуйте позже.");
    else
        return true;
    return false;
}

RemoveSongRequest(index)
{
    g_QueueCount--;
    for (new i = index; i < g_QueueCount; i++)
        g_SongQueue[i] = g_SongQueue[i + 1];
}

public CheckMusicSchedule()
{
    new id, songId, price, path[MAX_STR_LENGTH], song[MAX_STR_LENGTH];

    // A due wave takes the next slot before any waiting song.
    CheckMusicWave();
    if (!amx_incom_music_enable || !amx_incom_music_request_enable || g_MusicPausedByAnnouncer
        || IsSongAlreadyRequested() || WaveActive())
        return;

    while (g_QueueCount)
    {
        id = g_SongQueue[0][RequestPlayer];
        songId = g_SongQueue[0][RequestSong];
        price = g_SongQueue[0][RequestPrice];
        RemoveSongRequest(0);
        if (!is_user_connected(id) || !CheckSongPayment(id, price, true))
            continue;

        ArrayGetString(g_CatalogPaths, songId, path, charsmax(path));
        ArrayGetString(g_CatalogSongs, songId, song, charsmax(song));
        copy(g_ActiveTrackPath, charsmax(g_ActiveTrackPath), path);
        copy(g_CurrentSong, charsmax(g_CurrentSong), song);
        get_user_name(id, g_CurrentRequester, charsmax(g_CurrentRequester));
        replace_all(g_CurrentRequester, charsmax(g_CurrentRequester), "\", "/");
        SetSongRequested(true);
        StopSound(0);
        PlayMusicFile(0, path);
        client_print_color(id, print_team_default, "^4[Музыка]^1 Сейчас играет ваша песня «%s».", song);
        break;
    }
}

LoadWave()
{
    new record[MUSIC_WAVE_ORDER_SIZE + 64], values[5][16], order[MUSIC_WAVE_ORDER_SIZE];
    if (nvault_get(g_MusicVault, "wave", record, charsmax(record))
        && parse(record, values[0], 15, values[1], 15, values[2], 15, values[3], 15, values[4], 15, order, charsmax(order)) >= 4)
    {
        g_WaveLast = str_to_num(values[0]);
        g_WaveStep = max(-1, str_to_num(values[1]));
        g_WaveReadyAt = str_to_num(values[3]);
        g_LastAnnouncement = values[4][0] ? str_to_num(values[4]) : -1;
        if (g_WaveStep >= 0 && !RestoreWaveOrder(order))
        {
            if (!order[0] && g_WaveTrackCount >= MUSIC_WAVE_DEFAULT_TRACKS)
            {
                // Preserve the rest of a wave saved by the old circular selection.
                new offset = max(0, str_to_num(values[2])) % g_WaveTrackCount;
                g_WaveLength = MUSIC_WAVE_DEFAULT_TRACKS;
                for (new step; step < g_WaveLength; step++)
                    g_WaveOrder[step] = (offset + step) % g_WaveTrackCount;
            }
            else if (order[0] && g_WaveTrackCount >= g_WaveSongs)
            {
                g_WaveLength = g_WaveSongs;
                SelectWaveOrder();
            }
        }
        if (g_WaveStep >= 0 && g_WaveStep >= g_WaveLength)
        {
            g_WaveStep = -1;
            g_WaveReadyAt = 0;
            SaveWave();
        }
    }
    if (!g_WaveLast)
    {
        g_WaveLast = get_systime();
        SaveWave();
    }
}

bool:RestoreWaveOrder(const order[])
{
    new offset;
    for (new step; step < MUSIC_WAVE_MAX_TRACKS; step++)
    {
        if (order[offset] < '0' || order[offset] > '9')
            return false;
        new slot = str_to_num(order[offset]);
        if (slot < 0 || slot >= g_WaveTrackCount)
            return false;
        for (new earlier; earlier < step; earlier++)
            if (g_WaveOrder[earlier] == slot)
                return false;
        g_WaveOrder[step] = slot;
        while (order[offset] >= '0' && order[offset] <= '9')
            offset++;
        if (!order[offset])
        {
            g_WaveLength = step + 1;
            return true;
        }
        if (order[offset++] != ',')
            return false;
    }
    return false;
}

SelectWaveOrder()
{
    new Array:remaining = ArrayCreate(1, g_WaveTrackCount);
    for (new slot; slot < g_WaveTrackCount; slot++)
        ArrayPushCell(remaining, slot);
    for (new step; step < g_WaveLength; step++)
    {
        new last = g_WaveTrackCount - step - 1;
        new picked = random_num(0, last);
        g_WaveOrder[step] = ArrayGetCell(remaining, picked);
        ArraySetCell(remaining, picked, ArrayGetCell(remaining, last));
    }
    ArrayDestroy(remaining);
}

SaveWave()
{
    new record[MUSIC_WAVE_ORDER_SIZE + 64];
    new length = formatex(record, charsmax(record), "%d %d %d %d %d",
                          g_WaveLast, g_WaveStep, g_WaveOrder[0], g_WaveReadyAt, g_LastAnnouncement);
    if (g_WaveStep >= 0)
        for (new step; step < g_WaveLength; step++)
            length += formatex(record[length], charsmax(record) - length, "%c%d", step ? ',' : ' ', g_WaveOrder[step]);
    nvault_set(g_MusicVault, "wave", record);
    SyncMusicVault();
}

SyncMusicVault()
{
    nvault_close(g_MusicVault);
    g_MusicVault = nvault_open("incom_music");
    if (g_MusicVault == INVALID_HANDLE)
        log_amx("Unable to reopen music vault");
}

bool:WaveActive()
{
    return g_WaveStep >= 0 || g_PausedWaveSeconds > 0 || task_exists(MUSIC_WAVE_AUDIO_TASK) || get_systime() < g_WaveReadyAt;
}

ScheduleWaveAudio(seconds)
{
    g_WaveReadyAt = get_systime() + seconds;
    SaveWave();
    set_task(float(seconds), "ContinueMusicWave", MUSIC_WAVE_AUDIO_TASK);
}

CheckMusicWave()
{
    new minutes = clamp(get_pcvar_num(g_WaveInterval), 0, 1440);
    if (g_MusicVault == INVALID_HANDLE)
        return;
    if (!amx_incom_music_enable || !minutes)
    {
        if (WaveActive())
        {
            remove_task(MUSIC_WAVE_AUDIO_TASK);
            g_PausedWaveSeconds = 0;
            StopSound(0);
            g_WaveStep = -1;
            g_WaveReadyAt = 0;
            SaveWave();
        }
        return;
    }
    new now = get_systime();
    // Keep an overdue wave pending until the request and announcer have finished.
    if (!WaveActive() && !IsSongAlreadyRequested() && !g_MusicPausedByAnnouncer
        && g_WaveTrackCount >= g_WaveSongs && now >= g_WaveLast + minutes * 60)
    {
        g_WaveLast = now;
        g_WaveSong[0] = 0;
        g_WaveStep = 0;
        g_WaveLength = g_WaveSongs;
        SelectWaveOrder();
        StopSound(0);
        client_print(0, print_center, "Начинается «%s»", g_WaveName);
        new announcements = ArraySize(g_WaveAnnouncements);
        if (announcements)
        {
            new announcement[MAX_STR_LENGTH];
            new previous = g_LastAnnouncement;
            if (announcements > 1 && previous >= 0 && previous < announcements)
            {
                g_LastAnnouncement = random_num(0, announcements - 2);
                if (g_LastAnnouncement >= previous)
                    g_LastAnnouncement++;
            }
            else
                g_LastAnnouncement = random_num(0, announcements - 1);

            ArrayGetString(g_WaveAnnouncements, g_LastAnnouncement, announcement, charsmax(announcement));
            ScheduleWaveAudio(g_AnnouncementSeconds);
            copy(g_ActiveTrackPath, charsmax(g_ActiveTrackPath), announcement);
            PlayMusicFile(0, announcement);
            return;
        }
        g_WaveReadyAt = now;
    }
    // The local audio task advances uninterrupted. The deadline resumes an active wave on a new map.
    if (g_WaveStep >= 0 && !task_exists(MUSIC_WAVE_AUDIO_TASK) && now >= g_WaveReadyAt)
        PlayWaveTrack();
}

PlayWaveTrack()
{
    // The match announcer owns the sound channel: the wave holds its step.
    if (g_MusicPausedByAnnouncer || g_MusicVault == INVALID_HANDLE
        || get_pcvar_num(g_WaveInterval) <= 0
        || g_WaveStep < 0 || g_WaveStep >= g_WaveLength)
        return;
    new wanted = g_WaveOrder[g_WaveStep];
    for (new i; i < ArraySize(g_CatalogOwners); i++)
    {
        if (ArrayGetCell(g_CatalogOwners, i) != g_WaveCatalog || wanted-- != 0)
            continue;
        new path[MAX_STR_LENGTH], clip[MAX_STR_LENGTH];
        ArrayGetString(g_CatalogPaths, i, path, charsmax(path));
        ArrayGetString(g_CatalogSongs, i, g_WaveSong, charsmax(g_WaveSong));
        if (!TrieGetString(g_WaveClips, path, clip, charsmax(clip)))
            copy(clip, charsmax(clip), path);

        g_WaveStep = g_WaveStep + 1 == g_WaveLength ? -1 : g_WaveStep + 1;
        ScheduleWaveAudio(g_WaveClipSeconds);
        StopSound(0);
        copy(g_ActiveTrackPath, charsmax(g_ActiveTrackPath), clip);
        PlayMusicFile(0, clip);
        return;
    }
}

public ContinueMusicWave()
{
    if (g_WaveStep >= 0 && amx_incom_music_enable && get_pcvar_num(g_WaveInterval) > 0)
        PlayWaveTrack();
    else
        StopSound(0);
}
