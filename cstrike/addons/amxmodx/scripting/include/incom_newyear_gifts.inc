#if defined _incom_newyear_gifts_included
    #endinput
#endif
#define _incom_newyear_gifts_included

#include <incom_case_drops>
#include <incom_case_stats>

// Credits count random New Year cases into the player's storage (respects vault limits).
native incom_newyear_gift_case_credit(id, count);

// Applies a random gift effect (same pool as ordinary gifts) for duration seconds.
native incom_newyear_gift_effect_random(id, duration);

// Credits snowflakes while the New Year event is enabled.
native incom_newyear_snowflakes_credit(id, amount);

#define GIFT_MAX_BALANCE 999999
#define GIFT_BASE_SKINS 28
#define GIFT_EXTRA_SKINS 9
#define GIFT_WEAPON_VARIANTS 13
#define GIFT_FIREARM_END (GIFT_BASE_SKINS + CASE_WEAPON_COUNT * GIFT_EXTRA_SKINS)
#define GIFT_LEGACY_KNIFE_VARIANTS 24
#define GIFT_KNIFE_VARIANTS 32
#define GIFT_WINTER_SKINS (GIFT_FIREARM_END + GIFT_KNIFE_VARIANTS - CASE_RARITY_COUNT)
#define PALETTE_AWP_COUNT 11
#define PALETTE_LEGACY_COUNT 13
#define PALETTE_RIFLE_COUNT (2 * CASE_RARITY_COUNT)
#define PALETTE_SKIN_COUNT (PALETTE_LEGACY_COUNT + PALETTE_RIFLE_COUNT)
#define HERITAGE_FIRST_SKIN (GIFT_WINTER_SKINS + PALETTE_LEGACY_COUNT)
#define HERITAGE_SKIN_COUNT 18
#define PALETTE_RIFLE_FIRST (HERITAGE_FIRST_SKIN + HERITAGE_SKIN_COUNT)
#define GIFT_COLLECTION_SIZE (PALETTE_RIFLE_FIRST + PALETTE_RIFLE_COUNT)

enum _:HeritageSkinData
{
    HeritageWeapon,
    HeritageRarity,
    HeritageName[24],
    HeritageFile[32],
    HeritageKnifeFamily
};

// Slot order is part of the stored case reward format.
new const HERITAGE_SKINS[HERITAGE_SKIN_COUNT][HeritageSkinData] = {
    {CASE_WEAPON_M4A1, CASE_RARITY_COMMON, "INCOM", "m4a1_incom", -1},
    {CASE_WEAPON_AK47, CASE_RARITY_COMMON, "INCOM", "ak47_incom", -1},
    {CASE_WEAPON_DEAGLE, CASE_RARITY_COMMON, "Christmas", "deagle_xmas", -1},
    {CASE_WEAPON_AWP, CASE_RARITY_RARE, "Fever Dream", "awp_fever_dream", -1},
    {CASE_WEAPON_AK47, CASE_RARITY_RARE, "Elite Build", "ak47_elite_build", -1},
    {CASE_WEAPON_M4A1, CASE_RARITY_RARE, "Golden Coil", "m4a1_golden_coil", -1},
    {CASE_WEAPON_AWP, CASE_RARITY_EPIC, "Lightning Strike", "awp_lightning_strike", -1},
    {CASE_WEAPON_DEAGLE, CASE_RARITY_EPIC, "Blaze", "deagle_blaze", -1},
    {CASE_WEAPON_M4A1, CASE_RARITY_EPIC, "Asiimov", "m4a1_asiimov", -1},
    {CASE_WEAPON_AK47, CASE_RARITY_EPIC, "Bloodsport", "ak47_bloodsport", -1},
    {CASE_WEAPON_AWP, CASE_RARITY_LEGENDARY, "Dragon Lore", "awp_dragon_lore", -1},
    {CASE_WEAPON_GLOCK, CASE_RARITY_LEGENDARY, "Fade", "glock_fade", -1},
    {CASE_WEAPON_AK47, CASE_RARITY_LEGENDARY, "Fire Serpent", "ak47_fire_serpent", -1},
    {CASE_WEAPON_M4A1, CASE_RARITY_LEGENDARY, "Chantico's Fire", "m4a1_chanticos_fire", -1},
    {CASE_WEAPON_USP, CASE_RARITY_LEGENDARY, "Kill Confirmed", "usp_kill_confirmed", -1},
    {CASE_WEAPON_BUTTERFLY, CASE_RARITY_LEGENDARY, "Doppler Emerald", "karambit_emerald", 2},
    {CASE_WEAPON_BUTTERFLY, CASE_RARITY_LEGENDARY, "Crimson Web", "butterfly_crimson_web", 0},
    {CASE_WEAPON_BUTTERFLY, CASE_RARITY_LEGENDARY, "Case Hardened", "skeleton_case_hardened", 1}
};

