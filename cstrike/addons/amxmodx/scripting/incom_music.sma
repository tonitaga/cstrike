#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <nvault>
#include <aes_v>

#define PLUGIN  "Incomsystem music"
#define VERSION "5.0"
#define AUTHOR  "Tonitaga"

new amx_incom_music_enable;
new amx_incom_music_type;
new amx_incom_music_request_timeout;
new amx_incom_music_request_enable;

#define ADMIN_FLAG ADMIN_IMMUNITY

#define MUSIC_COMMAND_SAY           "say /music"
#define MUSIC_COMMAND_SAY_TEAM      "say_team /music"
#define MUSIC_STOP_COMMAND_SAY      "say /stop_music"
#define MUSIC_STOP_COMMAND_SAY_TEAM "say_team /stop_music"

new g_SongRequested = false;
new g_SongRequestCounter = 0;
new g_SongRequestMenuOnHud = false;

new g_CurrentMusicPackId = -1;

new const g_SondRequestTaskId = 20000;
new const g_MenuDestroyTaskId = 20500;

// Идентификаторы секций
enum Sections {
    MUSIC_NONE_SECTION,
    MUSIC_PACK_SECTION,
    MUSIC_ROUNDEND_SECTION,
    MUSIC_SONG_REQUEST_SECTION,
    MUSIC_CATALOG_SECTION,
    MUSIC_WAVE_SECTION,
    MUSIC_WAVE_CLIPS_SECTION
};

#define MAX_STR_LENGTH 256

// Текущая обрабатываемая секция
new Sections:g_CurrentIniSection = MUSIC_NONE_SECTION;
new g_CurrentSectionName[MAX_STR_LENGTH]

// Динамические массивы для звуков и их названий
new Array:g_SongRequestSounds;
new Array:g_SongRequestSoundNames;
new Array:g_RoundendSounds;
new Array:g_RoundendSoundNames;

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
new g_DeferredLegacyPath[MAX_STR_LENGTH];
new g_MusicVault = INVALID_HANDLE, g_WaveInterval, g_MusicPrice;
new bool:g_MusicMuted[33];

public plugin_natives()
{
    register_library("incom_music");
    register_native("incom_music_wave_active", "NativeMusicWaveActive");
}

public NativeMusicWaveActive(plugin, params)
{
    return WaveActive();
}

public plugin_init() 
{
    register_plugin(PLUGIN, VERSION, AUTHOR)
    
    register_logevent("round_end", 2, "1=Round_End")

    register_clcmd(MUSIC_COMMAND_SAY, "ShowCatalogMenu")
    register_clcmd(MUSIC_COMMAND_SAY_TEAM, "ShowCatalogMenu")
    register_clcmd(MUSIC_STOP_COMMAND_SAY, "HandleStopSound")
    register_clcmd(MUSIC_STOP_COMMAND_SAY_TEAM, "HandleStopSound")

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
            "amx_incom_music_type", "1",
            .has_min = true, .min_val = 1.0,
            .has_max = true, .max_val = 2.0,
            .description = "Тип музыки^n\
                            1 - Incomsystem [Default]^n\
                            2 - Incomsystem [XMas]"
        ),
        amx_incom_music_type
    );

    bind_pcvar_num(
        create_cvar(
            "amx_incom_music_request_timeout", "60",
            .has_min = true, .min_val = 30.0,
            .has_max = true, .max_val = 180.0,
            .description = "Максимальное время ожидания между двумя заказами песен"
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
    g_WaveInterval = register_cvar("amx_incom_music_wave_minutes", "10");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_music.cfg^"");
    server_exec();

    g_MusicVault = nvault_open("incom_music");
    if (g_MusicVault == INVALID_HANDLE)
        log_amx("Unable to open music vault");
    else
    {
        LoadWave();
        if (g_MusicVault != INVALID_HANDLE)
            nvault_get(g_MusicVault, "deferred_song", g_DeferredLegacyPath, charsmax(g_DeferredLegacyPath));
    }
    set_task(1.0, "CheckMusicWave", .flags = "b");
}

