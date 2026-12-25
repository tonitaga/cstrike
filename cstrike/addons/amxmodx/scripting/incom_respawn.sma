#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <hamsandwich>
#include <fakemeta>
#include <engine>
#include <fun>
#include <nvault>
#include <parse_color>
#include <reapi>
#include <incom_teamdm_shooting>
#include <incom_spawn_points>
#include <string>

#define PLUGIN  "Incomsystem Respawn"
#define VERSION "1.6.0"
#define AUTHOR  "Tonitaga"

#define WEAPONS_COMMAND          "/weapons"
#define WEAPONS_COMMAND_SAY      "say /weapons"
#define WEAPONS_COMMAND_SAY_TEAM "say_team /weapons"

#define KEY_ENABLED                "amx_incom_respawn_enable"
#define KEY_GODMODE_TIME           "amx_incom_respawn_godmode"
#define KEY_RESPAWN_TIME           "amx_incom_respawn_time"
#define KEY_WEAPONS_CHOOSE_ENABLED "amx_incom_respawn_weapons_choose_enable"
#define KEY_GLOW_COLOR             "amx_incom_respawn_glow_color"
#define KEY_HUD_COLOR              "amx_incom_respawn_hud_color"
#define KEY_ENABLE_HUD             "amx_incom_respawn_enable_hud"
#define KEY_RANDOM_WEAPONS_ENABLED "amx_incom_respawn_random_weapons_enable"


#define UNDEFINED_SET   0
#define AK47_DEAGLE_SET 1
#define M4A1_DEAGLE_SET 2
#define AWP_DEAGLE_SET  3
#define RANDOM_SET      4

enum _:LoadoutField
{
    LOADOUT_ACTIVE,
    LOADOUT_FAVORITE_1,
    LOADOUT_FAVORITE_2,
    LOADOUT_FIELDS
};

new const LOADOUT_NAMES[][] = {"По умолчанию", "AK-47 + Deagle", "M4A1 + Deagle", "AWP + Deagle", "Случайное оружие"};

// Encode the two stable CS weapon IDs above the existing preset values.
const LOADOUT_WEAPON_BASE = 32;

enum _:FavoriteWeapon
{
    WeaponIdType:FavoriteWeaponId,
    InventorySlotType:FavoriteWeaponSlot,
    FavoriteWeaponName[20]
};

new const FAVORITE_WEAPONS[][FavoriteWeapon] = {
    {WEAPON_AK47, PRIMARY_WEAPON_SLOT, "AK-47"},
    {WEAPON_M4A1, PRIMARY_WEAPON_SLOT, "M4A1"},
    {WEAPON_FAMAS, PRIMARY_WEAPON_SLOT, "FAMAS"},
    {WEAPON_GALIL, PRIMARY_WEAPON_SLOT, "Galil"},
    {WEAPON_AUG, PRIMARY_WEAPON_SLOT, "AUG"},
    {WEAPON_SG552, PRIMARY_WEAPON_SLOT, "SG 552"},
    {WEAPON_AWP, PRIMARY_WEAPON_SLOT, "AWP"},
    {WEAPON_SCOUT, PRIMARY_WEAPON_SLOT, "Scout"},
    {WEAPON_MP5N, PRIMARY_WEAPON_SLOT, "MP5"},
    {WEAPON_P90, PRIMARY_WEAPON_SLOT, "P90"},
    {WEAPON_MAC10, PRIMARY_WEAPON_SLOT, "MAC-10"},
    {WEAPON_TMP, PRIMARY_WEAPON_SLOT, "TMP"},
    {WEAPON_UMP45, PRIMARY_WEAPON_SLOT, "UMP45"},
    {WEAPON_M3, PRIMARY_WEAPON_SLOT, "M3"},
    {WEAPON_XM1014, PRIMARY_WEAPON_SLOT, "XM1014"},
    {WEAPON_M249, PRIMARY_WEAPON_SLOT, "M249"},
    {WEAPON_DEAGLE, PISTOL_SLOT, "Deagle"},
    {WEAPON_USP, PISTOL_SLOT, "USP"},
    {WEAPON_GLOCK18, PISTOL_SLOT, "Glock"},
    {WEAPON_P228, PISTOL_SLOT, "P228"},
    {WEAPON_FIVESEVEN, PISTOL_SLOT, "Five-SeveN"},
    {WEAPON_ELITE, PISTOL_SLOT, "Dual Elites"}
};

///> Количество патронов
new const AMMO_COUNT = 210

#define DEFAULT_ENABLED                "0"
#define DEFAULT_GODMODE_TIME           "3.0"
#define DEFAULT_RESPAWN_TIME           "2.0"
#define DEFAULT_WEAPONS_CHOOSE_ENABLED "1"
#define DEFAULT_GLOW_COLOR             "255215000"
#define DEFAULT_HUD_COLOR              "000255255"
#define DEFAULT_ENABLE_HUD             "1"
#define DEFAULT_RANDOM_WEAPONS_ENABLED "0"

new g_RespawnEnabled;
new g_RoundInfinite, g_InfiniteAmmo, g_RefillAmmo, g_PreviousRefillAmmo;
new g_InfiniteGrenades, g_PreviousInfiniteGrenades;
new bool:g_RefillAmmoOverridden, bool:g_InfiniteGrenadesOverridden;
new g_PreviousRoundRules[256], g_TeamDmRoundRules[256];
new g_GodmodeTime;
new g_RespawnTime;
new g_WeaponsChooseEnabled;
new g_GlowColor;
new g_HUDColor;
new g_HUDEnabled;
new g_ProtectionHudTaskOffset = 2000; // Повторяющийся показ надписи «Вы неуязвимы»
new g_RandomWeaponsEnabled;

new g_GodmodeTaskOffset = 1000; // Базовый оффсет для задач неуязвимости

new g_SelectedWeaponsStorage[MAX_PLAYERS + 1];
new g_FavoriteLoadouts[MAX_PLAYERS + 1][2], g_LoadoutChanges[MAX_PLAYERS + 1];
new g_FavoriteEditSlot[MAX_PLAYERS + 1];
new WeaponIdType:g_FavoriteDraftPrimary[MAX_PLAYERS + 1];
new g_WeaponsAuthId[MAX_PLAYERS + 1][40];
new g_WeaponsVault = INVALID_HANDLE;

new g_FfaGodmodeTime, g_SpawnDistance;
new bool:g_EnablingFfaAtRestart;
new bool:g_ClassicMap;

new weapon_choose_blocked_by_map = false;
new bool:g_GloryOverride;

public plugin_natives()
{
    register_library("incom_respawn");
    register_native("incom_respawn_glory_allowed", "NativeGloryAllowed");
    register_native("incom_respawn_glory_uses_map_weapons", "NativeGloryUsesMapWeapons");
    register_native("incom_respawn_set_glory_override", "NativeSetGloryOverride");
}

