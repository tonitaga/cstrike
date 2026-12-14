#include <amxmodx>
#include <reapi>

new g_Enabled;
new g_WeaponTime;
new g_GrenadeTime;

public plugin_init()
{
    register_plugin("Incomsystem Weapons Delete", "1.0", "Tonitaga");
    g_Enabled = create_cvar("amx_incom_weapons_delete_enable", "1", _, "Убирать упавшее оружие", true, 0.0, true, 1.0);
    g_WeaponTime = create_cvar("amx_incom_weapons_delete_time", "30.0", _, "Время жизни упавшего оружия", true, 1.0, true, 120.0);
    g_GrenadeTime = create_cvar("amx_incom_weapons_delete_grenade_time", "15.0", _, "Время жизни выпавших гранат", true, 1.0, true, 120.0);
    RegisterHookChain(RG_CreateWeaponBox, "OnCreateWeaponBox");
}

public plugin_cfg()
{
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_weapons_delete.cfg^"");
    server_exec();
}

public OnCreateWeaponBox(weapon)
{
    new WeaponIdType:weaponId = get_member(weapon, m_iId);
    switch (weaponId)
    {
        case WEAPON_HEGRENADE, WEAPON_FLASHBANG, WEAPON_SMOKEGRENADE:
            SetHookChainArg(7, ATYPE_FLOAT, get_pcvar_float(g_GrenadeTime));
        case WEAPON_C4:
            return HC_CONTINUE;
        default:
        {
            if (get_pcvar_num(g_Enabled))
                SetHookChainArg(7, ATYPE_FLOAT, get_pcvar_float(g_WeaponTime));
        }
    }
    return HC_CONTINUE;
}
