#if defined _incom_newyear_gifts_included
    #endinput
#endif
#define _incom_newyear_gifts_included

#include <incom_case_drops>

#define GIFT_MAX_BALANCE 999999
#define GIFT_BASE_SKINS 28
#define GIFT_EXTRA_SKINS 9
#define GIFT_WEAPON_VARIANTS 13
#define GIFT_FIREARM_END (GIFT_BASE_SKINS + CASE_WEAPON_COUNT * GIFT_EXTRA_SKINS)
#define GIFT_LEGACY_KNIFE_VARIANTS 24
#define GIFT_KNIFE_VARIANTS 32
#define GIFT_WINTER_SKINS (GIFT_FIREARM_END + GIFT_KNIFE_VARIANTS - CASE_RARITY_COUNT)
#define PALETTE_AWP_COUNT 11
#define PALETTE_SKIN_COUNT 13
#define GIFT_COLLECTION_SIZE (GIFT_WINTER_SKINS + PALETTE_SKIN_COUNT)

new const GIFT_EXTRA_TIERS[GIFT_EXTRA_SKINS] = {0, 0, 0, 1, 1, 1, 2, 2, 3};
// Keep the old collection IDs and migrate their ownership and queued rewards.
new const GIFT_SKIN_REPLACEMENTS[][2] = {
    {28, 0}, {33, 1}, {37, 4}, {41, 40}, {48, 8}, {51, 50},
    {12, 55}, {60, 59}, {64, 16}, {69, 68}, {75, 73}, {21, 76}, {63, 15},
    {92, 27}, {93, 27},
    {34, 35}, {43, 6}, {10, 53}, {62, 14}, {71, 70}, {80, 22},
    {GIFT_WINTER_SKINS + 7, GIFT_WINTER_SKINS + 8},
    {GIFT_WINTER_SKINS + 10, GIFT_WINTER_SKINS + 9}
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

stock CollectionVariantCount(weapon)
{
    return GiftVariantCount(weapon) + (weapon == CASE_WEAPON_AWP ? PALETTE_AWP_COUNT
        : (weapon == CASE_WEAPON_BUTTERFLY ? PALETTE_SKIN_COUNT - PALETTE_AWP_COUNT : 0));
}

stock CollectionVariantIndex(weapon, variant)
{
    new count = GiftVariantCount(weapon);
    if (variant < count)
        return GiftVariantIndex(weapon, variant);
    return GIFT_WINTER_SKINS + variant - count + (weapon == CASE_WEAPON_BUTTERFLY ? PALETTE_AWP_COUNT : 0);
}

stock GiftSkinWeapon(index)
{
    if (index >= GIFT_WINTER_SKINS)
        return index < GIFT_WINTER_SKINS + PALETTE_AWP_COUNT ? CASE_WEAPON_AWP : CASE_WEAPON_BUTTERFLY;
    if (index >= GIFT_FIREARM_END)
        return CASE_WEAPON_BUTTERFLY;
    return index < GIFT_BASE_SKINS ? index / CASE_RARITY_COUNT
        : (index - GIFT_BASE_SKINS) / GIFT_EXTRA_SKINS;
}

stock GiftSkinVariant(index)
{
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

stock GiftRollSkin(weapon, rarity)
{
    new variants[GIFT_KNIFE_VARIANTS], count;
    for (new variant = 0; variant < GiftVariantCount(weapon); variant++)
    {
        new index = GiftVariantIndex(weapon, variant);
        if (GiftSkinRarity(index) != rarity || CollectionSkinRetired(index))
            continue;
        variants[count++] = variant;
    }
    return GiftVariantIndex(weapon, variants[random_num(0, count - 1)]);
}