public NativeGloryAllowed(plugin, params)
{
    return GloryAllowed();
}

public NativeGloryUsesMapWeapons(plugin, params)
{
    return IsWeaponsChooseBlockedByMap();
}

public NativeSetGloryOverride(plugin, params)
{
    new bool:active = bool:get_param(1);

    if (active && !GloryAllowed())
        return false;
    if (g_GloryOverride == active)
        return true;

    g_GloryOverride = active;
    if (!active && GloryAllowed())
        GiveWeaponsToAllPlayers();
    return true;
}

bool:GloryAllowed()
{
    new mode = incom_teamdm_match_mode();
    return g_RespawnEnabled != 0 && get_pcvar_num(g_RespawnEnabled) != 0
        && (mode == TEAMDM_MODE_FLAG || mode == TEAMDM_MODE_PLAIN);
}

ShowGloryWeaponsMessage(id)
{
    client_print_color(id, print_team_default, "^4[Оружие славы]^1 Выбор оружия откроется после окончания режима.");
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	new mapName[64];
	get_mapname(mapName, charsmax(mapName));
	g_ClassicMap = equali(mapName, "de_", 3) || equali(mapName, "cs_", 3);

	register_event("DeathMsg", "OnPlayerDeath", "a");
	register_clcmd("joinclass", "OnAgentChoose");

	register_clcmd(WEAPONS_COMMAND_SAY,      "ShowWeaponsMenu");
	register_clcmd(WEAPONS_COMMAND_SAY_TEAM, "ShowWeaponsMenu");
	register_clcmd("say /weapons1", "UseFavoriteOne");
	register_clcmd("say_team /weapons1", "UseFavoriteOne");
	register_clcmd("say /weapons2", "UseFavoriteTwo");
	register_clcmd("say_team /weapons2", "UseFavoriteTwo");


	RegisterHamPlayer(Ham_TakeDamage, "OnPlayerTakeDamage");
	RegisterHam(Ham_Weapon_PrimaryAttack, "weapon_knife", "OnKnifeAttack");
	RegisterHam(Ham_Weapon_SecondaryAttack, "weapon_knife", "OnKnifeSecondaryAttack");
	RegisterHookChain(RG_CBaseEntity_FireBullets, "OnFireWeapon");
	RegisterHookChain(RG_CBaseEntity_FireBullets3, "OnFireWeapon");
	RegisterHookChain(RG_CBaseEntity_FireBuckshots, "OnFireWeapon");
	RegisterHookChain(RG_CBasePlayer_ThrowGrenade, "OnThrowGrenade");
	RegisterHookChain(RG_CBasePlayer_OnSpawnEquip, "CBasePlayer_OnSpawnEquip_Post", true);
	RegisterHookChain(RG_CBasePlayer_Killed, "CBasePlayer_Killed_Post", true);
	RegisterHookChain(RG_CBasePlayer_Spawn, "CBasePlayer_Spawn_Post", true);

	register_dictionary("incom_respawn.txt");

	g_WeaponsVault = nvault_open("incom_respawn_loadouts");
	if (g_WeaponsVault == INVALID_HANDLE)
		log_amx("Unable to open the TeamDM loadout preferences vault");
}

public plugin_cfg()
{
	g_RoundInfinite = get_cvar_pointer("mp_round_infinite");
	g_InfiniteAmmo = get_cvar_pointer("mp_infinite_ammo");
	g_RefillAmmo = get_cvar_pointer("mp_refill_bpammo_weapons");
	g_InfiniteGrenades = get_cvar_pointer("mp_infinite_grenades");

	g_RespawnEnabled       = create_cvar(KEY_ENABLED, DEFAULT_ENABLED, _, "Статус плагина^n0 - Отключен^n1 - Включен", true, 0.0, true, 1.0);
	g_GodmodeTime          = create_cvar(KEY_GODMODE_TIME, DEFAULT_GODMODE_TIME, _, "Длительность режима бога после возрождения", true, 0.0, true, 10.0);
	g_RespawnTime          = create_cvar(KEY_RESPAWN_TIME, DEFAULT_RESPAWN_TIME, _, "Задержка респавна после смерти", true, 0.0, true, 10.0);
	g_WeaponsChooseEnabled = create_cvar(KEY_WEAPONS_CHOOSE_ENABLED, DEFAULT_WEAPONS_CHOOSE_ENABLED, _, "Включить возможность выбора оружия^n0 - Отключен^n1 - Включен", true, 0.0, true, 1.0);
	g_GlowColor            = create_cvar(KEY_GLOW_COLOR, DEFAULT_GLOW_COLOR, _, "Цвет свечения игрока в режиме бога");
	g_HUDColor             = create_cvar(KEY_HUD_COLOR, DEFAULT_HUD_COLOR, _, "Цвет HUD сообщений");
	g_HUDEnabled           = create_cvar(KEY_ENABLE_HUD, DEFAULT_ENABLE_HUD, _, "Отображение информации на HUD^n0 - Отключен^n1 - Включен", true, 0.0, true, 1.0);
	g_RandomWeaponsEnabled = create_cvar(KEY_RANDOM_WEAPONS_ENABLED, DEFAULT_RANDOM_WEAPONS_ENABLED, _, "Включить случайную выдачу оружия^n0 - Отключен^n1 - Включен", true, 0.0, true, 1.0);
	g_FfaGodmodeTime = create_cvar("amx_incom_respawn_ffa_godmode", "1.0", _, "Длительность режима бога после возрождения в FFA-режимах («Мясорубка», гонка с мясорубкой)", true, 0.0, true, 10.0);
	g_SpawnDistance = create_cvar("amx_incom_respawn_spawn_distance", "200", _, "Минимальное расстояние от живых игроков до точки спавна в FFA-режимах", true, 64.0, true, 1024.0);

	hook_cvar_change(g_RespawnEnabled,       "OnRespawnEnabledChanged");
	hook_cvar_change(g_RandomWeaponsEnabled, "OnRandomWeaponsEnabledChanged");

	server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_respawn.cfg^"");
	server_exec();
}

public OnConfigsExecuted()
{
    new bool:enabled = !g_ClassicMap;

    set_pcvar_num(g_RespawnEnabled, enabled ? 1 : 0);
    UpdateTeamDmRoundRules(enabled);
    UpdateReserveAmmo(enabled);

    // These plugins reload their own defaults even if TeamDM stays enabled across maps.
    if (enabled)
        ApplyTeamDmCompanionSettings();
}

