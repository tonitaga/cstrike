#define TASK_GIFT_EFFECT 7300
#define GIFT_SMOKE_CLASS "incom_newyear_gift_smoke"
#define GIFT_SMOKE_SPRITE "sprites/gas_puff_02.spr"
#define DOUBLE_JUMP_VELOCITY 268.328157
#define GIFT_SMOKE_BASE_RADIUS 128.0
#define GIFT_SMOKE_BASE_PUFF_SCALE 2.5
#define GIFT_SMOKE_ALPHA 235.0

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
    "", "Высота прыжка", "Скорость движения", "Регенерация здоровья",
    "Дополнительная броня до +50", "Прыжки подряд", "Снежное облако при попадании",
    "Полный магазин за убийство"
};

new g_GiftEffectChance, g_GiftEffectDuration;
new g_GiftSnowVeilDuration, g_GiftSnowVeilSize;
new g_GiftSnowSprite, g_GiftSmokePieces;
new g_GiftEffectStrength[MAX_PLAYERS + 1][GIFT_EFFECT_COUNT];
new Float:g_GiftEffectEnd[MAX_PLAYERS + 1][GIFT_EFFECT_COUNT];
new Float:g_CocoaNextHeal[MAX_PLAYERS + 1];
new Float:g_GiftSnowVeilNext[MAX_PLAYERS + 1];
new bool:g_GiftJumpGrounded[MAX_PLAYERS + 1];
new g_GiftAirJumpsUsed[MAX_PLAYERS + 1];
new bool:g_GiftDoubleJumpPending[MAX_PLAYERS + 1];
new Float:g_GiftHealthBefore[MAX_PLAYERS + 1], Float:g_GiftArmorBefore[MAX_PLAYERS + 1];

PrecacheGiftEffects()
{
    g_GiftSnowSprite = precache_model(GIFT_SMOKE_SPRITE);
    g_LastModelIndex = max(g_LastModelIndex, g_GiftSnowSprite);
}

InitGiftEffects()
{
    g_GiftEffectChance = register_cvar("incom_newyear_gifts_effect_chance", "20");
    g_GiftEffectDuration = register_cvar("incom_newyear_gifts_effect_duration", "20");
    g_GiftSnowVeilDuration = register_cvar("incom_newyear_gifts_snow_veil_duration", "5");
    g_GiftSnowVeilSize = register_cvar("incom_newyear_gifts_snow_veil_size", "0.5");
    g_GiftSmokePieces = get_cvar_pointer("amx_smokegren_pieces");
    register_think(GIFT_SMOKE_CLASS, "GiftNewYearSmokeThink");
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
    arrayset(g_GiftEffectStrength[id], 0, GIFT_EFFECT_COUNT);
    g_GiftJumpGrounded[id] = false;
    g_GiftAirJumpsUsed[id] = 0;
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

    ApplyRandomGiftEffect(id, duration);
}

ApplyAllGiftEffects(id)
{
    new duration = clamp(get_pcvar_num(g_GiftEffectDuration), 0, 300);
    if (!duration)
        return;

    for (new effect = GIFT_EFFECT_JUMP; effect < GIFT_EFFECT_COUNT; effect++)
    {
        if (effect == GIFT_EFFECT_SNOW_VEIL && get_pcvar_num(g_GiftSnowVeilDuration) <= 0)
            continue;
        ApplyGiftEffect(id, effect, duration);
    }
}

ApplyRandomGiftEffect(id, duration)
{
    ApplyGiftEffect(id, random_num(GIFT_EFFECT_JUMP, GIFT_EFFECT_COUNT - 1), duration);
}

RollGiftEffectStrength(effect)
{
    switch (effect)
    {
        case GIFT_EFFECT_JUMP, GIFT_EFFECT_SPEED: return random_num(4, 15) * 5;
        case GIFT_EFFECT_COCOA: return random_num(5, 10);
        case GIFT_EFFECT_DOUBLE_JUMP: return random_num(2, 5);
    }
    return 0;
}