new const GIFT_EXTRA_TIERS[GIFT_EXTRA_SKINS] = {0, 0, 0, 1, 1, 1, 2, 2, 3};
// Keep the old collection IDs and migrate their ownership and queued rewards.
new const GIFT_SKIN_REPLACEMENTS[][2] = {
    {28, 0}, {33, 1}, {37, 4}, {41, 40}, {48, 8}, {51, 50},
    {12, 55}, {60, 59}, {64, 16}, {69, 68}, {75, 73}, {21, 76}, {63, 15},
    {92, 27}, {93, 27},
    {34, 35}, {43, 6}, {10, 53}, {62, 14}, {71, 70}, {80, 22},
    {36, 3}, {45, 7}, {54, 11}, {19, 72}, {81, 23},
    {GIFT_WINTER_SKINS + 7, GIFT_WINTER_SKINS + 8},
    {GIFT_WINTER_SKINS + 10, GIFT_WINTER_SKINS + 9},
    {HERITAGE_FIRST_SKIN + 2, HERITAGE_FIRST_SKIN}
};
new const GIFT_WINTER_KNIFE_VARIANTS[] = {3, 22, 31};

stock GiftWaveSize(requested, active, cap, freePoints)
{
    return min(requested, min(max(0, cap - active), freePoints));
}

stock GiftAddBalance(balance, amount)
{
    return min(GIFT_MAX_BALANCE, balance + amount);
}

stock GiftSkinIndex(weapon, rarity)
{
    return weapon * CASE_RARITY_COUNT + rarity;
}

stock GiftVariantCount(weapon)
{
    if (weapon == CASE_WEAPON_BUTTERFLY)
        return GIFT_KNIFE_VARIANTS;
    return GIFT_WEAPON_VARIANTS;
}

stock GiftVariantIndex(weapon, variant)
{
    if (variant < CASE_RARITY_COUNT)
        return GiftSkinIndex(weapon, variant);
    if (weapon == CASE_WEAPON_BUTTERFLY)
        return GIFT_FIREARM_END + variant - CASE_RARITY_COUNT;
    return GIFT_BASE_SKINS + weapon * GIFT_EXTRA_SKINS + variant - CASE_RARITY_COUNT;
}

stock PaletteVariantCount(weapon)
{
    return weapon == CASE_WEAPON_AWP ? PALETTE_AWP_COUNT
        : (weapon == CASE_WEAPON_BUTTERFLY ? PALETTE_LEGACY_COUNT - PALETTE_AWP_COUNT : 0);
}

stock PaletteRifleOffset(weapon)
{
    switch (weapon)
    {
        case CASE_WEAPON_AK47: return 0;
        case CASE_WEAPON_M4A1: return CASE_RARITY_COUNT;
    }
    return -1;
}

stock bool:IsHeritageSkin(index)
{
    return index >= HERITAGE_FIRST_SKIN && index < PALETTE_RIFLE_FIRST;
}

stock LegacyCollectionVariantCount(weapon)
{
    new count = GiftVariantCount(weapon) + PaletteVariantCount(weapon);
    for (new slot; slot < sizeof HERITAGE_SKINS; slot++)
        if (HERITAGE_SKINS[slot][HeritageWeapon] == weapon)
            count++;
    return count;
}

stock CollectionVariantCount(weapon)
{
    return LegacyCollectionVariantCount(weapon) + (PaletteRifleOffset(weapon) < 0 ? 0 : CASE_RARITY_COUNT);
}

stock CollectionVariantIndex(weapon, variant)
{
    new count = GiftVariantCount(weapon);
    if (variant < count)
        return GiftVariantIndex(weapon, variant);
    variant -= count;
    count = PaletteVariantCount(weapon);
    if (variant < count)
        return GIFT_WINTER_SKINS + variant + (weapon == CASE_WEAPON_BUTTERFLY ? PALETTE_AWP_COUNT : 0);
    variant -= count;
    for (new slot; slot < sizeof HERITAGE_SKINS; slot++)
        if (HERITAGE_SKINS[slot][HeritageWeapon] == weapon && variant-- == 0)
            return HERITAGE_FIRST_SKIN + slot;
    new offset = PaletteRifleOffset(weapon);
    if (offset >= 0 && variant < CASE_RARITY_COUNT)
        return PALETTE_RIFLE_FIRST + offset + variant;
    return -1;
}

stock GiftSkinWeapon(index)
{
    if (index >= PALETTE_RIFLE_FIRST)
        return index - PALETTE_RIFLE_FIRST < CASE_RARITY_COUNT ? CASE_WEAPON_AK47 : CASE_WEAPON_M4A1;
    if (IsHeritageSkin(index))
        return HERITAGE_SKINS[index - HERITAGE_FIRST_SKIN][HeritageWeapon];
    if (index >= GIFT_WINTER_SKINS)
        return index < GIFT_WINTER_SKINS + PALETTE_AWP_COUNT ? CASE_WEAPON_AWP : CASE_WEAPON_BUTTERFLY;
    if (index >= GIFT_FIREARM_END)
        return CASE_WEAPON_BUTTERFLY;
    return index < GIFT_BASE_SKINS ? index / CASE_RARITY_COUNT
        : (index - GIFT_BASE_SKINS) / GIFT_EXTRA_SKINS;
}

