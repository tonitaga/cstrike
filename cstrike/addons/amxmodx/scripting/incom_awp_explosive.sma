#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <reapi>
#include <incom_teamdm_shooting>

#define PLUGIN  "INCOM Explosive AWP"
#define VERSION "1.1"
#define AUTHOR  "Tonitaga"

// Same sound the New Year gift mines use: the AWP acts as an explosive round.
#define EXPLOSION_SOUND "weapons/c4_explode1.wav"
#define LETHAL_DAMAGE 9999.0
// Time window in which the kill of a flagged victim is rewritten to the AWP.
#define ATTRIBUTION_WINDOW 0.5

new g_Enable, g_DeathMsg;
new g_AwpHitBy[MAX_PLAYERS + 1];
new Float:g_AwpHitAt[MAX_PLAYERS + 1];
new bool:g_AwpMap;

public plugin_precache()
{
    new map[64];
    get_mapname(map, charsmax(map));
    g_AwpMap = containi(map, "awp") >= 0;
    if (g_AwpMap)
        precache_sound(EXPLOSION_SOUND);
}

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    if (!g_AwpMap)
        return;

    g_Enable = register_cvar("amx_incom_awp_explosive_enable", "1");
    g_DeathMsg = get_user_msgid("DeathMsg");
    register_message(g_DeathMsg, "OnDeathMessage");
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "OnPlayerTakeDamage");
}

public plugin_cfg()
{
    if (!g_AwpMap)
        return;
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_awp_explosive.cfg^"");
    server_exec();
}

// Every AWP bullet turns into an explosive round: any hit kills and the victim
// bursts into pieces exactly like the victims of New Year gift mines.
public OnPlayerTakeDamage(victim, inflictor, attacker, Float:damage, damageBits)
{
    if (!get_pcvar_num(g_Enable) || !IsExplosiveAmmo() || !(damageBits & DMG_BULLET)
        || victim < 1 || victim > MaxClients || !is_user_alive(victim)
        || attacker < 1 || attacker > MaxClients || attacker == victim
        || !is_user_connected(attacker))
        return HC_CONTINUE;
    if (!IsAwpTarget(victim, attacker))
        return HC_CONTINUE;

    new weapon = get_member(attacker, m_pActiveItem);
    if (weapon <= 0 || WeaponIdType:get_member(weapon, m_iId) != WEAPON_AWP)
        return HC_CONTINUE;

    g_AwpHitBy[victim] = attacker;
    g_AwpHitAt[victim] = get_gametime();
    emit_sound(victim, CHAN_ITEM, EXPLOSION_SOUND, VOL_NORM, ATTN_NORM, 0, PITCH_NORM);
    new taken = ExecuteHamB(Ham_TakeDamage, victim, inflictor, attacker, LETHAL_DAMAGE, DMG_GRENADE);
    SetHookChainReturn(ATYPE_INTEGER, taken);
    return HC_SUPERCEDE;
}

bool:IsExplosiveAmmo()
{
    // The ammo type is voted in the TeamDM mode plugin; while that plugin is
    // not loaded the map keeps its default explosive rounds.
    return !LibraryExists("incom_teamdm_shooting", LibType_Library)
        || incom_teamdm_explosive_ammo();
}

bool:IsAwpTarget(victim, attacker)
{
    new TeamName:victimTeam = get_member(victim, m_iTeam);
    new TeamName:attackerTeam = get_member(attacker, m_iTeam);
    if (victimTeam != attackerTeam)
        return true;
    // Teammates are valid targets only while friendly fire is part of the mode.
    return LibraryExists("incom_teamdm_shooting", LibType_Library) && incom_teamdm_ffa_mode();
}

// Grenade-type lethal damage may relabel the kill in the death notice.
public OnDeathMessage(msgId, destination, receiver)
{
    if (!get_pcvar_num(g_Enable) || !IsExplosiveAmmo())
        return PLUGIN_CONTINUE;
    new victim = get_msg_arg_int(2);
    if (victim < 1 || victim > MaxClients
        || get_gametime() - g_AwpHitAt[victim] > ATTRIBUTION_WINDOW)
        return PLUGIN_CONTINUE;
    // Only the shooter of the explosive round may appear as the AWP killer.
    if (get_msg_arg_int(1) != g_AwpHitBy[victim])
        return PLUGIN_CONTINUE;
    set_msg_arg_int(3, ARG_BYTE, _:WEAPON_AWP);
    return PLUGIN_CONTINUE;
}