public plugin_precache()
{
    CreateArrays();
    g_CatalogNames = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogSongs = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogPaths = ArrayCreate(MAX_STR_LENGTH);
    g_CatalogOwners = ArrayCreate(1);
    g_WaveClips = TrieCreate();
    g_WaveAnnouncements = ArrayCreate(MAX_STR_LENGTH);
    LoadMusicConfig();
}

public plugin_end()
{
    if (g_MusicVault != INVALID_HANDLE)
        nvault_close(g_MusicVault);
    ArrayDestroy(g_CatalogNames);
    ArrayDestroy(g_CatalogSongs);
    ArrayDestroy(g_CatalogPaths);
    ArrayDestroy(g_CatalogOwners);
    TrieDestroy(g_WaveClips);
    ArrayDestroy(g_WaveAnnouncements);
    DestroyArrays();
}

stock CreateArrays()
{
    g_SongRequestSounds = ArrayCreate(MAX_STR_LENGTH);
    g_SongRequestSoundNames = ArrayCreate(MAX_STR_LENGTH);
    g_RoundendSounds = ArrayCreate(MAX_STR_LENGTH);
    g_RoundendSoundNames = ArrayCreate(MAX_STR_LENGTH);
}

stock DestroyArrays()
{
	if (g_SongRequestSounds != Invalid_Array)
		ArrayDestroy(g_SongRequestSounds);

	if (g_SongRequestSoundNames != Invalid_Array)
		ArrayDestroy(g_SongRequestSoundNames);

	if (g_RoundendSounds != Invalid_Array)
		ArrayDestroy(g_RoundendSounds);

	if (g_RoundendSoundNames != Invalid_Array)
		ArrayDestroy(g_RoundendSoundNames);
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
    else if(equal(section, "music_pack"))
    {
        g_CurrentIniSection = MUSIC_PACK_SECTION;
        g_CurrentMusicPackId = -1;
    }
    else if(strfind(section, "request_songs_") != -1) 
    {
        g_CurrentIniSection = MUSIC_SONG_REQUEST_SECTION;
    }
    else if(strfind(section, "roundend_") != -1) 
    {
        g_CurrentIniSection = MUSIC_ROUNDEND_SECTION;
    }
    else 
    {
        g_CurrentIniSection = MUSIC_NONE_SECTION;
    }

    copy(g_CurrentSectionName, charsmax(g_CurrentSectionName), section);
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
        case MUSIC_PACK_SECTION:
        {
            if(equal(quotelessKey, "music_pack"))
            {
                g_CurrentMusicPackId = str_to_num(quotelessValue);
            }
        }
        case MUSIC_SONG_REQUEST_SECTION:
        {
            new musicId = -1;
            if(strfind(g_CurrentSectionName, "request_songs_") != -1)
            {
                new idStr[8];
                copy(idStr, charsmax(idStr), g_CurrentSectionName[strlen("request_songs_")]);
                musicId = str_to_num(idStr);
            }
            
            if(musicId == g_CurrentMusicPackId)
            {
                ArrayPushString(g_SongRequestSounds, quotelessValue);
                ArrayPushString(g_SongRequestSoundNames, quotelessKey);
            }
        }
        
        case MUSIC_ROUNDEND_SECTION:
        {
            new musicId = -1;
            if(strfind(g_CurrentSectionName, "roundend_") != -1)
            {
                new idStr[8];
                copy(idStr, charsmax(idStr), g_CurrentSectionName[strlen("roundend_")]);
                musicId = str_to_num(idStr);
            }
            
            if(musicId == g_CurrentMusicPackId)
            {
                ArrayPushString(g_RoundendSounds, quotelessValue);
                ArrayPushString(g_RoundendSoundNames, quotelessKey);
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

    if(g_CurrentMusicPackId != -1)
    {
        new sound[MAX_STR_LENGTH];

        new songRequestCount = ArraySize(g_SongRequestSounds);
        for (new i = 0; i < songRequestCount; i++)
        {
            ArrayGetString(g_SongRequestSounds, i, sound, charsmax(sound));
            PrecacheMusicFile(sound);
        }

        new roundEndCount = ArraySize(g_RoundendSounds);
        for (new i = 0; i < roundEndCount; i++)
        {
            ArrayGetString(g_RoundendSounds, i, sound, charsmax(sound));
            PrecacheMusicFile(sound);
        }
        
        server_print("[IncomMusic] MusicPack: <%d>, SongRequests: <%d>, RoundEnds: <%d>"
            , g_CurrentMusicPackId
            , songRequestCount
            , roundEndCount
        );
    }
}

public client_connect(playerId)
{
    g_MusicMuted[playerId] = false;
}

public client_authorized(playerId, const authId[])
{
    if (g_MusicVault != INVALID_HANDLE && IsMusicAuth(authId))
        g_MusicMuted[playerId] = nvault_get(g_MusicVault, authId) != 0;

    if (amx_incom_music_enable && !g_MusicMuted[playerId] && !WaveActive())
    {
        StopSound(playerId);

        new size = ArraySize(g_SongRequestSounds);
        if (size <= 0)
        {
            return;
        }

        PlaySound(playerId, g_SongRequestSounds, 0)
    }
}

public client_disconnected(playerId)
{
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
        PlaySound(0, g_RoundendSounds, random_num(0, size - 1))
    }
}

public PlaySound(playerId, Array:arr, soundId)
{
    new sound[MAX_STR_LENGTH];
    ArrayGetString(arr, soundId, sound, charsmax(sound));

    PlayMusicFile(playerId, sound);
}

PlayMusicFile(playerId, const sound[])
{
    new command[MAX_STR_LENGTH + 32];
    formatex(command, charsmax(command), "mp3 play sound/%s", sound);

    if (playerId)
    {
        if (!g_MusicMuted[playerId] && !is_user_bot(playerId) && !is_user_hltv(playerId))
            client_cmd(playerId, command);
        return;
    }
    for (new target = 1; target <= MaxClients; target++)
        if (is_user_connected(target) && !g_MusicMuted[target] && !is_user_bot(target) && !is_user_hltv(target))
            client_cmd(target, command);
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

        new name[128];
        get_user_name(playerId, name, charsmax(name));

        client_print_color(0, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "ADMIN_STOP_SOUND", name);
    }
    else
    {
        StopSound(playerId);
        client_print_color(0, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "PLAYER_STOP_SOUND");
    }
}