stock GiftSkinVariant(index)
{
    if (index >= PALETTE_RIFLE_FIRST)
        return LegacyCollectionVariantCount(GiftSkinWeapon(index)) + (index - PALETTE_RIFLE_FIRST) % CASE_RARITY_COUNT;
    if (IsHeritageSkin(index))
    {
        new weapon = GiftSkinWeapon(index), variant = GiftVariantCount(weapon) + PaletteVariantCount(weapon);
        for (new slot; slot < index - HERITAGE_FIRST_SKIN; slot++)
            if (HERITAGE_SKINS[slot][HeritageWeapon] == weapon)
                variant++;
        return variant;
    }
    if (index >= GIFT_WINTER_SKINS)
    {
        new slot = index - GIFT_WINTER_SKINS;
        return slot < PALETTE_AWP_COUNT ? GIFT_WEAPON_VARIANTS + slot
            : GIFT_KNIFE_VARIANTS + slot - PALETTE_AWP_COUNT;
    }
    if (index >= GIFT_FIREARM_END)
        return CASE_RARITY_COUNT + index - GIFT_FIREARM_END;
    return index < GIFT_BASE_SKINS ? index % CASE_RARITY_COUNT
        : CASE_RARITY_COUNT + (index - GIFT_BASE_SKINS) % GIFT_EXTRA_SKINS;
}

stock GiftSkinRarity(index)
{
    if (index >= PALETTE_RIFLE_FIRST)
        return (index - PALETTE_RIFLE_FIRST) % CASE_RARITY_COUNT;
    if (IsHeritageSkin(index))
        return HERITAGE_SKINS[index - HERITAGE_FIRST_SKIN][HeritageRarity];
    if (index >= GIFT_WINTER_SKINS)
        return min((index - GIFT_WINTER_SKINS) / 3, CASE_RARITY_LEGENDARY);
    new variant = GiftSkinVariant(index);
    if (GiftSkinWeapon(index) == CASE_WEAPON_BUTTERFLY)
        return variant < 8 ? variant % CASE_RARITY_COUNT : ((variant - 8) % 8) / 2;
    return variant < CASE_RARITY_COUNT ? variant : GIFT_EXTRA_TIERS[variant - CASE_RARITY_COUNT];
}

stock ReplacedLegendaryKnifeVariant(variant)
{
    switch (variant)
    {
        case 7: return 3;
        case 23: return 22;
        case 30: return 31;
    }
    return -1;
}

stock GiftSkinReplacement(index)
{
    for (new i; i < sizeof GIFT_SKIN_REPLACEMENTS; i++)
        if (GIFT_SKIN_REPLACEMENTS[i][0] == index)
            return GIFT_SKIN_REPLACEMENTS[i][1];
    return index;
}

// Preserve inventory IDs and queue codes for skins retired from active drops.
stock bool:CollectionSkinRetired(index)
{
    if (GiftSkinReplacement(index) != index)
        return true;
    if (index < GIFT_WINTER_SKINS && GiftSkinWeapon(index) == CASE_WEAPON_BUTTERFLY)
    {
        new variant = GiftSkinVariant(index);
        for (new i; i < sizeof GIFT_WINTER_KNIFE_VARIANTS; i++)
            if (GIFT_WINTER_KNIFE_VARIANTS[i] == variant)
                return false;
        return true;
    }
    switch (index)
    {
        case 2, 13, 18, 20, 30, 31, 38, 42, 44, 46, 49, 52, 56, 61, 66, 67, 77, 79,
             GIFT_WINTER_SKINS + 1, GIFT_WINTER_SKINS + 4, GIFT_WINTER_SKINS + 6, GIFT_WINTER_SKINS + 10: return true;
    }
    return false;
}

stock GiftRaritySkins(weapon, rarity, skins[GIFT_KNIFE_VARIANTS])
{
    new count;
    for (new variant = 0; variant < GiftVariantCount(weapon); variant++)
    {
        new index = GiftVariantIndex(weapon, variant);
        if (GiftSkinRarity(index) != rarity || CollectionSkinRetired(index))
            continue;
        skins[count++] = index;
    }
    return count;
}

stock GiftRollSkin(weapon, rarity)
{
    new skins[GIFT_KNIFE_VARIANTS], count = GiftRaritySkins(weapon, rarity, skins);
    return count ? skins[random_num(0, count - 1)] : -1;
}

// An inventory valuation uses the same price snapshot for every account.
native bool:incom_inventory_prices(Float:prices[], count);
native Float:incom_inventory_value(const key[], const Float:prices[], count, &mostValuableSkin = -1);