public plugin_end()
{
    UpdateTeamDmRoundRules(false);
    SetLimitedAmmoCvar(g_RefillAmmo, false, g_PreviousRefillAmmo, g_RefillAmmoOverridden);
    SetLimitedAmmoCvar(g_InfiniteGrenades, false, g_PreviousInfiniteGrenades, g_InfiniteGrenadesOverridden);
    if (g_InfiniteAmmo)
        set_pcvar_num(g_InfiniteAmmo, 0);
    if (g_WeaponsVault != INVALID_HANDLE)
        nvault_close(g_WeaponsVault);
}

UpdateReserveAmmo(bool:teamDmEnabled)
{
    new mode = teamDmEnabled ? incom_teamdm_match_mode() : TEAMDM_MODE_PENDING;
    new bool:lastBullet = mode == TEAMDM_MODE_LAST_BULLET;
    if (g_InfiniteAmmo)
        set_pcvar_num(g_InfiniteAmmo, (!g_ClassicMap || teamDmEnabled) && !lastBullet ? 2 : 0);
    SetLimitedAmmoCvar(g_RefillAmmo, lastBullet, g_PreviousRefillAmmo, g_RefillAmmoOverridden);
    SetLimitedAmmoCvar(g_InfiniteGrenades, mode == TEAMDM_MODE_BOMBARDMENT,
        g_PreviousInfiniteGrenades, g_InfiniteGrenadesOverridden);
}

SetLimitedAmmoCvar(cvar, bool:limited, &previous, &bool:overridden)
{
    if (!cvar || limited == overridden)
        return;
    if (limited)
    {
        previous = get_pcvar_num(cvar);
        set_pcvar_num(cvar, 0);
    }
    else if (!get_pcvar_num(cvar))
        set_pcvar_num(cvar, previous);
    overridden = limited;
}

UpdateTeamDmRoundRules(bool:enabled)
{
    new current[256];

    if (!g_RoundInfinite)
        return;

    get_pcvar_string(g_RoundInfinite, current, charsmax(current));

    if (!enabled)
    {
        // A later config or admin change takes precedence over our override.
        if (g_TeamDmRoundRules[0] && equal(current, g_TeamDmRoundRules))
            set_pcvar_string(g_RoundInfinite, g_PreviousRoundRules);
        g_TeamDmRoundRules[0] = 0;
        return;
    }

    if (get_pcvar_num(g_RoundInfinite) > 0)
        return;

    // TeamDM always blocks team-extermination ends. FFA modes (meat, arms
    // race FFA) also block the round timer and bomb ends: their matches stop
    // only by the voted goal. Admin-set flags are preserved.
    new rules[16];
    copy(rules, charsmax(rules), current);
    if (equal(rules, "0"))
        rules[0] = 0;
    if (contain(rules, "f") == -1)
        add(rules, charsmax(rules), "f");
    if (incom_teamdm_ffa_mode())
    {
        if (contain(rules, "a") == -1)
            add(rules, charsmax(rules), "a");
        if (contain(rules, "e") == -1)
            add(rules, charsmax(rules), "e");
    }

    if (equal(rules, current))
    {
        // Same flags as ours (e.g. set by hand): keep the admin value and do
        // not claim the override, so plugin_end leaves it untouched.
        return;
    }

    if (g_TeamDmRoundRules[0] && !equal(current, g_TeamDmRoundRules))
    {
        // A later config or admin change takes precedence over our override.
        g_TeamDmRoundRules[0] = 0;
        return;
    }

    if (!g_TeamDmRoundRules[0])
        copy(g_PreviousRoundRules, charsmax(g_PreviousRoundRules), current);

    copy(g_TeamDmRoundRules, charsmax(g_TeamDmRoundRules), rules);
    set_pcvar_string(g_RoundInfinite, g_TeamDmRoundRules);
}

// The TeamDM mode plugin calls this after a restart applies a mode: the FFA
// flag switches when meat starts, and the round rules follow it.
public OnTeamDmFfaRulesChanged()
{
    if (!get_pcvar_num(g_RespawnEnabled))
    {
        g_EnablingFfaAtRestart = true;
        set_pcvar_num(g_RespawnEnabled, 1);
        g_EnablingFfaAtRestart = false;
    }
    UpdateTeamDmRoundRules(true);
    UpdateReserveAmmo(true);
}

public OnTeamDmModeReset()
{
    new bool:enabled = get_pcvar_num(g_RespawnEnabled) != 0;
    if (g_TeamDmRoundRules[0])
        UpdateTeamDmRoundRules(false);
    UpdateTeamDmRoundRules(enabled);
    UpdateReserveAmmo(enabled);
}

public plugin_precache()
{
	CheckCurrentMap();
}

public client_connect(playerId)
{
    g_SelectedWeaponsStorage[playerId] = UNDEFINED_SET;
    arrayset(g_FavoriteLoadouts[playerId], UNDEFINED_SET, sizeof g_FavoriteLoadouts[]);
    g_LoadoutChanges[playerId] = 0;
    g_FavoriteEditSlot[playerId] = -1;
    g_FavoriteDraftPrimary[playerId] = WEAPON_NONE;
    g_WeaponsAuthId[playerId][0] = 0;
}

public client_authorized(playerId, const authId[])
{
    if (g_WeaponsVault == INVALID_HANDLE || is_user_bot(playerId) || is_user_hltv(playerId)
        || !(equali(authId, "STEAM_", 6) || equali(authId, "VALVE_", 6)) || contain(authId, ":") < 0)
        return;

    copy(g_WeaponsAuthId[playerId], charsmax(g_WeaponsAuthId[]), authId);
    new record[24], active[5], first[5], second[5];
    if (nvault_get(g_WeaponsVault, authId, record, charsmax(record)))
    {
        // Older records contain one value or three preset IDs.
        parse(record, active, charsmax(active), first, charsmax(first), second, charsmax(second));
        new changed = g_LoadoutChanges[playerId];
        if (!(changed & (1 << LOADOUT_ACTIVE)))
            g_SelectedWeaponsStorage[playerId] = ReadLoadout(active);
        if (!(changed & (1 << LOADOUT_FAVORITE_1)))
            g_FavoriteLoadouts[playerId][0] = ReadLoadout(first);
        if (!(changed & (1 << LOADOUT_FAVORITE_2)))
            g_FavoriteLoadouts[playerId][1] = ReadLoadout(second);
    }
    if (g_LoadoutChanges[playerId])
        SaveWeaponsSelection(playerId);
}

ReadLoadout(const value[])
{
    new selection = str_to_num(value);
    if ((selection >= AK47_DEAGLE_SET && selection <= RANDOM_SET) || IsCustomLoadout(selection))
        return selection;
    return UNDEFINED_SET;
}

