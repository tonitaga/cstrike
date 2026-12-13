#include <amxmodx>
#include <reapi>
#include <incom_respawn>

new const PLUGIN[] = "Incomsystem Weapon of Glory";
new const VERSION[] = "1.0";
new const AUTHOR[] = "Tonitaga";
new const DEFAULT_WEAPONS[] = "weapon_p90 weapon_m249 weapon_m3 weapon_scout weapon_famas weapon_ump45";
new const AMMO_COUNT = 210;

#define REARM_TASK 21100

enum _:SavedWeapon
{
    WeaponIdType:SavedId,
    SavedClip,
    SavedAmmo
};

new const InventorySlotType:GLORY_SLOTS[] = { PRIMARY_WEAPON_SLOT, PISTOL_SLOT };

new g_Enable, g_Interval, g_Duration, g_Chance, g_WeaponList;
new WeaponIdType:g_Weapons[_:WEAPON_P90 + 1], g_WeaponCount;
new WeaponIdType:g_Weapon, WeaponIdType:g_PreviousWeapon;
new g_WeaponName[32];
new g_MapName[64];
new bool:g_MapBlocked;
new bool:g_UsesMapWeapons;
new bool:g_InMapSpawnEquip[MAX_PLAYERS + 1];
new bool:g_SavedShield[MAX_PLAYERS + 1];
new g_SavedWeapons[MAX_PLAYERS + 1][sizeof GLORY_SLOTS][SavedWeapon];
new Float:g_LastRoll, Float:g_EndAt;

public plugin_natives()
{
    register_library("incom_weapon_glory");
    register_native("incom_glory_blocks_weapon", "NativeBlocksWeapon");
}

public NativeBlocksWeapon(plugin, params)
{
    new name[32];
    if (g_Weapon == WEAPON_NONE)
        return false;

    get_string(1, name, charsmax(name));
    return equali(name, "weapon_shield") || FindFirearm(name) != WEAPON_NONE;
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    RegisterHookChain(RG_CBasePlayer_OnSpawnEquip, "OnSpawnEquipPre");
    RegisterHookChain(RG_CBasePlayer_OnSpawnEquip, "OnSpawnEquip", true);
    RegisterHookChain(RG_CSGameRules_CanHavePlayerItem, "OnAcquireItem");
    RegisterHookChain(RG_CBasePlayer_AddPlayerItem, "OnAcquireItem");
    RegisterHookChain(RG_BuyWeaponByWeaponID, "OnBuyWeapon");
    RegisterHookChain(RG_CBasePlayer_GiveShield, "OnGiveShield");
    RegisterHookChain(RG_CBasePlayer_DropPlayerItem, "OnDropWeapon");
}

public plugin_cfg()
{
    g_Enable = register_cvar("amx_incom_weapon_glory_enable", "1");
    g_Interval = register_cvar("amx_incom_weapon_glory_interval", "120");
    g_Duration = register_cvar("amx_incom_weapon_glory_duration", "60");
    g_Chance = register_cvar("amx_incom_weapon_glory_chance", "5");
    g_WeaponList = register_cvar("amx_incom_weapon_glory_weapons", DEFAULT_WEAPONS);
    get_mapname(g_MapName, charsmax(g_MapName));
    register_srvcmd("amx_incom_weapon_glory_block_map", "BlockGloryMap");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_weapon_glory.cfg^"");
    server_exec();
    LoadWeapons();
    hook_cvar_change(g_WeaponList, "OnWeaponListChanged");
    g_LastRoll = get_gametime();
    set_task(0.25, "CheckGlory", .flags = "b");
}

public BlockGloryMap()
{
    new part[64];
    read_argv(1, part, charsmax(part));
    trim(part);
    if (part[0] && containi(g_MapName, part) >= 0)
        g_MapBlocked = true;
}

public OnWeaponListChanged(cvar, const oldValue[], const newValue[])
{
    LoadWeapons();
}

LoadWeapons()
{
    new list[512], name[32], pos, WeaponIdType:weapon;

    get_pcvar_string(g_WeaponList, list, charsmax(list));
    strtolower(list);
    g_WeaponCount = 0;
    while ((pos = argparse(list, pos, name, charsmax(name))) != -1)
    {
        weapon = FindFirearm(name);
        if (weapon == WEAPON_NONE)
        {
            log_amx("Ignored invalid weapon of glory: %s", name);
            continue;
        }
        if (FindListIndex(weapon) == -1)
            g_Weapons[g_WeaponCount++] = weapon;
    }
    if (!g_WeaponCount)
        log_amx("Weapon of glory disabled until its list contains a valid firearm");
}

