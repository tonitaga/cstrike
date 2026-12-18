#include <amxmodx>
#include <reapi>
#include <incom_music>

#define PLUGIN  "e6a_bhop"
#define VERSION "1.0"
#define AUTHOR  "e6aluga"
#define BHOP_MUSIC "e6a_bhop/bhop_round.mp3"
#define TASK_BHOP 1

new amx_e6a_bhop_enable;
new amx_e6a_bhop_chance;
new amx_e6a_bhop_timer;
new amx_e6a_bhop_music;
new Float:amx_e6a_bhop_speed_multiplier;
new bool:g_bBhopActive;
new bool:g_FallbackMusic[MAX_PLAYERS + 1];

public plugin_precache() 
{
    precache_sound(BHOP_MUSIC);
}

public plugin_natives()
{
    set_native_filter("FilterMusicNative");
}

public FilterMusicNative(const name[], index, trap)
{
    return !trap && (equal(name, "incom_music_wave_active") || equal(name, "incom_music_play_event")
        || equal(name, "incom_music_stop_event")) ? PLUGIN_HANDLED : PLUGIN_CONTINUE;
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    RegisterHookChain(RG_CBasePlayer_Jump, "OnPlayerJump", false);
    RegisterHookChain(RG_CSGameRules_RestartRound, "OnRestartRound", true);
    register_dictionary("e6a_bhop.txt");
}

public plugin_cfg()
{
    new enabled = create_cvar("amx_e6a_bhop_enable", "1",
        .has_min = true, .min_val = 0.0, .has_max = true, .max_val = 1.0,
        .description = "0 - Плагин отключен^n1 - Плагин включен");
    bind_pcvar_num(enabled, amx_e6a_bhop_enable);
    hook_cvar_change(enabled, "OnBhopEnabledChanged");

    bind_pcvar_num(
        create_cvar(
            "amx_e6a_bhop_timer", "120",
            .has_min = true, .min_val = 0.0,
            .description = "Длительность Bhop режима в секундах" 
        ),
        amx_e6a_bhop_timer
    );

    bind_pcvar_num(
        create_cvar(
            "amx_e6a_bhop_chance", "5",
            .has_min = true, .min_val = 0.0,
            .has_max = true, .max_val = 100.0,
            .description = "Шанс активации (0-100%)"
        ),
        amx_e6a_bhop_chance
    );

    bind_pcvar_num(
        create_cvar(
            "amx_e6a_bhop_music", "1",
            .has_min = true, .min_val = 0.0,
            .has_max = true, .max_val = 1.0,
            .description = "0 - Музыка отключена^n\
                            1 - Музыка включена"
        ),
        amx_e6a_bhop_music
    );

    bind_pcvar_float(
        create_cvar(
            "amx_e6a_bhop_speed_multiplier", "1.15",
            .has_min = true, .min_val = 1.0,
            .has_max = true, .max_val = 2.0,
            .description = "Множитель скорости"
        ),
        amx_e6a_bhop_speed_multiplier
    );
    AutoExecConfig();
}

public OnRestartRound()
{
    if (!g_bBhopActive && !task_exists(TASK_BHOP))
        ActivateBhopMode();
}

public ActivateBhopMode()
{
    if (!amx_e6a_bhop_enable || amx_e6a_bhop_timer <= 0)
        return;

    if (LibraryExists("incom_music", LibType_Library) && incom_music_wave_active())
    {
        set_task(5.0, "ActivateBhopMode", TASK_BHOP);
        return;
    }

    new iChance = amx_e6a_bhop_chance;
    new iRandom = random_num(1, 100);
    
    if (iRandom <= iChance)
    {
        g_bBhopActive = true;
        if (amx_e6a_bhop_music)
            StartBhopMusic();
        client_print(0, print_center, "%L", LANG_PLAYER, "E6A_BHOP_START");
        
        set_task(float(amx_e6a_bhop_timer), "DisableBhopTimer", TASK_BHOP);
    }
    else
    {
        set_task(float(amx_e6a_bhop_timer), "ActivateBhopMode", TASK_BHOP);
    }
}

public DisableBhopTimer()
{
    StopBhopMode();

    if (amx_e6a_bhop_enable && amx_e6a_bhop_timer > 0)
        set_task(float(amx_e6a_bhop_timer), "ActivateBhopMode", TASK_BHOP);
}

public OnPlayerJump(id)
{
    if (!amx_e6a_bhop_enable || !g_bBhopActive)
        return HC_CONTINUE;
        
    if (!is_user_alive(id))
        return HC_CONTINUE;

    if (get_entvar(id, var_flags) & FL_ONGROUND)
    {
        new Float:velocity[3];
        get_entvar(id, var_velocity, velocity);
        
        velocity[2] = 250.0;
        velocity[0] *= amx_e6a_bhop_speed_multiplier;
        velocity[1] *= amx_e6a_bhop_speed_multiplier;

        set_entvar(id, var_velocity, velocity);
        set_entvar(id, var_gaitsequence, 6);
        set_entvar(id, var_frame, 0.0);
    }
    return HC_CONTINUE;
}

public OnBhopEnabledChanged(cvar, const oldValue[], const newValue[])
{
    if (!str_to_num(newValue))
        StopBhopMode();
}

public plugin_pause()
{
    StopBhopMode();
}

public client_disconnected(id)
{
    g_FallbackMusic[id] = false;
}

StartBhopMusic()
{
    if (LibraryExists("incom_music", LibType_Library))
    {
        incom_music_play_event(BHOP_MUSIC);
        return;
    }

    new players[MAX_PLAYERS], count;
    get_players(players, count, "ch");
    for (new i; i < count; i++)
    {
        new id = players[i];
        g_FallbackMusic[id] = true;
        client_cmd(id, "mp3 play sound/%s", BHOP_MUSIC);
    }
}

StopBhopMode()
{
    if (!g_bBhopActive)
        return;

    g_bBhopActive = false;
    if (LibraryExists("incom_music", LibType_Library))
        incom_music_stop_event();

    for (new id = 1; id <= MaxClients; id++)
    {
        if (g_FallbackMusic[id] && is_user_connected(id))
            client_cmd(id, "mp3 stop");
        g_FallbackMusic[id] = false;
    }
}