stock StopSound(playerId)
{
    client_cmd(playerId, "mp3 stop");
}

stock IsSongRequestMenuOnHud()
{
    return g_SongRequestMenuOnHud;
}

stock SongRequestMenuOnHud(value)
{
    g_SongRequestMenuOnHud = value;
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
        client_print_color(0, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "SOUND_AVAILABLE");
        SetSongRequested(false);
        return;
    }
}

public pointBonus_RequestSong(playerId)
{
    if (!amx_incom_music_request_enable)
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "REQUEST_DISABLED");
        return false;
    }

    if (WaveActive() || g_DeferredLegacyPath[0])
    {
        client_print_color(playerId, print_team_default, "^4[Музыка]^1 Сейчас играет волна или ожидается заказанная песня.");
        return false;
    }

    if (IsSongAlreadyRequested())
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "SOUND_NOT_AVAILABLE", g_SongRequestCounter);
        return false;
    }

    if (IsSongRequestMenuOnHud())
    {
        client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "SOMEONE_SELECTING_SOUND");
        return false;
    }

    ShowMusicRequestMenu(playerId);
    return true;
}

stock MakeInactiveMenuCanceler(playerId, Float:timeout)
{
    set_task(timeout, "InactiveMenuCanceler", g_MenuDestroyTaskId + playerId)
}

stock RemoveInvactiveMenuCanceler(playerId)
{
    remove_task(g_MenuDestroyTaskId + playerId);
}