bool:IsCustomLoadout(selection)
{
    return selection >= LOADOUT_WEAPON_BASE
        && FindFavoriteWeapon(WeaponIdType:(selection / LOADOUT_WEAPON_BASE), PRIMARY_WEAPON_SLOT) >= 0
        && FindFavoriteWeapon(WeaponIdType:(selection % LOADOUT_WEAPON_BASE), PISTOL_SLOT) >= 0;
}

FindFavoriteWeapon(WeaponIdType:weapon, InventorySlotType:slot)
{
    for (new i; i < sizeof FAVORITE_WEAPONS; i++)
        if (FAVORITE_WEAPONS[i][FavoriteWeaponId] == weapon && FAVORITE_WEAPONS[i][FavoriteWeaponSlot] == slot)
            return i;
    return -1;
}

FormatLoadoutName(selection, name[], length)
{
    if (selection >= UNDEFINED_SET && selection <= RANDOM_SET)
    {
        copy(name, length, LOADOUT_NAMES[selection]);
        return;
    }
    new primary = FindFavoriteWeapon(WeaponIdType:(selection / LOADOUT_WEAPON_BASE), PRIMARY_WEAPON_SLOT);
    new pistol = FindFavoriteWeapon(WeaponIdType:(selection % LOADOUT_WEAPON_BASE), PISTOL_SLOT);
    if (primary >= 0 && pistol >= 0)
        formatex(name, length, "%s + %s", FAVORITE_WEAPONS[primary][FavoriteWeaponName], FAVORITE_WEAPONS[pistol][FavoriteWeaponName]);
    else
        copy(name, length, LOADOUT_NAMES[UNDEFINED_SET]);
}

SaveWeaponsSelection(playerId)
{
    if (g_WeaponsVault == INVALID_HANDLE || !g_WeaponsAuthId[playerId][0])
        return;
    new record[24];
    formatex(record, charsmax(record), "%d %d %d", g_SelectedWeaponsStorage[playerId],
        g_FavoriteLoadouts[playerId][0], g_FavoriteLoadouts[playerId][1]);
    nvault_set(g_WeaponsVault, g_WeaponsAuthId[playerId], record);
}

public client_disconnected(playerId)
{
    remove_task(playerId);
    remove_task(g_GodmodeTaskOffset + playerId);
    remove_task(g_ProtectionHudTaskOffset + playerId);
}

public OnAgentChoose(playerId)
{
	if (get_pcvar_num(g_RespawnEnabled))
	{
		new playerData[1];
		playerData[0] = playerId;

		new Float:respawnAfter = get_pcvar_float(g_RespawnTime);
		set_task(respawnAfter, "RespawnPlayerTask", playerId, playerData, sizeof(playerData))
	}
}

public OnRespawnEnabledChanged(cvar, const old_value[], const new_value[])
{
	new oldVal = str_to_num(old_value);
	new newVal = str_to_num(new_value);
	UpdateTeamDmRoundRules(newVal != 0);
	UpdateReserveAmmo(newVal != 0);

	if (oldVal == 0 && newVal == 1)
	{
		ApplyTeamDmCompanionSettings();

		client_print(0, print_center, "%L", LANG_PLAYER, "TEAM_DM_ENABLE");
		if (!g_EnablingFfaAtRestart)
			server_cmd("sv_restart 1");
	}
	else if (oldVal == 1 && newVal == 0)
	{
		set_cvar_num("amx_incom_weapons_delete_enable", 0);
		set_cvar_num("amx_incom_kill_streak_reward_enable", 0);
		
		// Останавливаем все задачи и выключаем godmode
		new players[32], count;
		get_players(players, count);
		
		for (new i = 0; i < count; i++)
		{
			new playerId = players[i];
			remove_task(playerId);

			if (task_exists(g_GodmodeTaskOffset + playerId))
			{
				remove_task(g_GodmodeTaskOffset + playerId);
			}

			if (is_user_connected(playerId))
			{
				RemoveProtection(playerId);
			}
		}

		client_print(0, print_center, "%L", LANG_PLAYER, "TEAM_DM_DISABLE");
		server_cmd("sv_restart 1");
	}
}

ApplyTeamDmCompanionSettings()
{
    set_cvar_num("amx_incom_weapons_delete_enable", 1);
    set_cvar_num("amx_incom_kill_streak_reward_enable", 1);
    set_cvar_float("amx_incom_weapons_delete_time", 5.0);
}

public OnRandomWeaponsEnabledChanged(cvar, const old_value[], const new_value[])
{
	if (get_pcvar_num(g_RespawnEnabled))
	{
		new oldVal = str_to_num(old_value);
		new newVal = str_to_num(new_value);

		if (newVal == oldVal)
		{
			return;
		}

		if (oldVal == 0 && newVal == 1)
		{
			client_print(0, print_center, "%L", LANG_PLAYER, "RANDOM_WEAPONS_ENABLE");
		}
		else if (oldVal == 1 && newVal == 0)
		{
			client_print(0, print_center, "%L", LANG_PLAYER, "RANDOM_WEAPONS_DISABLE");
		}

		GiveWeaponsToAllPlayers();
	}
}

public OnPlayerDeath()
{
	if (get_pcvar_num(g_RespawnEnabled))
		SchedulePlayerRespawn(read_data(2));
}

public CBasePlayer_Killed_Post(playerId, attacker, gibType)
{
	if (get_pcvar_num(g_RespawnEnabled))
		SchedulePlayerRespawn(playerId);
}

// FFA spawns prefer custom positions and check the view from the final position.
public CBasePlayer_Spawn_Post(playerId)
{
	if (!get_pcvar_num(g_RespawnEnabled) || !is_user_alive(playerId))
		return;
	if (!g_ClassicMap && incom_teamdm_match_mode() != TEAMDM_MODE_BOMBARDMENT)
	{
		new ArmorType:armorType;
		rg_get_user_armor(playerId, armorType);
		rg_set_user_armor(playerId, 100, armorType == ARMOR_VESTHELM ? ARMOR_VESTHELM : ARMOR_KEVLAR);
	}
	if (!incom_teamdm_ffa_mode())
		return;
	new Float:origin[3];
	if (LibraryExists("incom_spawn_points", LibType_Library) && incom_spawn_count() > 0)
	{
		SelectSpawnPoint(playerId, origin);
		engfunc(EngFunc_SetOrigin, playerId, origin);
		set_entvar(playerId, var_velocity, NULL_VECTOR);
	}
	else
		get_entvar(playerId, var_origin, origin);

	FixFfaSpawnView(playerId, origin);
}