ApplyGiftEffect(id, effect, duration)
{
    new Float:now = get_gametime();
    new bool:wasActive = g_GiftEffectEnd[id][effect] > now;
    new strength = RollGiftEffectStrength(effect);
    new description[96];
    if (wasActive && strength < g_GiftEffectStrength[id][effect])
        g_GiftEffectEnd[id][effect] += float(duration);
    else
    {
        g_GiftEffectStrength[id][effect] = strength;
        g_GiftEffectEnd[id][effect] = floatmax(g_GiftEffectEnd[id][effect], now + float(duration));
    }
    new remaining = floatround(g_GiftEffectEnd[id][effect] - now, floatround_ceil);
    if (!task_exists(TASK_GIFT_EFFECT + id))
        set_task(0.2, "GiftEffectTick", TASK_GIFT_EFFECT + id, .flags = "b");

    switch (effect)
    {
        case GIFT_EFFECT_JUMP, GIFT_EFFECT_SPEED:
        {
            if (effect == GIFT_EFFECT_SPEED)
                rg_reset_maxspeed(id);
            formatex(description, charsmax(description), "%s +%d%%",
                GIFT_EFFECT_NAMES[effect], g_GiftEffectStrength[id][effect]);
        }
        case GIFT_EFFECT_COCOA:
        {
            if (!wasActive)
                g_CocoaNextHeal[id] = now + 1.0;
            formatex(description, charsmax(description), "%s +%d HP/сек.",
                GIFT_EFFECT_NAMES[effect], g_GiftEffectStrength[id][effect]);
        }
        case GIFT_EFFECT_DOUBLE_JUMP:
        {
            formatex(description, charsmax(description), "%s: %d",
                GIFT_EFFECT_NAMES[effect], g_GiftEffectStrength[id][effect]);
        }
        case GIFT_EFFECT_ICE_VEST:
        {
            new added = GiveGiftIceVestArmor(id);
            client_print_color(id, print_team_blue, "^4[Новый год]^1 %s: ^3+%d^1 брони. На ^4%d сек.^1.",
                GIFT_EFFECT_NAMES[effect], added, remaining);
            return;
        }
        default:
            copy(description, charsmax(description), GIFT_EFFECT_NAMES[effect]);
    }

    client_print_color(id, print_team_blue, "^4[Новый год]^1 Эффект: ^3%s^1. На ^4%d сек.^1.",
        description, remaining);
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
        set_entvar(id, var_health, floatmin(100.0, health + float(g_GiftEffectStrength[id][GIFT_EFFECT_COCOA])));
}

public GiftEffectSpeedPost(id)
{
    if (!GiftEffectActive(id, GIFT_EFFECT_SPEED))
        return HC_CONTINUE;

    new Float:speed = get_entvar(id, var_maxspeed);
    // Keep the game's freeze and immobilisation speed.
    if (speed > 10.0)
        set_entvar(id, var_maxspeed, speed * (1.0 + g_GiftEffectStrength[id][GIFT_EFFECT_SPEED] / 100.0));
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
        g_GiftAirJumpsUsed[id] = 0;
        g_GiftDoubleJumpPending[id] = false;
    }
    else if (GiftEffectActive(id, GIFT_EFFECT_DOUBLE_JUMP)
        && g_GiftAirJumpsUsed[id] < g_GiftEffectStrength[id][GIFT_EFFECT_DOUBLE_JUMP] - 1
        && (get_entvar(id, var_button) & IN_JUMP)
        && !(get_pmove(pm_oldbuttons) & IN_JUMP))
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
            && get_pmove(pm_waterlevel) < 2 && get_pmove(pm_movetype) == MOVETYPE_WALK)
        {
            new Float:velocity[3];
            get_pmove(pm_velocity, velocity);
            velocity[2] = DOUBLE_JUMP_VELOCITY;
            set_pmove(pm_velocity, velocity);
            g_GiftAirJumpsUsed[id]++;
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
            // Jump height is proportional to the square of the launch speed.
            velocity[2] *= floatsqroot(1.0 + g_GiftEffectStrength[id][GIFT_EFFECT_JUMP] / 100.0);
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
        GiftCreateSnowCloud(id, attacker);
    }
    return HC_CONTINUE;
}