public InactiveMenuCanceler(taskId)
{
    new playerId = taskId - g_MenuDestroyTaskId;

    menu_cancel(playerId);
    show_menu(playerId, 0, "^n", 1);

    SongRequestMenuOnHud(false);

    client_print_color(0, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "SOUND_AVAILABLE");
}

public ShowMenu(playerId, const callback[])
{
    SongRequestMenuOnHud(true);

    new menu = menu_create("\y>>>>> \rIncomsystem Music Menu \y<<<<<^n \dby >>\rTonitaga\d<<", callback)

    new data[8];
    new menuItem[MAX_STR_LENGTH], soundName[MAX_STR_LENGTH];

    new soundsCount = ArraySize(g_SongRequestSounds);
    for (new i = 0; i < soundsCount; i++)
    {
        num_to_str(i, data, charsmax(data));

        ArrayGetString(g_SongRequestSoundNames, i, soundName, charsmax(soundName))
        if (equal(soundName, ""))
        {
            continue;
        }

        formatex(menuItem, charsmax(menuItem), "\y%s", soundName);
        menu_additem(menu, menuItem, data, 0)
    }
    
    menu_setprop(menu, MPROP_EXIT, MEXIT_ALL)
    menu_display(playerId, menu, 0)

    MakeInactiveMenuCanceler(playerId, 15.0);
}

public ShowMusicRequestMenu(playerId)
{
    ShowMenu(playerId, "MenuCase");
}