FixFfaSpawnView(playerId, const Float:origin[3])
{
    const Float:scanDistance = 256.0;
    const Float:nearWall = 96.0;
    new Float:eye[3], Float:angles[3], Float:end[3], Float:fraction;
    get_entvar(playerId, var_view_ofs, eye);
    for (new axis; axis < 3; axis++)
        eye[axis] += origin[axis];
    get_entvar(playerId, var_angles, angles);
    end[2] = eye[2];

    new trace = create_tr2();
    new Float:originalYaw = angles[1], Float:bestYaw = originalYaw, Float:bestFraction;
    for (new direction; direction < 16; direction++)
    {
        new Float:offset = float((direction + 1) / 2) * 22.5;
        new Float:yaw = originalYaw + (direction % 2 ? offset : -offset);
        end[0] = eye[0] + scanDistance * floatcos(yaw, degrees);
        end[1] = eye[1] + scanDistance * floatsin(yaw, degrees);
        engfunc(EngFunc_TraceLine, eye, end, IGNORE_MONSTERS, playerId, trace);
        get_tr2(trace, TR_flFraction, fraction);
        if (get_tr2(trace, TR_StartSolid))
            continue;
        if (!direction && fraction * scanDistance >= nearWall)
            break;
        if (fraction > bestFraction)
        {
            bestFraction = fraction;
            bestYaw = yaw;
            if (fraction >= 1.0)
                break;
        }
    }
    free_tr2(trace);

    if (bestYaw == originalYaw)
        return;
    angles[0] = angles[2] = 0.0;
    angles[1] = bestYaw;
    set_entvar(playerId, var_angles, angles);
    set_entvar(playerId, var_v_angle, angles);
    set_entvar(playerId, var_fixangle, 1);
}

// Smart pick: drop points too close to living players, then prefer points
// hidden from every line of sight and the farthest away. A small random
// tie-break rotates equal candidates instead of always picking the same one.
SelectSpawnPoint(selfId, Float:result[3])
{
	new count = incom_spawn_count();
	new exclusion = clamp(get_pcvar_num(g_SpawnDistance), 64, 1024);
	new Float:exclusion2 = float(exclusion) * float(exclusion);
	new trace = create_tr2();
	new best = -1, fallback = -1;
	// -1.0 lets the fallback win even when every minDist2 is exactly zero.
	new Float:bestScore = 0.0, Float:fallbackDist2 = -1.0;

	for (new i; i < count; i++)
	{
		new Float:point[3];
		incom_spawn_get(i, point);
		new Float:minDist2 = NearestPlayerDistance2(point, selfId);
		if (minDist2 > fallbackDist2)
		{
			fallbackDist2 = minDist2;
			fallback = i;
		}
		if (minDist2 < exclusion2)
			continue;

		new Float:score = floatsqroot(minDist2);
		if (!IsPointSeen(point, selfId, trace))
			score += 10000.0;   // A hidden point beats every exposed one.
		score += float(random_num(0, 99)) / 100.0;
		if (score > bestScore)
		{
			bestScore = score;
			best = i;
		}
	}
	free_tr2(trace);

	// Every point may be crowded on a packed server: take the most remote one.
	new index = best >= 0 ? best : fallback;
	if (index >= 0)
		incom_spawn_get(index, result);
}

Float:NearestPlayerDistance2(const Float:point[3], selfId)
{
	new Float:best = 1000000000.0;
	for (new id = 1; id <= MaxClients; id++)
	{
		if (id == selfId || !is_user_alive(id))
			continue;
		new Float:origin[3];
		get_entvar(id, var_origin, origin);
		new Float:dx = origin[0] - point[0], Float:dy = origin[1] - point[1], Float:dz = origin[2] - point[2];
		new Float:dist2 = dx * dx + dy * dy + dz * dz;
		if (dist2 < best)
			best = dist2;
	}
	return best;
}

bool:IsPointSeen(const Float:point[3], selfId, trace)
{
	new Float:target[3];
	target = point;
	target[2] += 36.0;   // Head level of a standing player.
	for (new id = 1; id <= MaxClients; id++)
	{
		if (id == selfId || !is_user_alive(id))
			continue;
		new Float:eye[3];
		get_entvar(id, var_origin, eye);
		new Float:viewOfs[3];
		get_entvar(id, var_view_ofs, viewOfs);
		eye[0] += viewOfs[0];
		eye[1] += viewOfs[1];
		eye[2] += viewOfs[2];
		engfunc(EngFunc_TraceLine, eye, target, IGNORE_MONSTERS, id, trace);
		new Float:fraction;
		get_tr2(trace, TR_flFraction, fraction);
		if (fraction >= 1.0 && !get_tr2(trace, TR_StartSolid))
			return true;
	}
	return false;
}

SchedulePlayerRespawn(playerId)
{
	if (playerId < 1 || playerId > MaxClients || !is_user_connected(playerId)
		|| is_user_alive(playerId) || cs_get_user_team(playerId) == CS_TEAM_SPECTATOR
		|| task_exists(playerId))
		return;

	new playerData[1];
	playerData[0] = playerId;
	new Float:respawnAfter = get_pcvar_float(g_RespawnTime);
	set_task(respawnAfter, "RespawnPlayerTask", playerId, playerData, sizeof(playerData));
}

public RespawnPlayerTask(playerData[])
{
	new playerId = playerData[0];

	if (!get_pcvar_num(g_RespawnEnabled) || !is_user_connected(playerId))
		return;

	new CsTeams:team = cs_get_user_team(playerId);
	if (is_user_alive(playerId) || (team != CS_TEAM_T && team != CS_TEAM_CT))
		return;
	
	ExecuteHamB(Ham_CS_RoundRespawn, playerId);

	if (is_user_alive(playerId))
	{
		// FFA modes use a shorter protection than regular TeamDM respawns.
		new Float:godmodeDuration = get_pcvar_float(g_GodmodeTime);
		if (incom_teamdm_ffa_mode())
			godmodeDuration = get_pcvar_float(g_FfaGodmodeTime);
		if (godmodeDuration <= 0.0)
			return;

		remove_task(g_GodmodeTaskOffset + playerId);

		new godmodeData[1];
		godmodeData[0] = playerId;
		set_task(godmodeDuration, "RemoveGodmodeTask", g_GodmodeTaskOffset + playerId, godmodeData, sizeof(godmodeData));
		
		StartGodmodeEffects(playerId);

		if (get_pcvar_num(g_HUDEnabled))
		{
			ShowProtectionHud(playerId);
			// Director HUD cannot be cleared early, so the notice is shown in
			// one-second portions: after protection ends it fades out in under
			// a second instead of lingering on screen.
			set_task(0.8, "ProtectionHudTick", g_ProtectionHudTaskOffset + playerId, .flags = "b");
		}
	}
	else
	{
		new authId[35];
		get_user_authid(playerId, authId, charsmax(authId));

		server_print("[incom_respawn][warning] Failed to restart player with authID '%s'! Trying again", authId);
		set_task(0.5, "RespawnPlayerTask", playerId, playerData, 1);
	}
}

