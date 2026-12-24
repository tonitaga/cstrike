#if defined _incom_teamdm_bombardment_included
    #endinput
#endif
#define _incom_teamdm_bombardment_included

new g_BombardmentInterval, g_BombardmentUtilityChance, g_BombardmentSuperChance, g_BombardmentSuperDamage;
new Float:g_BombardmentNext[MAX_PLAYERS + 1];
new bool:g_BombardmentSuper[MAX_PLAYERS + 1];
const BOMBARDMENT_SUPER_MARK = 0x424F4D42;
new const BOMBARDMENT_SUPER_VIEW[] = "models/incom/bombardment/v_mega_he.mdl";
new const BOMBARDMENT_SUPER_HELD[] = "models/incom/bombardment/p_mega_he.mdl";
new const BOMBARDMENT_SUPER_WORLD[] = "models/incom/bombardment/w_mega_he.mdl";
new const BOMBARDMENT_GRENADE_NAMES[][] = {"weapon_hegrenade", "weapon_flashbang", "weapon_smokegrenade"};
new const WeaponIdType:BOMBARDMENT_GRENADE_IDS[] = {WEAPON_HEGRENADE, WEAPON_FLASHBANG, WEAPON_SMOKEGRENADE};

PrecacheBombardmentModels()
{
    precache_model(BOMBARDMENT_SUPER_VIEW);
    precache_model(BOMBARDMENT_SUPER_HELD);
    precache_model(BOMBARDMENT_SUPER_WORLD);
}

InitBombardment()
{
    g_BombardmentInterval = register_cvar("incom_bombardment_grenade_interval", "3");
    g_BombardmentUtilityChance = register_cvar("incom_bombardment_utility_chance", "10");
    g_BombardmentSuperChance = register_cvar("incom_bombardment_super_chance", "5");
    g_BombardmentSuperDamage = register_cvar("incom_bombardment_super_damage", "5");
    RegisterHookChain(RG_CBasePlayerWeapon_DefaultDeploy, "OnBombardmentGrenadeDeploy", true);
    RegisterHookChain(RG_ThrowHeGrenade, "OnBombardmentThrowHE", true);
    set_task(0.1, "TickBombardmentGrenades", .flags = "b");
}

bool:BombardmentActive()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_BOMBARDMENT;
}

Float:BombardmentInterval()
{
    return floatclamp(get_pcvar_float(g_BombardmentInterval), 0.1, 120.0);
}

EquipBombardmentPlayer(id)
{
    rg_remove_all_items(id, false);
    rg_set_user_armor(id, 0, ARMOR_NONE);
    g_Granting[id] = true;
    rg_give_item(id, "weapon_knife");
    g_Granting[id] = false;
    g_BombardmentSuper[id] = false;
    g_BombardmentNext[id] = get_gametime() + BombardmentInterval();
    GiveBombardmentGrenade(id);
}

public TickBombardmentGrenades()
{
    new active;

    if (!BombardmentActive() || IsGameplayLocked())
        return;

    new Float:now = get_gametime(), Float:interval = BombardmentInterval();
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!is_user_alive(id) || now < g_BombardmentNext[id])
            continue;
        if (rg_get_user_bpammo(id, WEAPON_HEGRENADE) || rg_get_user_bpammo(id, WEAPON_FLASHBANG)
            || rg_get_user_bpammo(id, WEAPON_SMOKEGRENADE))
            continue;

        // Let the spent HE finish its throw and holster before replacing its type.
        active = get_member(id, m_pActiveItem);
        if (active > 0 && get_member(active, m_iId) == WEAPON_HEGRENADE)
            continue;

        g_BombardmentNext[id] = now + interval;
        GiveBombardmentGrenade(id);
    }
}

GiveBombardmentGrenade(id)
{
    new utility = clamp(get_pcvar_num(g_BombardmentUtilityChance), 0, 100);
    new superChance = clamp(get_pcvar_num(g_BombardmentSuperChance), 0, 100 - utility);
    new roll = random_num(1, 100), kind;
    if (roll <= utility)
        kind = random_num(1, 2);

    g_Granting[id] = true;
    new bool:granted = rg_has_item_by_name(id, BOMBARDMENT_GRENADE_NAMES[kind]);
    if (granted)
        rg_set_user_bpammo(id, BOMBARDMENT_GRENADE_IDS[kind], 1);
    else
    {
        // Giving an item delegates switching to the player's usual preference.
        new autoSwitch = get_member(id, m_iAutoWepSwitch);
        set_member(id, m_iAutoWepSwitch, 0);
        granted = rg_give_item(id, BOMBARDMENT_GRENADE_NAMES[kind]) > 0;
        set_member(id, m_iAutoWepSwitch, autoSwitch);
    }
    g_Granting[id] = false;

    g_BombardmentSuper[id] = granted && !kind && roll <= utility + superChance;
    if (g_BombardmentSuper[id] && !is_user_bot(id))
    {
        set_dhudmessage(255, 215, 110, -1.0, INCOM_MODE_HINT_Y, 0, 0.0, 1.5, 0.0, 0.0);
        show_dhudmessage(id, "Получена супер-HE");
    }
}

public OnBombardmentGrenadeDeploy(item)
{
    new owner;

    if (!BombardmentActive() || get_member(item, m_iId) != WEAPON_HEGRENADE
        || !GetHookChainReturn(ATYPE_INTEGER))
        return;

    owner = get_member(item, m_pPlayer);
    if (owner > 0 && g_BombardmentSuper[owner])
    {
        set_entvar(owner, var_viewmodel, BOMBARDMENT_SUPER_VIEW);
        set_entvar(owner, var_weaponmodel, BOMBARDMENT_SUPER_HELD);
    }
}

public OnBombardmentThrowHE(id, Float:origin[3], Float:velocity[3], Float:delay, team, event)
{
    if (!BombardmentActive() || !g_BombardmentSuper[id])
        return;

    new grenade = GetHookChainReturn(ATYPE_INTEGER);
    if (grenade <= 0)
        return;
    g_BombardmentSuper[id] = false;
    new Float:multiplier = floatclamp(get_pcvar_float(g_BombardmentSuperDamage), 1.0, 50.0);
    set_entvar(grenade, var_iuser4, BOMBARDMENT_SUPER_MARK);
    set_entvar(grenade, var_fuser4, multiplier);
    engfunc(EngFunc_SetModel, grenade, BOMBARDMENT_SUPER_WORLD);
}

Float:BombardmentPlayerDamage(inflictor, Float:damage)
{
    if (BombardmentActive() && inflictor > MaxClients && pev_valid(inflictor)
        && get_entvar(inflictor, var_iuser4) == BOMBARDMENT_SUPER_MARK)
    {
        // Scale the resolved hit, leaving the engine's blast radius and falloff intact.
        return damage * Float:get_entvar(inflictor, var_fuser4);
    }
    return damage;
}