public MenuCase(playerId, menu, item)
{
    SongRequestMenuOnHud(false);
    RemoveInvactiveMenuCanceler(playerId);

    if(item == MENU_EXIT)
    {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    return CommonMenuCase(playerId, menu, item);
}

public CommonMenuCase(playerId, menu, item)
{
    new data[6], name[128];
    new access, callback;

    menu_item_getinfo(menu, item, access, data, charsmax(data), name, charsmax(name), callback)
    new soundId = str_to_num(data)

    if (WaveActive())
    {
        ArrayGetString(g_SongRequestSounds, soundId, g_DeferredLegacyPath, charsmax(g_DeferredLegacyPath));
        if (g_MusicVault != INVALID_HANDLE)
        {
            nvault_set(g_MusicVault, "deferred_song", g_DeferredLegacyPath);
            SyncMusicVault();
        }
        client_print_color(playerId, print_team_default, "^4[Музыка]^1 Песня прозвучит после волны.");
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    SetSongRequested(true);
    StopSound(0);
    PlaySound(0, g_SongRequestSounds, soundId);

    get_user_name(playerId, name, charsmax(name));

    new soundName[MAX_STR_LENGTH];
    ArrayGetString(g_SongRequestSoundNames, soundId, soundName, charsmax(soundName))

    client_print_color(0, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_MUSIC", LANG_PLAYER, "SOUND_REQUESTED", name, soundName);
    menu_destroy(menu)
    return PLUGIN_HANDLED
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
    if (is_user_bot(id) || is_user_hltv(id))
        return PLUGIN_HANDLED;

    new title[160], item[MAX_STR_LENGTH], data[12];
    new price = CatalogPrice(id);
    if (is_user_admin(id))
        copy(title, charsmax(title), "\yМузыка^n\wЗаказ: бесплатно для администратора");
    else
        formatex(title, charsmax(title), "\yМузыка^n\wЗаказ: %d ANEW · Баланс: %d", price, max(0, aes_get_player_bonus(id)));
    new menu = menu_create(title, "SelectCatalog");
    formatex(item, charsmax(item), "Музыка для меня: %s", g_MusicMuted[id] ? "ВЫКЛ" : "ВКЛ");
    menu_additem(menu, item, "toggle");
    for (new i; i < ArraySize(g_CatalogNames); i++)
    {
        ArrayGetString(g_CatalogNames, i, item, charsmax(item));
        num_to_str(i, data, charsmax(data));
        menu_additem(menu, item, data);
    }
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCatalog(id, menu, item)
{
    new data[12], access;
    if (item >= 0)
        menu_item_getinfo(menu, item, access, data, charsmax(data));
    menu_destroy(menu);
    if (item < 0)
        return PLUGIN_HANDLED;
    if (equal(data, "toggle"))
    {
        new auth[40];
        get_user_authid(id, auth, charsmax(auth));
        if (g_MusicVault == INVALID_HANDLE || !IsMusicAuth(auth))
        {
            client_print_color(id, print_team_default, "^4[Музыка]^1 Настройка доступна после авторизации.");
            return ShowCatalogMenu(id);
        }
        g_MusicMuted[id] = !g_MusicMuted[id];
        nvault_set(g_MusicVault, auth, g_MusicMuted[id] ? "1" : "0");
        SyncMusicVault();
        if (g_MusicMuted[id])
            StopSound(id);
        return ShowCatalogMenu(id);
    }

    new catalog = str_to_num(data), title[MAX_STR_LENGTH], song[MAX_STR_LENGTH];
    ArrayGetString(g_CatalogNames, catalog, title, charsmax(title));
    menu = menu_create(title, "SelectCatalogSong");
    for (new i; i < ArraySize(g_CatalogOwners); i++)
        if (ArrayGetCell(g_CatalogOwners, i) == catalog)
        {
            ArrayGetString(g_CatalogSongs, i, song, charsmax(song));
            num_to_str(i, data, charsmax(data));
            menu_additem(menu, song, data);
        }
    if (!menu_items(menu))
    {
        menu_destroy(menu);
        client_print_color(id, print_team_default, "^4[Музыка]^1 В каталоге пока нет доступных песен.");
        return ShowCatalogMenu(id);
    }
    menu_additem(menu, "К каталогам", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCatalogSong(id, menu, item)
{
    new data[12], access;
    if (item >= 0)
        menu_item_getinfo(menu, item, access, data, charsmax(data));
    menu_destroy(menu);
    if (item < 0)
        return PLUGIN_HANDLED;
    if (equal(data, "back"))
        return ShowCatalogMenu(id);

    new title[MAX_STR_LENGTH + 48], song[MAX_STR_LENGTH];
    ArrayGetString(g_CatalogSongs, str_to_num(data), song, charsmax(song));
    formatex(title, charsmax(title), "\y%s^n\wПоставить для сервера за %d ANEW?", song, CatalogPrice(id));
    menu = menu_create(title, "ConfirmCatalogSong");
    menu_additem(menu, "Поставить", data);
    menu_additem(menu, "К каталогам", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Отмена");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public ConfirmCatalogSong(id, menu, item)
{
    new data[12], access;
    if (item >= 0)
        menu_item_getinfo(menu, item, access, data, charsmax(data));
    menu_destroy(menu);
    if (item < 0)
        return PLUGIN_HANDLED;
    if (equal(data, "back"))
        return ShowCatalogMenu(id);

    if (!amx_incom_music_enable || !amx_incom_music_request_enable || WaveActive()
        || g_DeferredLegacyPath[0] || IsSongAlreadyRequested() || IsSongRequestMenuOnHud())
    {
        client_print_color(id, print_team_default, "^4[Музыка]^1 Сейчас заказать песню нельзя.");
        return ShowCatalogMenu(id);
    }
    new price = CatalogPrice(id);
    if (price > 0)
    {
        new points = aes_get_player_bonus(id);
        if (points < price || aes_set_player_bonus(id, points - price) != AES_RT_YES)
        {
            client_print_color(id, print_team_default, "^4[Музыка]^1 Нужно ^3%d ANEW^1. Очки не списаны.", price);
            return ShowCatalogMenu(id);
        }
    }

    new songId = str_to_num(data), path[MAX_STR_LENGTH], song[MAX_STR_LENGTH], name[32];
    ArrayGetString(g_CatalogPaths, songId, path, charsmax(path));
    ArrayGetString(g_CatalogSongs, songId, song, charsmax(song));
    get_user_name(id, name, charsmax(name));
    SetSongRequested(true);
    StopSound(0);
    PlayMusicFile(0, path);
    client_print_color(0, print_team_default, "^4[Музыка]^1 ^3%s^1 заказал «%s».", name, song);
    return PLUGIN_HANDLED;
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
    return g_WaveStep >= 0 || task_exists(MUSIC_WAVE_AUDIO_TASK) || get_systime() < g_WaveReadyAt;
}

public CheckMusicWave()
{
    new minutes = clamp(get_pcvar_num(g_WaveInterval), 0, 1440);
    if (g_MusicVault == INVALID_HANDLE)
        return;
    if (!amx_incom_music_enable || !minutes)
    {
        if (WaveActive())
        {
            remove_task(MUSIC_WAVE_AUDIO_TASK);
            StopSound(0);
            g_WaveStep = -1;
            g_WaveReadyAt = 0;
            SaveWave();
        }
        PlayDeferredSong();
        return;
    }
    new now = get_systime();
    if (!WaveActive() && g_WaveTrackCount >= g_WaveSongs && now >= g_WaveLast + minutes * 60)
    {
        g_WaveLast = now;
        g_WaveStep = 0;
        g_WaveLength = g_WaveSongs;
        SelectWaveOrder();
        SetSongRequested(false);
        StopSound(0);
        client_print_color(0, print_team_default, "^4[Музыка]^1 Начинается «%s»!", g_WaveName);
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
            g_WaveReadyAt = now + g_AnnouncementSeconds;
            SaveWave();
            PlayMusicFile(0, announcement);
            set_task(float(g_AnnouncementSeconds), "ContinueMusicWave", MUSIC_WAVE_AUDIO_TASK);
            return;
        }
        g_WaveReadyAt = now;
    }
    // The local audio task advances uninterrupted. The deadline resumes an active wave on a new map.
    if (g_WaveStep >= 0 && !task_exists(MUSIC_WAVE_AUDIO_TASK) && now >= g_WaveReadyAt)
        PlayWaveTrack();
    PlayDeferredSong();
}

PlayDeferredSong()
{
    if (!amx_incom_music_enable || !g_DeferredLegacyPath[0] || WaveActive() || IsSongAlreadyRequested())
        return;

    SetSongRequested(true);
    StopSound(0);
    PlayMusicFile(0, g_DeferredLegacyPath);
    g_DeferredLegacyPath[0] = 0;
    if (g_MusicVault != INVALID_HANDLE)
    {
        nvault_remove(g_MusicVault, "deferred_song");
        SyncMusicVault();
    }
}

PlayWaveTrack()
{
    if (g_MusicVault == INVALID_HANDLE || get_pcvar_num(g_WaveInterval) <= 0
        || g_WaveStep < 0 || g_WaveStep >= g_WaveLength)
        return;
    new wanted = g_WaveOrder[g_WaveStep];
    for (new i; i < ArraySize(g_CatalogOwners); i++)
    {
        if (ArrayGetCell(g_CatalogOwners, i) != g_WaveCatalog || wanted-- != 0)
            continue;
        new path[MAX_STR_LENGTH], clip[MAX_STR_LENGTH], song[MAX_STR_LENGTH];
        ArrayGetString(g_CatalogPaths, i, path, charsmax(path));
        ArrayGetString(g_CatalogSongs, i, song, charsmax(song));
        if (!TrieGetString(g_WaveClips, path, clip, charsmax(clip)))
            copy(clip, charsmax(clip), path);

        client_print_color(0, print_team_default, "^4[Музыка]^1 %s · %d/%d · %s", g_WaveName, g_WaveStep + 1, g_WaveLength, song);
        g_WaveStep = g_WaveStep + 1 == g_WaveLength ? -1 : g_WaveStep + 1;
        g_WaveReadyAt = get_systime() + g_WaveClipSeconds;
        SaveWave();
        StopSound(0);
        PlayMusicFile(0, clip);
        set_task(float(g_WaveClipSeconds), "ContinueMusicWave", MUSIC_WAVE_AUDIO_TASK);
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