public CBasePlayer_OnSpawnEquip_Post(playerId)
{
	if (!get_pcvar_num(g_RespawnEnabled))
	{
		return;
	}

	if (IsWeaponsChooseBlockedByMap())
	{
		return;
	}

	if (is_user_alive(playerId))
	{
		GiveWeapons(playerId);
	}
}

public RemoveGodmodeTask(godmodeData[])
{
	new playerId = godmodeData[0];
	
	if (is_user_connected(playerId) && is_user_alive(playerId))
        RemoveProtection(playerId);
}

public OnFireWeapon(playerId)
{
    CancelProtectionOnAttack(playerId);
    return HC_CONTINUE;
}

public OnKnifeAttack(weapon)
{
    CancelProtectionOnAttack(get_member(weapon, m_pPlayer));
    return HAM_IGNORED;
}

public OnKnifeSecondaryAttack(weapon)
{
    new playerId = get_member(weapon, m_pPlayer);
    if (playerId > 0 && !get_member(playerId, m_bOwnsShield))
        CancelProtectionOnAttack(playerId);
    return HAM_IGNORED;
}

public OnThrowGrenade(playerId)
{
    CancelProtectionOnAttack(playerId);
    return HC_CONTINUE;
}

CancelProtectionOnAttack(playerId)
{
    if (playerId < 1 || playerId > MaxClients || !is_user_alive(playerId)
        || !task_exists(g_GodmodeTaskOffset + playerId))
        return;

    remove_task(g_GodmodeTaskOffset + playerId);
    RemoveProtection(playerId);
}

RemoveProtection(playerId)
{
    StopGodmodeEffects(playerId);
    remove_task(g_ProtectionHudTaskOffset + playerId);
}

public OnPlayerTakeDamage(victim, inflictor, attacker, Float:damage, damageBits)
{
	if (!is_user_connected(victim) || !is_user_alive(victim))
		return HAM_IGNORED;

	if (task_exists(g_GodmodeTaskOffset + victim))
	{
		// Keep takedamage enabled so the game still applies flashbang blindness.
		SetHamReturnInteger(0);
		return HAM_SUPERCEDE;
	}
	
	return HAM_IGNORED;
}

stock ShowProtectionHud(playerId)
{
	if (!is_user_connected(playerId))
		return;

	new hudColorStr[32], Float:hudColor[3];
	get_pcvar_string(g_HUDColor, hudColorStr, charsmax(hudColorStr));
	ParseColor_RGB(hudColorStr, hudColor);

	// Director HUD stack: does not occupy any of the four regular HUD
	// channels reserved for the permanent blocks (match stats, gift HUD,
	// AES informer, mode score). Identical text redraws overlap harmlessly.
	set_dhudmessage(
		floatround(hudColor[0]),
		floatround(hudColor[1]),
		floatround(hudColor[2]),
		-1.0, 0.3, 0, 0.0, 1.0, 0.0, 0.0
	);
	show_dhudmessage(playerId, "Вы неуязвимы");
}

public ProtectionHudTick(taskId)
{
	new playerId = taskId - g_ProtectionHudTaskOffset;
	if (playerId < 1 || playerId > MaxClients || !is_user_connected(playerId)
		|| !is_user_alive(playerId) || !task_exists(g_GodmodeTaskOffset + playerId))
	{
		remove_task(taskId);
		return;
	}
	ShowProtectionHud(playerId);
}

stock StartGodmodeEffects(playerId)
{
	// Получаем цвет из параметра
	new glowColorStr[32], Float:glowColor[3];
	get_pcvar_string(g_GlowColor, glowColorStr, charsmax(glowColorStr));
	ParseColor_RGB(glowColorStr, glowColor);
	
	// Подсветка игрока
	set_pev(playerId, pev_renderfx, kRenderFxGlowShell);
	set_pev(playerId, pev_rendercolor, glowColor);
	set_pev(playerId, pev_renderamt, 25.0);
	
	// Подсветка оружия
	new weaponEnt = get_pdata_cbase(playerId, 373, 5); // m_pActiveItem
	if (pev_valid(weaponEnt))
	{
		set_pev(weaponEnt, pev_renderfx, kRenderFxGlowShell);
		set_pev(weaponEnt, pev_rendercolor, glowColor);
		set_pev(weaponEnt, pev_renderamt, 15.0);
	}
}

stock StopGodmodeEffects(playerId)
{
	// Убираем подсветку игрока
	set_pev(playerId, pev_renderfx, kRenderFxNone);
	set_pev(playerId, pev_rendercolor, {0.0, 0.0, 0.0});
	set_pev(playerId, pev_renderamt, 0.0);
	
	// Убираем подсветку с оружия
	new weaponEnt = get_pdata_cbase(playerId, 373, 5);
	if (pev_valid(weaponEnt))
	{
		set_pev(weaponEnt, pev_renderfx, kRenderFxNone);
		set_pev(weaponEnt, pev_rendercolor, {0.0, 0.0, 0.0});
		set_pev(weaponEnt, pev_renderamt, 0.0);
	}
}

bool:CanChooseLoadout(id)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id))
        return false;
    new mode = incom_teamdm_match_mode();
    if (mode == TEAMDM_MODE_LAST_BULLET)
    {
        client_print_color(id, print_team_default, "^4[TeamDM]^1 В «Последнем патроне» нож и Deagle выдаются автоматически.");
        return false;
    }
    if (mode == TEAMDM_MODE_ARMS || mode == TEAMDM_MODE_BOMBARDMENT)
    {
        client_print_color(id, print_team_default, "^4[TeamDM]^1 %s", mode == TEAMDM_MODE_BOMBARDMENT
            ? "В «Бомбардировке» нож и гранаты выдаются автоматически."
            : "В гонке вооружений оружие выдаётся автоматически.");
        return false;
    }
    if (g_GloryOverride)
    {
        ShowGloryWeaponsMessage(id);
        return false;
    }
    return get_pcvar_num(g_RespawnEnabled) && !IsWeaponsChooseBlockedByMap()
        && get_pcvar_num(g_WeaponsChooseEnabled) && !get_pcvar_num(g_RandomWeaponsEnabled);
}

