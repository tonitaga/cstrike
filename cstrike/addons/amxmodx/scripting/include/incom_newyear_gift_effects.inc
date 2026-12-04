#define TASK_GIFT_EFFECT 7300
#define GIFT_SNOW_SPRITE "sprites/snow.spr"
#define DOUBLE_JUMP_VELOCITY 268.328157
#define SNOW_VEIL_COOLDOWN 1.5

enum
{
    GIFT_EFFECT_NONE,
    GIFT_EFFECT_JUMP,
    GIFT_EFFECT_SPEED,
    GIFT_EFFECT_COCOA,
    GIFT_EFFECT_ICE_VEST,
    GIFT_EFFECT_DOUBLE_JUMP,
    GIFT_EFFECT_SNOW_VEIL,
    GIFT_EFFECT_MAGAZINE_KILL,
    GIFT_EFFECT_COUNT
};

new const GIFT_EFFECT_NAMES[][] =
{
    "", "Прыжок выше на 40%", "Скорость движения +40%", "Регенерация здоровья",
    "Дополнительная броня до +50", "Двойной прыжок", "Снежное облако при попадании",
    "Полный магазин за убийство"
};

new g_GiftEffectChance, g_GiftEffectDuration;
new g_GiftSnowSprite;
new Float:g_GiftEffectEnd[MAX_PLAYERS + 1][GIFT_EFFECT_COUNT];
new Float:g_CocoaNextHeal[MAX_PLAYERS + 1];
new Float:g_GiftSnowVeilNext[MAX_PLAYERS + 1];
new bool:g_GiftJumpGrounded[MAX_PLAYERS + 1];
new bool:g_GiftDoubleJumpUsed[MAX_PLAYERS + 1];
new bool:g_GiftDoubleJumpPending[MAX_PLAYERS + 1];
new Float:g_GiftHealthBefore[MAX_PLAYERS + 1], Float:g_GiftArmorBefore[MAX_PLAYERS + 1];

PrecacheGiftEffects()
{
    g_GiftSnowSprite = precache_model(GIFT_SNOW_SPRITE);
    g_LastModelIndex = max(g_LastModelIndex, g_GiftSnowSprite);
}

InitGiftEffects()
{
    g_GiftEffectChance = register_cvar("incom_newyear_gifts_effect_chance", "20");
    g_GiftEffectDuration = register_cvar("incom_newyear_gifts_effect_duration", "20");
    RegisterHookChain(RG_CBasePlayer_ResetMaxSpeed, "GiftEffectSpeedPost", true);
    RegisterHookChain(RG_PM_Jump, "GiftEffectJumpPre");
    RegisterHookChain(RG_PM_Jump, "GiftEffectJumpPost", true);
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "GiftEffectDamagePre");
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "GiftEffectDamagePost", true);
    RegisterHookChain(RG_CBasePlayer_Killed, "GiftEffectKilledPost", true);
    RegisterHookChain(RG_CBasePlayer_Spawn, "GiftEffectSpawnPost", true);
}

bool:GiftEffectActive(id, effect)
{
    return id >= 1 && id <= MaxClients && is_user_alive(id) && get_pcvar_num(g_Enable)
        && get_pcvar_num(g_GiftEffectDuration) > 0 && get_gametime() < g_GiftEffectEnd[id][effect];
}

ClearGiftEffect(id, bool:restoreSpeed)
{
    new bool:hadSpeed = g_GiftEffectEnd[id][GIFT_EFFECT_SPEED] > 0.0;
    arrayset(g_GiftEffectEnd[id], 0, GIFT_EFFECT_COUNT);
    g_GiftJumpGrounded[id] = false;
    g_GiftDoubleJumpUsed[id] = false;
    g_GiftDoubleJumpPending[id] = false;
    g_GiftSnowVeilNext[id] = 0.0;
    remove_task(TASK_GIFT_EFFECT + id);
    if (restoreSpeed && hadSpeed && is_user_alive(id))
        rg_reset_maxspeed(id);
}

TryGiftEffect(id)
{
    new duration = clamp(get_pcvar_num(g_GiftEffectDuration), 0, 300);
    if (!duration || !GiftChance(g_GiftEffectChance))
        return;

    ApplyGiftEffect(id, random_num(GIFT_EFFECT_JUMP, GIFT_EFFECT_COUNT - 1), duration);
}