GiftCreateSnowCloud(id, attacker)
{
    new duration = clamp(get_pcvar_num(g_GiftSnowVeilDuration), 0, 30);
    if (!duration)
        return;

    new Float:size = floatmin(2.0, floatmax(0.1, get_pcvar_float(g_GiftSnowVeilSize)));
    new Float:now = get_gametime();
    g_GiftSnowVeilNext[id] = now + float(duration);

    new Float:ownerOrigin[3], Float:attackerOrigin[3], Float:center[3], Float:velocity[3], Float:color[3];
    get_entvar(id, var_origin, center);
    ownerOrigin[0] = center[0];
    ownerOrigin[1] = center[1];
    ownerOrigin[2] = center[2];
    get_entvar(attacker, var_origin, attackerOrigin);

    new Float:forwardX = attackerOrigin[0] - ownerOrigin[0];
    new Float:forwardY = attackerOrigin[1] - ownerOrigin[1];
    new Float:forwardLength = floatsqroot(forwardX * forwardX + forwardY * forwardY);
    if (forwardLength > 0.001)
    {
        forwardX /= forwardLength;
        forwardY /= forwardLength;
    }
    else
    {
        new Float:angles[3];
        get_entvar(id, var_v_angle, angles);
        forwardX = floatcos(angles[1], degrees);
        forwardY = floatsin(angles[1], degrees);
    }

    new Float:puffScale = GIFT_SMOKE_BASE_PUFF_SCALE * size;
    new Float:radius = GIFT_SMOKE_BASE_RADIUS * size;
    new Float:forwardDistance = floatmin(192.0, floatmax(64.0, radius + 24.0));
    center[0] += forwardX * forwardDistance;
    center[1] += forwardY * forwardDistance;
    center[2] += 2.0;

    velocity[2] = 18.0;
    color[0] = 110.0;
    color[1] = 235.0;
    color[2] = 255.0;
    GiftCreateSmokePuff(center, velocity, puffScale * 1.25, float(duration), color);

    new pieces = g_GiftSmokePieces ? clamp(get_pcvar_num(g_GiftSmokePieces), 2, 8) : 8;
    for (new ring; ring < 2; ring++)
    {
        new Float:ringRadiusScale = ring == 0 ? 0.52 : 1.0;
        for (new puff; puff < pieces; puff++)
        {
            new Float:angle = float(puff) * (360.0 / float(pieces)) + float(ring) * 22.5;
            new Float:directionX = floatcos(angle, degrees);
            new Float:directionY = floatsin(angle, degrees);
            new Float:ringRadius = radius * ringRadiusScale * random_float(0.86, 1.0);
            new Float:origin[3];
            origin[0] = center[0] + directionX * ringRadius;
            origin[1] = center[1] + directionY * ringRadius;
            origin[2] = center[2] + random_float(0.0, 6.0);
            velocity[0] = directionX * random_float(3.0, 8.0);
            velocity[1] = directionY * random_float(3.0, 8.0);
            velocity[2] = random_float(ring == 0 ? 13.0 : 17.0, ring == 0 ? 25.0 : 31.0);
            color[0] = ring == 0 ? 35.0 : 20.0;
            color[1] = ring == 0 ? 195.0 : 120.0;
            color[2] = 255.0;
            GiftCreateSmokePuff(origin, velocity, puffScale * random_float(0.9, 1.25), float(duration), color);
        }
    }
}

GiftCreateSmokePuff(const Float:origin[3], const Float:velocity[3], Float:scale, Float:duration,
    const Float:color[3])
{
    new entity = create_entity("info_target");
    if (!entity)
        return;

    set_pev(entity, pev_classname, GIFT_SMOKE_CLASS);
    engfunc(EngFunc_SetModel, entity, GIFT_SMOKE_SPRITE);
    engfunc(EngFunc_SetOrigin, entity, origin);
    set_pev(entity, pev_movetype, MOVETYPE_NOCLIP);
    set_pev(entity, pev_solid, SOLID_NOT);
    set_pev(entity, pev_gravity, 0.0);
    set_pev(entity, pev_velocity, velocity);
    set_pev(entity, pev_scale, scale);
    set_pev(entity, pev_rendermode, kRenderTransAlpha);
    set_pev(entity, pev_rendercolor, color);
    set_pev(entity, pev_renderamt, GIFT_SMOKE_ALPHA);
    set_pev(entity, pev_fuser1, get_gametime() + duration);
    set_pev(entity, pev_fuser2, duration);
    set_pev(entity, pev_fuser3, scale);
    set_pev(entity, pev_nextthink, get_gametime() + 0.1);
}

public GiftNewYearSmokeThink(entity)
{
    new Float:now = get_gametime(), Float:expires, Float:duration, Float:startScale;
    pev(entity, pev_fuser1, expires);
    pev(entity, pev_fuser2, duration);
    pev(entity, pev_fuser3, startScale);

    new Float:remaining = expires - now;
    if (remaining <= 0.0)
    {
        set_pev(entity, pev_flags, pev(entity, pev_flags) | FL_KILLME);
        return;
    }

    new Float:elapsed = duration - remaining;
    set_pev(entity, pev_scale, startScale * (1.0 + floatmin(0.45, elapsed * 0.09)));

    new Float:fadeDuration = floatmin(1.0, duration * 0.25);
    if (remaining < fadeDuration)
        set_pev(entity, pev_renderamt, GIFT_SMOKE_ALPHA * remaining / fadeDuration);

    set_pev(entity, pev_nextthink, now + 0.1);
}

public GiftEffectKilledPost(id, attacker, gibtype)
{
    #pragma unused gibtype
    // Reset per-life movement state while keeping all effect deadlines.
    g_GiftJumpGrounded[id] = false;
    g_GiftAirJumpsUsed[id] = 0;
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
    g_GiftAirJumpsUsed[id] = 0;
    g_GiftDoubleJumpPending[id] = false;
    if (GiftEffectActive(id, GIFT_EFFECT_SPEED))
        rg_reset_maxspeed(id);
    if (GiftEffectActive(id, GIFT_EFFECT_ICE_VEST))
        GiveGiftIceVestArmor(id);
    return HC_CONTINUE;
}