public ShowWeaponsMenu(playerId)
{
    if (!CanChooseLoadout(playerId))
        return PLUGIN_HANDLED;

    new title[160], label[96], info[8], loadout[48];
    new selection = g_SelectedWeaponsStorage[playerId];
    if (selection == UNDEFINED_SET)
        selection = DefaultWeaponSet(playerId);
    FormatLoadoutName(selection, loadout, charsmax(loadout));
    formatex(title, charsmax(title), "\yОружие TeamDM^n\wВыбранный комплект: \y%s", loadout);
    new menu = menu_create(title, "WeaponCase");
    for (new slot; slot < sizeof g_FavoriteLoadouts[]; slot++)
    {
        new favorite = g_FavoriteLoadouts[playerId][slot];
        if (favorite != UNDEFINED_SET)
            FormatLoadoutName(favorite, loadout, charsmax(loadout));
        else
            copy(loadout, charsmax(loadout), "пусто");
        formatex(label, charsmax(label), "Избранное %d: \y%s", slot + 1, loadout);
        num_to_str(slot, info, charsmax(info));
        menu_additem(menu, label, info);
    }
    menu_additem(menu, "Настроить избранное", "edit");
    menu_additem(menu, "Готовые комплекты", "presets");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(playerId, menu);
    return PLUGIN_HANDLED;
}

public WeaponCase(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;

    if (equal(info, "edit"))
        return ShowFavoriteSlots(id);
    if (equal(info, "presets"))
        return ShowLoadoutPresets(id, -1);

    new slot = str_to_num(info);
    if (g_FavoriteLoadouts[id][slot] == UNDEFINED_SET)
        return ShowFavoriteEditor(id, slot);
    if (UseFavorite(id, slot))
        return ShowWeaponsMenu(id);
    return PLUGIN_HANDLED;
}

