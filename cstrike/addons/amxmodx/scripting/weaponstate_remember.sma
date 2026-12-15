// Copyright © 2016 Vaqtincha

//============================ CONFIG START ===========================//
// #define ONLY_GIVEN
// #define NOTIFICATION 		// glock & famas
//============================= CONFIG END ============================//

#define VERSION "0.0.4"

const PDATA_SAFE = 2

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <nvault>
#include <reapi>

#define MAX_PLAYERS			32

#define IsOnGround(%1) 				(pev(pev(%1, pev_owner), pev_flags) & FL_ONGROUND)
#define IsPlayer(%1)				(1 <= (%1) <= g_iMaxPlayers)
#define get_weapon_owner(%1)		get_member(%1, m_pPlayer)
#define get_weapon_state(%1)		WeaponState:get_member(%1, m_Weapon_iWeaponState)
#define set_weapon_state(%1,%2)		set_member(%1, m_Weapon_iWeaponState, %2)

stock get_weapon_id(pWeapon) { 													// safe
    new iId = _:get_member(pWeapon, m_iId)
    return (CSW_P228 <= iId <= CSW_P90) ? iId : 0
}

const WeaponState:WPNSTATE_NULL = WeaponState:0

new g_iMaxPlayers
new WeaponState:g_bWeaponState[MAX_PLAYERS + 1][CSW_P90 + 1]
new WeaponState:g_PendingSilencerChanges[MAX_PLAYERS + 1]
new g_SilencerAuth[MAX_PLAYERS + 1][40]
new g_SilencerVault = INVALID_HANDLE


public plugin_init()
{
    register_plugin("WeaponState Remember", VERSION, "Vaqtincha")

    static const szWeaponList[][] = {
        "weapon_m4a1", "weapon_usp",
        "weapon_famas", "weapon_glock18"
    }

    for(new i = 0; i < sizeof(szWeaponList); ++i)
    {
        RegisterHam(Ham_Item_AddToPlayer, szWeaponList[i], "Item_AddToPlayer_Post", .Post = true)
        RegisterHam(Ham_Weapon_SecondaryAttack, szWeaponList[i], "Weapon_SecondaryAttack_Post", .Post = true)
    }

    g_iMaxPlayers = get_maxplayers()
    g_SilencerVault = nvault_open("weaponstate_remember")
    if (g_SilencerVault == INVALID_HANDLE)
        log_amx("Unable to open the silencer preferences vault")
}

public plugin_end()
{
    if (g_SilencerVault != INVALID_HANDLE)
        nvault_close(g_SilencerVault)
}

public client_connect(id)
{
    g_SilencerAuth[id][0] = 0
    g_PendingSilencerChanges[id] = WPNSTATE_NULL
    g_bWeaponState[id][CSW_M4A1]
        = g_bWeaponState[id][CSW_USP]
        = g_bWeaponState[id][CSW_FAMAS]
        = g_bWeaponState[id][CSW_GLOCK18]
        = WPNSTATE_NULL;
}

public client_authorized(id, const authId[])
{
    if (g_SilencerVault == INVALID_HANDLE || is_user_bot(id) || is_user_hltv(id)
        || !(equal(authId, "STEAM_", 6) || equal(authId, "VALVE_", 6)) || contain(authId, ":") < 0)
        return

    copy(g_SilencerAuth[id], charsmax(g_SilencerAuth[]), authId)
    new WeaponState:saved = WeaponState:nvault_get(g_SilencerVault, authId)
    new WeaponState:pending = g_PendingSilencerChanges[id]

    // A player can switch a silencer before Steam authentication completes.
    if (!(pending & WPNSTATE_M4A1_SILENCED))
        RestoreSilencer(id, CSW_M4A1, "weapon_m4a1", saved & WPNSTATE_M4A1_SILENCED)
    if (!(pending & WPNSTATE_USP_SILENCED))
        RestoreSilencer(id, CSW_USP, "weapon_usp", saved & WPNSTATE_USP_SILENCED)
    if (pending)
        SaveSilencers(id)
}

RestoreSilencer(id, weaponId, const classname[], WeaponState:weaponMode)
{
    g_bWeaponState[id][weaponId] = weaponMode
    if (!is_user_connected(id))
        return

    new weapon = rg_find_weapon_bpack_by_name(id, classname)
    if (weapon > 0 && pev_valid(weapon) == PDATA_SAFE)
        ApplySilencer(id, weapon, weaponId, SilencerBit(weaponId))
}

WeaponState:SilencerBit(weaponId)
{
    switch (weaponId)
    {
        case CSW_M4A1: return WPNSTATE_M4A1_SILENCED
        case CSW_USP: return WPNSTATE_USP_SILENCED
    }
    return WPNSTATE_NULL
}

ApplySilencer(id, weapon, weaponId, WeaponState:bit)
{
    set_weapon_state(weapon, (get_weapon_state(weapon) & ~bit) | (g_bWeaponState[id][weaponId] & bit))
}

SaveSilencers(id)
{
    new value[12]
    new WeaponState:m4a1 = g_bWeaponState[id][CSW_M4A1] & WPNSTATE_M4A1_SILENCED
    new WeaponState:usp = g_bWeaponState[id][CSW_USP] & WPNSTATE_USP_SILENCED
    num_to_str(_:(m4a1 | usp), value, charsmax(value))
    nvault_set(g_SilencerVault, g_SilencerAuth[id], value)
}

public Weapon_SecondaryAttack_Post(pWeapon)
{
    if (pWeapon <= 0 || pev_valid(pWeapon) != PDATA_SAFE)
        return HAM_IGNORED

    new id = get_weapon_owner(pWeapon)
    if (!IsPlayer(id))
        return HAM_IGNORED

    new weaponId = get_weapon_id(pWeapon)
    new WeaponState:previous = g_bWeaponState[id][weaponId]
    new WeaponState:weaponMode = get_weapon_state(pWeapon)
    new WeaponState:bit = SilencerBit(weaponId)
    g_bWeaponState[id][weaponId] = weaponMode
    if ((previous ^ weaponMode) & bit)
    {
        if (g_SilencerAuth[id][0])
            SaveSilencers(id)
        else
            g_PendingSilencerChanges[id] |= bit
    }

    return HAM_IGNORED
}

public Item_AddToPlayer_Post(pWeapon, id)
{
    if(pWeapon <= 0 || pev_valid(pWeapon) != PDATA_SAFE /* || !is_user_alive(id) */)
        return HAM_IGNORED

#if defined ONLY_GIVEN
    if(IsOnGround(pWeapon))
        return HAM_IGNORED
#endif

    new iId = get_weapon_id(pWeapon)
    new WeaponState:bit = SilencerBit(iId)
    if (bit)
        ApplySilencer(id, pWeapon, iId, bit)
    else
        set_weapon_state(pWeapon, g_bWeaponState[id][iId])

#if defined NOTIFICATION
    if((g_bWeaponState[id][iId] & WPNSTATE_FAMAS_BURST_MODE) || (g_bWeaponState[id][iId] & WPNSTATE_GLOCK18_BURST_MODE))
    {
        client_print(id, print_center, "#Cstrike_TitlesTXT_Switch_To_BurstFire")
    }
#endif
    return HAM_IGNORED
}