ApplyGiftEffect(id, effect, duration)
{
    new Float:now = get_gametime();
    new bool:first = g_GiftEffectEnd[id][effect] == 0.0;
    g_GiftEffectEnd[id][effect] = now + float(duration);
    if (effect == GIFT_EFFECT_COCOA && first)
        g_CocoaNextHeal[id] = now + 1.0;
    if (effect == GIFT_EFFECT_SPEED && first)
        GiftEffectSpeedPost(id);

    if (!task_exists(TASK_GIFT_EFFECT + id))
        set_task(0.2, "GiftEffectTick", TASK_GIFT_EFFECT + id, .flags = "b");
    if (effect == GIFT_EFFECT_ICE_VEST)
    {
        new added = GiveGiftIceVestArmor(id);
        client_print_color(id, print_team_blue, "^4[Новый год]^1 %s: ^3+%d^1 брони. На ^4%d сек.^1.",
            GIFT_EFFECT_NAMES[effect], added, duration);
        return;
    }
    client_print_color(id, print_team_blue, "^4[Новый год]^1 Эффект: ^3%s^1. На ^4%d сек.^1.",
        GIFT_EFFECT_NAMES[effect], duration);
}

GiveGiftIceVestArmor(id)
{
    new ArmorType:armorType;
    new current = rg_get_user_armor(id, armorType);
    new added = min(50, max(0, 100 - current));
    if (added)
        rg_set_user_armor(id, current + added, armorType == ARMOR_NONE ? ARMOR_KEVLAR : armorType);
    return added;
}

public GiftEffectTick(task)
{
    new id = task - TASK_GIFT_EFFECT;
    if (!is_user_connected(id) || !get_pcvar_num(g_Enable) || get_pcvar_num(g_GiftEffectDuration) <= 0)
    {
        ClearGiftEffect(id, true);
        return;
    }

    new Float:now = get_gametime(), bool:any;
    for (new effect = GIFT_EFFECT_JUMP; effect < GIFT_EFFECT_COUNT; effect++)
    {
        if (!g_GiftEffectEnd[id][effect])
            continue;
        if (now < g_GiftEffectEnd[id][effect])
        {
            any = true;
            continue;
        }
        g_GiftEffectEnd[id][effect] = 0.0;
        if (effect == GIFT_EFFECT_SPEED && is_user_alive(id))
            rg_reset_maxspeed(id);
    }
    if (!any)
    {
        remove_task(task);
        return;
    }

    if (!GiftEffectActive(id, GIFT_EFFECT_COCOA) || now < g_CocoaNextHeal[id])
        return;
    g_CocoaNextHeal[id] = now + 1.0;
    new Float:health = get_entvar(id, var_health);
    if (health < 100.0)
        set_entvar(id, var_health, floatmin(100.0, health + 5.0));
}

public GiftEffectSpeedPost(id)
{
    if (!GiftEffectActive(id, GIFT_EFFECT_SPEED))
        return HC_CONTINUE;

    new Float:speed = get_entvar(id, var_maxspeed);
    // Keep the game's freeze and immobilisation speed.
    if (speed > 10.0)
        set_entvar(id, var_maxspeed, speed * 1.40);
    return HC_CONTINUE;
}

public GiftEffectJumpPre(id)
{
    new bool:onGround = get_pmove(pm_onground) >= 0
        && get_pmove(pm_waterlevel) < 2 && get_pmove(pm_movetype) == MOVETYPE_WALK;
    if (GiftEffectActive(id, GIFT_EFFECT_JUMP))
        g_GiftJumpGrounded[id] = onGround;

    if (onGround)
    {
        g_GiftDoubleJumpUsed[id] = false;
        g_GiftDoubleJumpPending[id] = false;
    }
    else if (GiftEffectActive(id, GIFT_EFFECT_DOUBLE_JUMP)
        && !g_GiftDoubleJumpUsed[id]
        && (get_entvar(id, var_button) & IN_JUMP)
        && !(get_entvar(id, var_oldbuttons) & IN_JUMP))
    {
        g_GiftDoubleJumpPending[id] = true;
    }
    return HC_CONTINUE;
}