WeaponIdType:FindFirearm(const name[])
{
    new weaponName[32];

    for (new WeaponIdType:weapon = WEAPON_P228; weapon <= WEAPON_P90; weapon++)
    {
        if (IsFirearm(weapon) && get_weaponname(_:weapon, weaponName, charsmax(weaponName))
            && equali(name, weaponName))
            return weapon;
    }
    return WEAPON_NONE;
}

bool:IsFirearm(WeaponIdType:weapon)
{
    if (weapon == WEAPON_SHIELDGUN)
        return true;
    if (weapon < WEAPON_P228 || weapon > WEAPON_P90 || weapon == WEAPON_GLOCK)
        return false;
    new InventorySlotType:slot = rg_get_weapon_info(weapon, WI_SLOT);
    return slot == PRIMARY_WEAPON_SLOT || slot == PISTOL_SLOT;
}

FindListIndex(WeaponIdType:weapon)
{
    for (new i; i < g_WeaponCount; i++)
        if (g_Weapons[i] == weapon)
            return i;
    return -1;
}

public CheckGlory()
{
    new Float:now = get_gametime();
    new interval = clamp(get_pcvar_num(g_Interval), 0, 3600);
    new players[MAX_PLAYERS], count, chance;

    if (g_MapBlocked || !get_pcvar_num(g_Enable) || !interval || !incom_respawn_glory_allowed())
    {
        StopGlory();
        g_LastRoll = now;
        return;
    }
    if (g_Weapon != WEAPON_NONE)
    {
        if (now >= g_EndAt)
            StopGlory();
        return;
    }
    if (now < g_LastRoll + float(interval))
        return;

    g_LastRoll = now;
    chance = floatround(floatclamp(get_pcvar_float(g_Chance), 0.0, 100.0) * 100.0);
    if (!g_WeaponCount || random_num(0, 9999) >= chance)
        return;

    get_players(players, count, "ah");
    if (count && incom_respawn_set_glory_override(true))
        StartGlory(players, count, now);
}

StartGlory(const players[], count, Float:now)
{
    new previous = FindListIndex(g_PreviousWeapon);
    new duration = clamp(get_pcvar_num(g_Duration), 1, 3600);
    new index, label[32];

    if (g_WeaponCount > 1 && previous >= 0)
    {
        index = random_num(0, g_WeaponCount - 2);
        if (index >= previous)
            index++;
    }
    else
    {
        index = random_num(0, g_WeaponCount - 1);
    }

    g_Weapon = g_Weapons[index];
    g_PreviousWeapon = g_Weapon;
    g_UsesMapWeapons = incom_respawn_glory_uses_map_weapons();
    g_EndAt = now + float(duration);
    get_weaponname(_:g_Weapon, g_WeaponName, charsmax(g_WeaponName));
    copy(label, charsmax(label), g_WeaponName[7]);
    strtoupper(label);

    for (new i; i < count; i++)
    {
        if (g_UsesMapWeapons)
            SaveMapWeapons(players[i]);
        EquipGloryWeapon(players[i]);
    }
    client_print_color(0, print_team_default, "^4[Оружие славы]^1 На ^3%d сек.^1 всем выдано оружие ^3%s^1.", duration, label);
}

StopGlory()
{
    if (g_Weapon == WEAPON_NONE)
        return;

    new players[MAX_PLAYERS], count;
    g_Weapon = WEAPON_NONE;
    get_players(players, count, "ah");
    for (new i; i < count; i++)
    {
        rg_remove_item(players[i], g_WeaponName, true);
        if (g_UsesMapWeapons)
            RestoreMapWeapons(players[i]);
    }

    incom_respawn_set_glory_override(false);
    client_print_color(0, print_team_default, "^4[Оружие славы]^1 Режим завершён.");
}

public plugin_pause()
{
    StopGlory();
}

public OnSpawnEquipPre(id)
{
    // Let the map supply its normal gear so it can be restored after the event.
    g_InMapSpawnEquip[id] = g_Weapon != WEAPON_NONE && g_UsesMapWeapons;
}

public OnSpawnEquip(id)
{
    new bool:saveMapWeapons = g_InMapSpawnEquip[id];
    g_InMapSpawnEquip[id] = false;
    if (g_Weapon != WEAPON_NONE && is_user_alive(id))
    {
        if (saveMapWeapons)
            SaveMapWeapons(id, true);
        EquipGloryWeapon(id);
    }
}