ShowLoadoutPresets(id, favoriteSlot)
{
    if (!CanChooseLoadout(id))
        return PLUGIN_HANDLED;

    g_FavoriteEditSlot[id] = favoriteSlot;
    new menu = menu_create("\yГотовые комплекты", "SelectLoadoutPreset");
    new info[4];
    for (new selection = AK47_DEAGLE_SET; selection <= RANDOM_SET; selection++)
    {
        num_to_str(selection, info, charsmax(info));
        menu_additem(menu, LOADOUT_NAMES[selection], info);
    }
    menu_additem(menu, "Назад", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectLoadoutPreset(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid || !CanChooseLoadout(id))
        return PLUGIN_HANDLED;

    new slot = g_FavoriteEditSlot[id];
    if (equal(info, "back"))
        return slot < 0 ? ShowWeaponsMenu(id) : ShowFavoriteEditor(id, slot);

    new selection = str_to_num(info);
    if (selection < AK47_DEAGLE_SET || selection > RANDOM_SET)
        return PLUGIN_HANDLED;
    if (slot >= 0)
        return SaveFavoriteLoadout(id, slot, selection);

    SetActiveLoadout(id, selection);
    return ShowWeaponsMenu(id);
}

ShowFavoriteSlots(id)
{
    if (!CanChooseLoadout(id))
        return PLUGIN_HANDLED;
    new menu = menu_create("\yКакой комплект сохранить?", "SelectFavoriteSlot");
    menu_additem(menu, "Избранное 1", "0");
    menu_additem(menu, "Избранное 2", "1");
    menu_additem(menu, "Назад", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectFavoriteSlot(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowWeaponsMenu(id);
    return ShowFavoriteEditor(id, str_to_num(info));
}

ShowFavoriteEditor(id, slot)
{
    if (!CanChooseLoadout(id))
        return PLUGIN_HANDLED;

    g_FavoriteEditSlot[id] = slot;
    new title[80];
    formatex(title, charsmax(title), "\yИзбранное %d", slot + 1);
    new menu = menu_create(title, "SelectFavoriteSource");
    menu_additem(menu, "Выбрать оружие и пистолет", "custom");
    menu_additem(menu, "Выбрать готовый комплект", "preset");
    menu_additem(menu, "Назад", "back");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectFavoriteSource(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowFavoriteSlots(id);
    if (equal(info, "preset"))
        return ShowLoadoutPresets(id, g_FavoriteEditSlot[id]);
    return ShowFavoriteWeaponList(id, PRIMARY_WEAPON_SLOT);
}

ShowFavoriteWeaponList(id, InventorySlotType:slot)
{
    if (!CanChooseLoadout(id))
        return PLUGIN_HANDLED;

    new bool:primary = slot == PRIMARY_WEAPON_SLOT;
    new menu = menu_create(primary ? "\yОсновное оружие" : "\yПистолет",
        primary ? "SelectFavoritePrimary" : "SelectFavoritePistol");
    new info[4];
    for (new i; i < sizeof FAVORITE_WEAPONS; i++)
    {
        if (FAVORITE_WEAPONS[i][FavoriteWeaponSlot] != slot)
            continue;
        num_to_str(_:FAVORITE_WEAPONS[i][FavoriteWeaponId], info, charsmax(info));
        menu_additem(menu, FAVORITE_WEAPONS[i][FavoriteWeaponName], info);
    }
    menu_additem(menu, "Назад", "back");
    menu_setprop(menu, MPROP_BACKNAME, "Предыдущая");
    menu_setprop(menu, MPROP_NEXTNAME, "Следующая");
    menu_setprop(menu, MPROP_EXITNAME, "Выход");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectFavoritePrimary(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid || !CanChooseLoadout(id))
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowFavoriteEditor(id, g_FavoriteEditSlot[id]);

    new WeaponIdType:weapon = WeaponIdType:str_to_num(info);
    if (FindFavoriteWeapon(weapon, PRIMARY_WEAPON_SLOT) < 0)
        return PLUGIN_HANDLED;
    g_FavoriteDraftPrimary[id] = weapon;
    return ShowFavoriteWeaponList(id, PISTOL_SLOT);
}

public SelectFavoritePistol(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid || !CanChooseLoadout(id))
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowFavoriteWeaponList(id, PRIMARY_WEAPON_SLOT);

    new selection = _:g_FavoriteDraftPrimary[id] * LOADOUT_WEAPON_BASE + str_to_num(info);
    if (!IsCustomLoadout(selection))
        return PLUGIN_HANDLED;
    return SaveFavoriteLoadout(id, g_FavoriteEditSlot[id], selection);
}

SaveFavoriteLoadout(id, slot, selection)
{
    if (slot < 0 || slot >= sizeof g_FavoriteLoadouts[])
        return PLUGIN_HANDLED;

    g_FavoriteLoadouts[id][slot] = selection;
    g_LoadoutChanges[id] |= 1 << (LOADOUT_FAVORITE_1 + slot);
    SaveWeaponsSelection(id);
    return ShowWeaponsMenu(id);
}

public UseFavoriteOne(id)
{
    UseFavorite(id, 0);
    return PLUGIN_HANDLED;
}

public UseFavoriteTwo(id)
{
    UseFavorite(id, 1);
    return PLUGIN_HANDLED;
}

bool:UseFavorite(id, slot)
{
    if (!CanChooseLoadout(id))
        return false;
    new selection = g_FavoriteLoadouts[id][slot];
    if (selection == UNDEFINED_SET)
    {
        client_print_color(id, print_team_default, "^4[TeamDM]^1 Сохрани комплект %d через ^3/weapons^1.", slot + 1);
        return false;
    }
    SetActiveLoadout(id, selection);
    new name[48];
    FormatLoadoutName(selection, name, charsmax(name));
    client_print_color(id, print_team_default, "^4[TeamDM]^1 %s: ^3%s^1.",
        is_user_alive(id) ? "Комплект выдан" : "При возрождении", name);
    return true;
}

SetActiveLoadout(id, selection)
{
    g_SelectedWeaponsStorage[id] = selection;
    g_LoadoutChanges[id] |= 1 << LOADOUT_ACTIVE;
    SaveWeaponsSelection(id);
    if (is_user_alive(id))
        GiveWeapons(id);
}

stock GiveWeapons(playerId)
{
    new mode = incom_teamdm_match_mode();
    if (g_GloryOverride || mode == TEAMDM_MODE_ARMS || mode == TEAMDM_MODE_BOMBARDMENT || mode == TEAMDM_MODE_LAST_BULLET)
        return PLUGIN_HANDLED;

    new selectedType = g_SelectedWeaponsStorage[playerId];
    if (!get_pcvar_num(g_WeaponsChooseEnabled))
        selectedType = DefaultWeaponSet(playerId);
    else if (selectedType == UNDEFINED_SET)
    {
        selectedType = DefaultWeaponSet(playerId);
        g_SelectedWeaponsStorage[playerId] = selectedType;
    }

    if (get_pcvar_num(g_RandomWeaponsEnabled) || selectedType == RANDOM_SET)
    {
        GiveRandomWeapons(playerId);
        return PLUGIN_HANDLED;
    }

    if (IsCustomLoadout(selectedType))
    {
        GiveLoadoutWeapon(playerId, WeaponIdType:(selectedType / LOADOUT_WEAPON_BASE));
        GiveLoadoutWeapon(playerId, WeaponIdType:(selectedType % LOADOUT_WEAPON_BASE));
        return PLUGIN_HANDLED;
    }

    switch (selectedType)
    {
        case AK47_DEAGLE_SET:
        {
            rg_give_item(playerId, "weapon_ak47", GT_REPLACE);
            rg_set_user_bpammo(playerId, WEAPON_AK47, AMMO_COUNT);
        }
        case M4A1_DEAGLE_SET:
        {
            rg_give_item(playerId, "weapon_m4a1", GT_REPLACE);
            rg_set_user_bpammo(playerId, WEAPON_M4A1, AMMO_COUNT);
        }
        case AWP_DEAGLE_SET:
        {
            rg_give_item(playerId, "weapon_awp", GT_REPLACE);
            rg_set_user_bpammo(playerId, WEAPON_AWP, AMMO_COUNT);
        }
    }

    rg_give_item(playerId, "weapon_deagle", GT_REPLACE);
    rg_set_user_bpammo(playerId, WEAPON_DEAGLE, AMMO_COUNT);

    return PLUGIN_HANDLED;
}

GiveLoadoutWeapon(id, WeaponIdType:weapon)
{
    new classname[32];
    rg_get_weapon_info(weapon, WI_NAME, classname, charsmax(classname));
    if (classname[0] && rg_give_item(id, classname, GT_REPLACE) > 0)
        rg_set_user_bpammo(id, weapon, AMMO_COUNT);
}

stock GiveWeaponsToAllPlayers()
{
	if (IsWeaponsChooseBlockedByMap())
	{
		return;
	}

	new players[MAX_PLAYERS],playersCount;

	get_players(players, playersCount);
	for (new i = 0; i < playersCount; ++i)
	{
		new playerId = players[i];

		if (is_user_alive(playerId))
		{
			GiveWeapons(playerId);
		}
	}
}

DefaultWeaponSet(playerId)
{
    switch (get_user_team(playerId))
    {
        case CS_TEAM_T: return AK47_DEAGLE_SET;
        case CS_TEAM_CT: return M4A1_DEAGLE_SET;
    }
    return UNDEFINED_SET;
}

new const WeaponIdType:g_SecondaryWeaponEnum[] =
{
	WEAPON_ELITE, WEAPON_DEAGLE, WEAPON_FIVESEVEN,
	WEAPON_USP,   WEAPON_GLOCK18
};

new const g_SecondaryWeaponName[][] =
{
	"weapon_elite", "weapon_deagle", "weapon_fiveseven",
	"weapon_usp",   "weapon_glock18"
};

new const WeaponIdType:g_PrimaryWeaponEnum[] =
{
	WEAPON_M249,   WEAPON_MP5N,  WEAPON_P90,
	WEAPON_G3SG1,  WEAPON_MAC10, WEAPON_M4A1,
	WEAPON_FAMAS,  WEAPON_AUG,   WEAPON_AK47,
	WEAPON_SG552,  WEAPON_UMP45, WEAPON_GALIL,
	WEAPON_XM1014, WEAPON_AWP
};

new const g_PrimaryWeaponName[][] =
{
	"weapon_m249",   "weapon_mp5navy", "weapon_p90",
	"weapon_g3sg1",  "weapon_mac10",   "weapon_m4a1",
	"weapon_famas",  "weapon_aug",     "weapon_ak47",
	"weapon_sg552",  "weapon_ump45",   "weapon_galil",
	"weapon_xm1014", "weapon_awp"
};

stock GiveRandomWeapons(playerId)
{
	new lhs = 0, rhs = (sizeof g_PrimaryWeaponEnum) - 1;

	new rand = random_num(lhs, rhs);

	rg_give_item(playerId, g_PrimaryWeaponName[rand], GT_REPLACE);
	rg_set_user_bpammo(playerId, g_PrimaryWeaponEnum[rand], AMMO_COUNT);

	rhs = (sizeof g_SecondaryWeaponEnum) - 1;

	rand = random_num(lhs, rhs);

	rg_give_item(playerId, g_SecondaryWeaponName[rand], GT_REPLACE);
	rg_set_user_bpammo(playerId, g_SecondaryWeaponEnum[rand], AMMO_COUNT);
}

stock IsWeaponsChooseBlockedByMap()
{
	return weapon_choose_blocked_by_map;
}

stock CheckCurrentMap()
{
	new mapname[128];
	get_mapname(mapname, charsmax(mapname));

	strtolower(mapname);

	new const blocked_maps[][] = {
		"awp",
		"35hp",
		"scout",
		"usp",
		"deagle"
	};

	for (new i = 0; i < sizeof(blocked_maps); i++)
	{
		if (containi(mapname, blocked_maps[i]) != -1)
		{
			weapon_choose_blocked_by_map = true;
			server_print("[IncomRespawn] Weapons choose or equip disabled via map");
			return;
		}
	}

	// Не блокируем выдачу оружия
	weapon_choose_blocked_by_map = false;
}
