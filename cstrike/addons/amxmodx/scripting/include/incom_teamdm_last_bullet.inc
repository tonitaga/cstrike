#if defined _incom_teamdm_last_bullet_included
    #endinput
#endif
#define _incom_teamdm_last_bullet_included

bool:LastBulletActive()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_LAST_BULLET;
}

EquipLastBulletPlayer(id)
{
    new item;

    rg_remove_all_items(id, false);
    g_Granting[id] = true;
    rg_give_item(id, "weapon_knife");
    item = rg_give_item(id, "weapon_deagle");
    g_Granting[id] = false;
    if (item <= 0)
        return;

    rg_set_iteminfo(item, ItemInfo_iMaxClip, 1);
    rg_set_iteminfo(item, ItemInfo_iFlags, rg_get_iteminfo(item, ItemInfo_iFlags) | ITEM_FLAG_NOAUTORELOAD);
    set_member(item, m_Weapon_iClip, 1);
    SetLastBulletReserve(id, 0);
    rg_switch_weapon(id, item);
}

GrantLastBullet(id)
{
    new item;

    if (!is_user_alive(id))
        return;

    item = rg_find_weapon_bpack_by_name(id, "weapon_deagle");
    if (item > 0 && !get_member(item, m_Weapon_iClip) && !rg_get_user_bpammo(id, WEAPON_DEAGLE))
        SetLastBulletReserve(id, 1);
}

SetLastBulletReserve(id, amount)
{
    // The Deagle also checks the cached .50 AE count before starting a reload.
    rg_set_user_bpammo(id, WEAPON_DEAGLE, amount);
    set_member(id, ammo_50ae, amount);
}

bool:IsLastBulletHit(victim, inflictor, attacker, damageBits)
{
    new item;

    if (!LastBulletActive() || !(damageBits & DMG_BULLET) || inflictor != attacker || attacker == victim
        || attacker < 1 || attacker > MaxClients || !is_user_connected(attacker))
        return false;

    item = get_member(attacker, m_pActiveItem);
    return item > 0 && get_member(item, m_iId) == WEAPON_DEAGLE;
}

Float:LastBulletLethalDamage(victim, Float:damage)
{
    new Float:health = get_entvar(victim, var_health);
    new Float:armor = get_entvar(victim, var_armorvalue);

    // Let the normal damage path keep spawn protection and the Deagle killfeed.
    // Account for armor absorption and the gift's up-to-50% bullet resistance.
    return floatmax(damage, (health + armor + 1.0) * 4.0);
}