SaveMapWeapons(id, bool:fromSpawn = false)
{
    new item;
    new WeaponIdType:weapon;

    g_SavedShield[id] = get_member(id, m_bOwnsShield) != 0;
    for (new i; i < sizeof GLORY_SLOTS; i++)
    {
        item = get_member(id, m_rgpPlayerItems, GLORY_SLOTS[i]);
        weapon = item > 0 ? (WeaponIdType:get_member(item, m_iId)) : WEAPON_NONE;
        if (fromSpawn && weapon == g_Weapon && get_member(id, m_bNotKilled))
            continue;

        g_SavedWeapons[id][i][SavedId] = weapon;
        if (weapon == WEAPON_NONE)
            continue;
        g_SavedWeapons[id][i][SavedClip] = get_member(item, m_Weapon_iClip);
        g_SavedWeapons[id][i][SavedAmmo] = rg_get_user_bpammo(id, weapon);
    }
}

RestoreMapWeapons(id)
{
    new name[32], item;
    new WeaponIdType:weapon;

    if (g_SavedShield[id])
        rg_give_shield(id, false);
    for (new i; i < sizeof GLORY_SLOTS; i++)
    {
        weapon = g_SavedWeapons[id][i][SavedId];
        if (weapon == WEAPON_NONE || !get_weaponname(_:weapon, name, charsmax(name)))
            continue;
        item = rg_give_item(id, name);
        if (item <= 0)
            continue;
        set_member(item, m_Weapon_iClip, g_SavedWeapons[id][i][SavedClip]);
        rg_set_user_bpammo(id, weapon, g_SavedWeapons[id][i][SavedAmmo]);
    }
}

EquipGloryWeapon(id)
{
    new weapon;

    if (get_member(id, m_bOwnsShield))
        rg_remove_item(id, "weapon_shield", true);
    rg_remove_items_by_slot(id, PRIMARY_WEAPON_SLOT);
    rg_remove_items_by_slot(id, PISTOL_SLOT);
    weapon = rg_give_item(id, g_WeaponName);
    if (weapon > 0)
    {
        rg_set_user_bpammo(id, g_Weapon, AMMO_COUNT);
        rg_switch_weapon(id, weapon);
    }
}

public OnAcquireItem(id, item)
{
    if (g_Weapon == WEAPON_NONE || g_InMapSpawnEquip[id] || item <= 0)
        return HC_CONTINUE;

    new WeaponIdType:weapon = get_member(item, m_iId);
    if (!IsFirearm(weapon))
        return HC_CONTINUE;
    if (weapon == g_Weapon && rg_find_weapon_bpack_by_name(id, g_WeaponName) <= 0)
        return HC_CONTINUE;

    ScheduleRearm(id);
    SetHookChainReturn(ATYPE_BOOL, false);
    return HC_SUPERCEDE;
}

public OnBuyWeapon(id, WeaponIdType:weapon)
{
    if (g_Weapon == WEAPON_NONE || !IsFirearm(weapon))
        return HC_CONTINUE;

    ScheduleRearm(id);
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnGiveShield(id)
{
    if (g_Weapon == WEAPON_NONE || g_InMapSpawnEquip[id])
        return HC_CONTINUE;

    ScheduleRearm(id);
    return HC_SUPERCEDE;
}

public OnDropWeapon(id, const weaponName[])
{
    if (g_Weapon == WEAPON_NONE || !is_user_alive(id))
        return HC_CONTINUE;

    if (weaponName[0])
    {
        if (!equal(weaponName, g_WeaponName))
            return HC_CONTINUE;
    }
    else
    {
        new active = get_member(id, m_pActiveItem);
        if (active <= 0 || WeaponIdType:get_member(active, m_iId) != g_Weapon)
            return HC_CONTINUE;
    }

    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

ScheduleRearm(id)
{
    if (is_user_alive(id) && !task_exists(REARM_TASK + id)
        && rg_find_weapon_bpack_by_name(id, g_WeaponName) <= 0)
        set_task(0.1, "RearmPlayer", REARM_TASK + id);
}

public RearmPlayer(taskId)
{
    new id = taskId - REARM_TASK;
    if (g_Weapon != WEAPON_NONE && is_user_alive(id)
        && rg_find_weapon_bpack_by_name(id, g_WeaponName) <= 0)
        EquipGloryWeapon(id);
}

public client_disconnected(id)
{
    remove_task(REARM_TASK + id);
    g_InMapSpawnEquip[id] = false;
    g_SavedShield[id] = false;
    for (new i; i < sizeof GLORY_SLOTS; i++)
        g_SavedWeapons[id][i][SavedId] = WEAPON_NONE;
}