public GiftEffectJumpPost(id)
{
    if (g_GiftDoubleJumpPending[id])
    {
        g_GiftDoubleJumpPending[id] = false;
        if (GiftEffectActive(id, GIFT_EFFECT_DOUBLE_JUMP) && get_pmove(pm_onground) < 0
            && get_pmove(pm_waterlevel) < 2)
        {
            new Float:velocity[3];
            get_pmove(pm_velocity, velocity);
            velocity[2] = DOUBLE_JUMP_VELOCITY;
            set_pmove(pm_velocity, velocity);
            g_GiftDoubleJumpUsed[id] = true;
        }
    }

    if (!GiftEffectActive(id, GIFT_EFFECT_JUMP) || !g_GiftJumpGrounded[id])
        return HC_CONTINUE;

    g_GiftJumpGrounded[id] = false;
    if (get_pmove(pm_onground) < 0)
    {
        new Float:velocity[3];
        get_pmove(pm_velocity, velocity);
        if (velocity[2] > 0.0)
        {
            velocity[2] *= 1.40;
            set_pmove(pm_velocity, velocity);
        }
    }
    return HC_CONTINUE;
}

public GiftEffectDamagePre(id)
{
    if (GiftEffectActive(id, GIFT_EFFECT_COCOA) || GiftEffectActive(id, GIFT_EFFECT_SNOW_VEIL))
    {
        g_GiftHealthBefore[id] = get_entvar(id, var_health);
        g_GiftArmorBefore[id] = get_entvar(id, var_armorvalue);
    }
    return HC_CONTINUE;
}

public GiftEffectDamagePost(id, inflictor, attacker, Float:damage, damagebits)
{
    #pragma unused inflictor, damage, damagebits
    new Float:health = get_entvar(id, var_health);
    new Float:armor = get_entvar(id, var_armorvalue);
    if (health >= g_GiftHealthBefore[id] && armor >= g_GiftArmorBefore[id])
        return HC_CONTINUE;

    new Float:now = get_gametime();
    if (GiftEffectActive(id, GIFT_EFFECT_COCOA))
        g_CocoaNextHeal[id] = now + 5.0;
    if (GiftEffectActive(id, GIFT_EFFECT_SNOW_VEIL) && now >= g_GiftSnowVeilNext[id]
        && attacker >= 1 && attacker <= MaxClients && attacker != id && is_user_connected(attacker))
    {
        g_GiftSnowVeilNext[id] = now + SNOW_VEIL_COOLDOWN;
        GiftCreateSnowCloud(id, attacker);
    }
    return HC_CONTINUE;
}

GiftCreateSnowCloud(id, attacker)
{
    new Float:origin[3];
    get_entvar(id, var_origin, origin);
    origin[2] += 24.0;

    message_begin_f(MSG_ONE, SVC_TEMPENTITY, origin, attacker);
    write_byte(TE_SMOKE);
    write_coord_f(origin[0]);
    write_coord_f(origin[1]);
    write_coord_f(origin[2]);
    write_short(g_GiftSnowSprite);
    write_byte(18);
    write_byte(12);
    message_end();
}

public GiftEffectKilledPost(id, attacker, gibtype)
{
    #pragma unused gibtype
    // Reset per-life movement state while keeping all effect deadlines.
    g_GiftJumpGrounded[id] = false;
    g_GiftDoubleJumpUsed[id] = false;
    g_GiftDoubleJumpPending[id] = false;
    new Float:now = get_gametime();
    if (g_GiftEffectEnd[id][GIFT_EFFECT_COCOA] > now)
        g_CocoaNextHeal[id] = now + 5.0;

    if (attacker < 1 || attacker > MaxClients || attacker == id
        || !GiftEffectActive(attacker, GIFT_EFFECT_MAGAZINE_KILL))
        return HC_CONTINUE;

    new weapon = get_member(attacker, m_pActiveItem);
    if (weapon <= 0 || !((1 << get_member(weapon, m_iId)) & CSW_ALL_GUNS))
        return HC_CONTINUE;

    new maxClip = rg_get_iteminfo(weapon, ItemInfo_iMaxClip);
    if (maxClip > 0 && get_member(weapon, m_Weapon_iClip) < maxClip)
        set_member(weapon, m_Weapon_iClip, maxClip);
    return HC_CONTINUE;
}

public GiftEffectSpawnPost(id)
{
    g_GiftDoubleJumpUsed[id] = false;
    g_GiftDoubleJumpPending[id] = false;
    if (GiftEffectActive(id, GIFT_EFFECT_SPEED))
        rg_reset_maxspeed(id);
    if (GiftEffectActive(id, GIFT_EFFECT_ICE_VEST))
        GiveGiftIceVestArmor(id);
    return HC_CONTINUE;
}
