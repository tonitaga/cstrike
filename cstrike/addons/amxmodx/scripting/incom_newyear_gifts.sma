#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <engine>
#include <fakemeta>
#include <hamsandwich>
#include <nvault>
#include <reapi>
#include <aes_v>
#include <incom_newyear_gifts>
#include <incom_currency_admin>
#include <incom_case_reveal>
#include <incom_tokens>
#include <incom_case_stats>
#include <incom_boost>
#include <incom_teamdm_shooting>

native bool:is_vote_started();

// Profile transfers can load two inventories and their case queues at once.
#pragma dynamic 49152

#define MAX_GIFTS 24
#define MAX_GIFT_POINTS 128
#define AUTO_POINT_LIFETIME 120.0
#define AUTO_POINT_SPACING 84.0
#define MAX_FLOOR_SHIFT 64.0
#define QUEST_DATA 192
#define QUEST_MARKER "|Q1 "
#define PROFILE_SIZE ((GIFT_WINTER_SKINS + 1) * 7 + CASE_TYPE_COUNT * (CASE_STOCK_MAX + 1) + QUEST_DATA + 1)
#define MIN_POINT_DISTANCE 48.0
#define TASK_CASE_REVEAL 7100
#define TASK_GIFT_MINE 9300
#define TASK_GIFT_SHOW 9400
#define GIFT_SHOW_SEGMENTS 12
#define GIFT_SHOW_BEAM_LIFE 8    // 0.8 s, in 0.1 s units
#define GIFT_SHOW_BEAM_WIDTH 18  // capture-zone style thick beams
#define GIFT_SHOW_HEIGHT 48.0
#define GIFT_SHOW_POINTS_PER_TICK 2  // a couple per tick: no datagram overflow
#define GIFT_SHOW_RING_RADIUS 24.0   // Half of MIN_POINT_DISTANCE: touching rings mark the spacing limit.

// Admin-only overlay colors for amx_gift_show.
new const GIFT_SHOW_COLOR[] = {255, 180, 60};
new const GIFT_POST_COLOR[] = {255, 240, 160};

new g_GiftShowAdmin, g_GiftShowBeam, g_GiftShowCount, g_GiftShowCursor;
new Float:g_GiftShowRings[MAX_GIFT_POINTS][GIFT_SHOW_SEGMENTS][3];
#define MINE_OFFER_SECONDS 8.0
#define MINE_SITE_RADIUS 56.0
#define MINE_SITE_STEP_HEIGHT 24.0
#define MINE_EXPLOSION_SOUND "weapons/c4_explode1.wav"
#define CASE_BOX_OPEN_TIME 0.50
#define CASE_BATCH_MAX 5
#define CASE_PURCHASE_MAX 50
// Keep the larger storage buffer for queues saved under the previous limit.
#define CASE_STOCK_LIMIT 200
#define CASE_FAST_BATCH 5
#define CASE_ROULETTE_MAX 200
#define CASE_OPEN_ALL (CASE_STOCK_MAX + 1)
#define CASE_OPEN_ALL_FAST (CASE_STOCK_MAX + 2)
#define CASE_OPEN_INSTANT (CASE_STOCK_MAX + 3)
#define CASE_VIEW_CONTENTS -1
#define CASE_RESULT_HOLD 1.85
#define COLLECTION_MODEL_LAST_INDEX 511
#define TASK_UPGRADE_REVEAL 6600
#define UPGRADE_SPIN_MS 8000
#define UPGRADE_LANDING_TIME 0.35
#define UPGRADE_MULTIPLIER_COUNT 4
#define UPGRADE_FULL_TURNS 8
#define UPGRADE_TICK_DEG 30

enum
{
    CASE_EVENT_NEW_YEAR,
    CASE_EVENT_TOKENS
};

enum _:MinePlantState
{
    MINE_PLANT_NONE,
    MINE_PLANT_OFFER,
    MINE_PLANTING
};

enum _:CaseType
{
    CaseEvent,
    CaseName[32],
    bool:CaseAvailable
};

enum _:InventoryAction
{
    INVENTORY_ACTION_NONE,
    INVENTORY_ACTION_SELL,
    INVENTORY_ACTION_QUICK_SELL,
    INVENTORY_ACTION_TRANSFER,
    INVENTORY_ACTION_EQUIP,
    INVENTORY_ACTION_COUNT
};

enum _:InventoryView
{
    INVENTORY_BY_RARITY,
    INVENTORY_BY_COPIES,
    INVENTORY_DUPLICATES,
    INVENTORY_RECENT
};

#define RECENT_SKIN_LIMIT 24

new const INVENTORY_VIEW_NAMES[][] = {"По редкости", "По числу копий", "Только дубликаты", "Недавно выпавшие"};

enum
{
    CONVERT_TOKENS_TO_SNOW,
    CONVERT_SNOW_TO_TOKENS,
    CONVERT_ANEW_TO_TOKENS
};

#define ANEW_TO_TOKEN_RATE 5
new const CONVERT_AMOUNTS[] = {1, 5, 10, 25, 50};

new const CASE_EVENTS[][] = {"Новый год", "Кейсы за жетоны"};
#define CASE_TYPE_PALETTE CASE_TYPE_COUNT
#define CASE_TYPE_HERITAGE (CASE_TYPE_COUNT + TOKEN_CASE_HERITAGE)
// Type positions match the drop API and stored queue order. Append future types.
new const CASE_TYPES[CASE_TYPE_COUNT + TOKEN_CASE_COUNT][CaseType] = {
    {CASE_EVENT_NEW_YEAR, "M4A1", false},
    {CASE_EVENT_NEW_YEAR, "AK-47", false},
    {CASE_EVENT_NEW_YEAR, "Glock", false},
    {CASE_EVENT_NEW_YEAR, "Deagle", false},
    {CASE_EVENT_NEW_YEAR, "AWP", false},
    {CASE_EVENT_NEW_YEAR, "USP", false},
    {CASE_EVENT_NEW_YEAR, "Спецназ", true},
    {CASE_EVENT_NEW_YEAR, "Террорист", true},
    {CASE_EVENT_NEW_YEAR, "Снайпер", true},
    {CASE_EVENT_TOKENS, "Палитра", true},
    {CASE_EVENT_TOKENS, "Наследие", true}
};
new const CASE_ALPHABET[] = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUV";
new const CASE_BATCH_QUANTITIES[] = {1, 2, CASE_BATCH_MAX, CASE_PURCHASE_MAX};

// Fair odds: the win chance equals 1 / multiplier. Multipliers are stored as hundredths.
new const UPGRADE_MULTIPLIERS[UPGRADE_MULTIPLIER_COUNT] = {200, 500, 1000, 2500};
new const UPGRADE_WIN_WEIGHTS[UPGRADE_MULTIPLIER_COUNT] = {5000, 2000, 1000, 400};

new const PALETTE_NAMES[PALETTE_LEGACY_COUNT][] = {
    "Графит", "Олива", "Песок", "Кобальт", "Бирюза", "Фуксия",
    "Кармин", "Бордо", "Лайм", "Градиент", "Градиент", "Градиент", "Градиент"
};
enum _:PaletteRifleData
{
    PaletteRifleName[28],
    PaletteRifleFile[24]
};

new const PALETTE_RIFLES[PALETTE_RIFLE_COUNT][PaletteRifleData] = {
    {"Ледяной синий", "ak47_common_form"},
    {"Бирюза", "ak47_rare_form"},
    {"Бордо", "ak47_epic_form"},
    {"Градиент", "ak47_legendary_v4"},
    {"Олива", "m4a1_common_form"},
    {"Кобальт", "m4a1_rare_form"},
    {"Кармин", "m4a1_epic_form"},
    {"Градиент", "m4a1_legendary_v3"}
};
new const PALETTE_WEIGHTS[] = {7000, 2430, 500, 50, 20};

new const GIFT_CLASS[] = "incom_newyear_gift";
enum { GIFT_NORMAL, GIFT_RARE, GIFT_LEGENDARY };
new const GIFT_NAMES[][] = {"Подарок", "Редкий подарок", "Легендарный подарок"};
new const GIFT_MODELS[][] = {"models/incom/newyear/gift_a4.mdl", "models/incom/newyear/gift_rare_a4.mdl", "models/incom/newyear/gift_legendary_a4.mdl"};
new const GIFT_SPARKS[][] = {"sprites/incom/newyear/gift_spark.spr", "sprites/incom/newyear/gift_spark_rare.spr", "sprites/incom/newyear/gift_spark_legendary.spr"};
new const GIFT_CHIME[] = "incom/newyear/gift_wave.wav";
new const CASE_TICK[] = "incom/newyear/case_tick.wav";
new const SKIN_NAMES[CASE_WEAPON_BUTTERFLY + 1][CASE_RARITY_COUNT][] = {
    {"Хвойная гравировка", "Северная вязь", "Ледяная геометрия", "Изумрудный карнавал"},
    {"Медные шишки", "Морозная рябина", "Еловые огни", "Зимняя жар-птица"},
    {"Мятная звезда", "Карамельная трость", "Праздничные лампочки", "Парад конфетти"},
    {"Кобальтовый иней", "Пряничный городок", "Стеклянные игрушки", "Полуночная гирлянда"},
    {"Альпийский снег", "Подарки под ёлкой", "Северное сияние", "Ледяные куранты"},
    {"Остролист", "Сахарная глазурь", "Серебряные сосульки", "Изумрудная ёлка"},
    {"Морозная гравировка", "Карамельная бабочка", "Ледяные узоры", "Гирляндовый градиент"}
};
new const SKIN_EXTRA_NAMES[CASE_WEAPON_COUNT][GIFT_EXTRA_SKINS][] = {
    {"Еловая гравюра", "Морозные перья", "Бечёвка", "Северный свитер", "Мятный кристалл", "Медные колокола", "Ледяной дворец", "Бархатные розетки", "Изумрудный бант"},
    {"Меловой снег", "Медный бор", "Зимняя рябина", "Бумажные снежинки", "Серебряная хвоя", "Латунная гирлянда", "Лиловая мишура", "Алый фейерверк", "Медная шкатулка"},
    {"Мятные звёзды", "Бирюзовый иней", "Мятные леденцы", "Карамельные полосы", "Стеклянные звёзды", "Еловые фонарики", "Розовый серпантин", "Сахарные кристаллы", "Зимний фарфор"},
    {"Синий фарфор", "Звёздный календарь", "Имбирное печенье", "Пряничная улица", "Золотые подвески", "Бордовые веера", "Аметистовые шары", "Серебряный механизм", "Бой курантов"},
    {"Горная хвоя", "Ледяные контуры", "Снег над елями", "Алые коробки", "Полярная лента", "Кобальтовые сосульки", "Звёздное сияние", "Серебряная метель", "Новогодняя закалённая сталь"},
    {"Листья падуба", "Имбирная глазурь", "Снежный вечер", "Алые бубенцы", "Сахарные звёздочки", "Кобальтовые игрушки", "Изумрудный атлас", "Ленты в полночь", "Позолоченные игрушки"}
};
new const KNIFE_EXTRA_NAMES[][] = {
    "Ледяной штрих", "Морозный олень", "Аметистовый снег", "Парад щелкунчика",
    "Снежная сталь", "Зимняя хвоя", "Леденцовая лента", "Медная шишка",
    "Звёздный аметист", "Полярное стекло", "Зелёная аврора", "Механика праздника",
    "Ледяная пыль", "Хвойный венок", "Карамельный завиток", "Медный зимний лес",
    "Фиолетовый иней", "Бирюзовый витраж", "Полуночный экспресс", "Полярный лис",
    "Морозная сталь", "Заснеженная хвоя", "Карамельная спираль", "Медный остролист",
    "Ледяная мозаика", "Праздничные фонари", "Алый кардинал", "Аврора над елями"
};
new const KNIFE_NAMES[][] = {"Бабочка", "Skeleton", "Karambit", "Bayonet"};
new const KNIFE_FOLDERS[][] = {"butterfly", "skeleton", "karambit", "bayonet"};
new g_SkinNames[GIFT_COLLECTION_SIZE][72];
new g_CaseMotdUrl, g_CaseSceneSerial;
new bool:g_Revealing[MAX_PLAYERS + 1];
new bool:g_RevealFast[MAX_PLAYERS + 1];
new g_RevealStep[MAX_PLAYERS + 1];
new g_RevealCount[MAX_PLAYERS + 1];
new g_RevealReward[MAX_PLAYERS + 1][CASE_STOCK_MAX], g_RevealCredit[MAX_PLAYERS + 1][CASE_STOCK_MAX];
new g_RevealShown[MAX_PLAYERS + 1];
new g_RevealName[MAX_PLAYERS + 1][32];
new Float:g_RevealDeadline[MAX_PLAYERS + 1];
new const WEAPON_NAMES[][] = {"M4A1", "AK-47", "Glock", "Deagle", "AWP", "USP", "Ножи"};
new const RARITY_NAMES[][] = {"Обычный", "Редкий", "Эпический", "Легендарный"};

new g_Vault = INVALID_HANDLE;
new g_MineVault = INVALID_HANDLE;
new g_Enable, g_Interval, g_WaveMin, g_WaveMax, g_MinPlayers, g_ActiveMax, g_Lifetime;
new g_MineCooldown, g_MinePlantTime, g_MineRadius, g_MinePenalty;
new g_RewardMin, g_RewardMax, g_KillReward, g_KillCooldown, g_CasePrice, g_PalettePrice, g_HeritagePrice;
new g_DuplicateMultiplierKnife, g_DuplicateMultiplierLegendary, g_DuplicateMultiplierEpic, g_DuplicateMultiplierOther;
new g_RareChance, g_RareMultiplier, g_GiftCaseChance;
new Float:g_LastWave;
new Float:g_Points[MAX_GIFT_POINTS][3], g_PointCount;
new Float:g_AutoPoints[MAX_GIFT_POINTS][3], Float:g_AutoSeen[MAX_GIFT_POINTS];
new g_AutoNext;
new g_Gifts[MAX_GIFTS], g_GiftPoint[MAX_GIFTS], g_GiftSpark[sizeof GIFT_SPARKS];
new g_GiftKind[MAX_GIFTS];
new bool:g_GiftIsMine[MAX_GIFTS], bool:g_GiftMineOwnerArmed[MAX_GIFTS];
new g_GiftMineOwner[MAX_GIFTS];
new g_GiftMineScoreInfo;
new g_GiftMineAuth[MAX_GIFTS][40], g_GiftMineName[MAX_GIFTS][MAX_NAME_LENGTH];
new g_MineState[MAX_PLAYERS + 1], g_MineKind[MAX_PLAYERS + 1], g_MinePoint[MAX_PLAYERS + 1];
new g_MineStartHealth[MAX_PLAYERS + 1], g_MineStartArmor[MAX_PLAYERS + 1], g_MineStartTeam[MAX_PLAYERS + 1];
new Float:g_MineOrigin[MAX_PLAYERS + 1][3], Float:g_MineOfferExpires[MAX_PLAYERS + 1];
new Float:g_MinePlantStart[MAX_PLAYERS + 1];
new g_LegendaryChance, g_LegendaryMultiplier;
new Float:g_GiftExpires[MAX_GIFTS];
new g_PointFile[160];
new const SKIN_FOLDERS[][] = {"m4a1", "ak47", "glock18", "deagle", "awp", "usp", "butterfly"};
new const SKIN_TIERS[][] = {"common", "rare", "epic", "legendary"};
new const SKIN_WEAPONS[] = {CSW_M4A1, CSW_AK47, CSW_GLOCK18, CSW_DEAGLE, CSW_AWP, CSW_USP, CSW_KNIFE};
new g_View[GIFT_COLLECTION_SIZE][96], g_Player[GIFT_COLLECTION_SIZE][96];
new bool:g_ModelsAvailable[GIFT_COLLECTION_SIZE];
new g_LastModelIndex, g_BrushModelForward;
new HookChain:g_ModelPrecacheHook;
new g_Selected[MAX_PLAYERS + 1][CASE_WEAPON_BUTTERFLY + 1];
new bool:g_SelectionLoaded[MAX_PLAYERS + 1];
new g_LastSkinWeapon[MAX_PLAYERS + 1];
new g_OldView[MAX_PLAYERS + 1][128], g_OldPlayer[MAX_PLAYERS + 1][128];
new g_InventoryAction[MAX_PLAYERS + 1], g_InventoryWeapon[MAX_PLAYERS + 1];
new g_InventoryPage[MAX_PLAYERS + 1][INVENTORY_ACTION_COUNT][sizeof SKIN_WEAPONS];
new g_InventoryView[MAX_PLAYERS + 1], g_InventoryTargetPage[MAX_PLAYERS + 1];
new bool:g_InventoryPreview[MAX_PLAYERS + 1];
new g_InventorySkin[MAX_PLAYERS + 1], g_InventoryTarget[MAX_PLAYERS + 1], g_InventoryQuote[MAX_PLAYERS + 1];
new Float:g_LastKill[MAX_PLAYERS + 1][MAX_PLAYERS + 1];
new g_UpgradeCurrency[MAX_PLAYERS + 1], g_UpgradeWeapon[MAX_PLAYERS + 1], g_UpgradeSkin[MAX_PLAYERS + 1];
new g_UpgradeMultiplier[MAX_PLAYERS + 1], g_UpgradeStake[MAX_PLAYERS + 1], g_UpgradeWin[MAX_PLAYERS + 1];
new g_UpgradeResult[MAX_PLAYERS + 1], g_UpgradeStep[MAX_PLAYERS + 1], g_UpgradeBalance[MAX_PLAYERS + 1];
new g_UpgradeSector[MAX_PLAYERS + 1], g_UpgradeTargetDeg[MAX_PLAYERS + 1], g_UpgradeTotalDeg[MAX_PLAYERS + 1];
new bool:g_Upgrading[MAX_PLAYERS + 1];
new Float:g_UpgradeDeadline[MAX_PLAYERS + 1];
new g_ExchangeRate;
// Where the exchange menu was opened from, to restore context on «Назад».
#define CONVERT_FROM_SKINS 0
#define CONVERT_FROM_CASES 1
new g_ConvertFrom[MAX_PLAYERS + 1];

public plugin_precache()
{
    PrecacheGiftEffects();
    for (new kind; kind < sizeof GIFT_MODELS; kind++)
    {
        g_LastModelIndex = max(g_LastModelIndex, precache_model(GIFT_MODELS[kind]));
        g_GiftSpark[kind] = precache_model(GIFT_SPARKS[kind]);
        g_LastModelIndex = max(g_LastModelIndex, g_GiftSpark[kind]);
    }
    g_GiftShowBeam = precache_model("sprites/laserbeam.spr");
    g_ModelPrecacheHook = RegisterHookChain(RH_PF_precache_model_I, "TrackModelPrecache", true);
    g_BrushModelForward = register_forward(FM_KeyValue, "TrackBrushModel", true);
    precache_sound(GIFT_CHIME);
    precache_sound(CASE_TICK);
    precache_sound(MINE_EXPLOSION_SOUND);
    for (new weapon = 0; weapon < sizeof SKIN_WEAPONS; weapon++)
    {
        new filename[12];
        copy(filename, charsmax(filename), weapon == CASE_WEAPON_BUTTERFLY ? "knife" : SKIN_FOLDERS[weapon]);
        for (new variant = 0; variant < GiftVariantCount(weapon); variant++)
        {
            new index = GiftVariantIndex(weapon, variant);
            new rarity = GiftSkinRarity(index);
            new suffix[8];
            if (weapon == CASE_WEAPON_BUTTERFLY && variant >= CASE_RARITY_COUNT)
            {
                formatex(g_View[index], charsmax(g_View[]), "models/incom/newyear/%s/%s/v_knife_k%02d%s.mdl",
                         KNIFE_FOLDERS[variant / 8], SKIN_TIERS[rarity], variant,
                         KnifeModelSuffix(variant, rarity));
                copy(g_SkinNames[index], charsmax(g_SkinNames[]), KNIFE_EXTRA_NAMES[variant - CASE_RARITY_COUNT]);
                if (CollectionSkinRetired(index))
                {
                    g_View[index][0] = 0;
                    continue;
                }
                SetKnifePlayerModelPath(index);
                continue;
            }
            if (variant < CASE_RARITY_COUNT)
            {
                if (rarity == CASE_RARITY_LEGENDARY && (weapon == CASE_WEAPON_DEAGLE || weapon == CASE_WEAPON_BUTTERFLY))
                    copy(suffix, charsmax(suffix), weapon == CASE_WEAPON_BUTTERFLY ? "r15a4" : "r14s7");
                else
                    copy(suffix, charsmax(suffix), weapon == CASE_WEAPON_BUTTERFLY ? "r11a4" : "r13");
                copy(g_SkinNames[index], charsmax(g_SkinNames[]), SKIN_NAMES[weapon][variant]);
            }
            else
            {
                new bool:reworked = rarity == CASE_RARITY_LEGENDARY
                    && (weapon == CASE_WEAPON_AK47 || weapon == CASE_WEAPON_GLOCK || weapon == CASE_WEAPON_AWP);
                formatex(suffix, charsmax(suffix), "n%02d%s", variant - CASE_RARITY_COUNT + 1, reworked ? (weapon == CASE_WEAPON_AK47 ? "h" : "g") : "f");
                copy(g_SkinNames[index], charsmax(g_SkinNames[]), SKIN_EXTRA_NAMES[weapon][variant - CASE_RARITY_COUNT]);
            }
            if (CollectionSkinRetired(index))
                continue;
            if (weapon == CASE_WEAPON_M4A1 || weapon == CASE_WEAPON_AK47 || weapon == CASE_WEAPON_GLOCK)
                add(suffix, charsmax(suffix), weapon == CASE_WEAPON_M4A1 && variant == CASE_RARITY_LEGENDARY ? "s7" : "s5");
            formatex(g_View[index], charsmax(g_View[]), "models/incom/newyear/%s/%s/v_%s_%s.mdl",
                     SKIN_FOLDERS[weapon], SKIN_TIERS[rarity], filename, suffix);
            if (weapon == CASE_WEAPON_AWP && rarity == CASE_RARITY_LEGENDARY)
                replace(g_View[index], charsmax(g_View[]), ".mdl", "s2.mdl");
            if (weapon == CASE_WEAPON_AWP)
                replace(g_View[index], charsmax(g_View[]), ".mdl", rarity == CASE_RARITY_LEGENDARY ? "b2.mdl" : "b1.mdl");
            if (weapon == CASE_WEAPON_BUTTERFLY)
                SetKnifePlayerModelPath(index);
            else
            {
                formatex(g_Player[index], charsmax(g_Player[]), "models/incom/newyear/%s/%s/p_%s_%sp%s.mdl",
                         SKIN_FOLDERS[weapon], SKIN_TIERS[rarity], filename, suffix, weapon == CASE_WEAPON_AWP ? "2" : "");
                if (weapon == CASE_WEAPON_AWP && rarity == CASE_RARITY_LEGENDARY)
                    replace(g_Player[index], charsmax(g_Player[]), ".mdl", "s2.mdl");
                if (weapon == CASE_WEAPON_AWP)
                    replace(g_Player[index], charsmax(g_Player[]), ".mdl", rarity == CASE_RARITY_LEGENDARY ? "b2.mdl" : "b1.mdl");
            }
        }
    }
    for (new slot; slot < PALETTE_LEGACY_COUNT; slot++)
    {
        new index = GIFT_WINTER_SKINS + slot;
        copy(g_SkinNames[index], charsmax(g_SkinNames[]), PALETTE_NAMES[slot]);
        if (CollectionSkinRetired(index))
            continue;
        new revision[3];
        copy(revision, charsmax(revision), slot < 9 ? (slot == 5 ? "s3" : "s2") : (slot == 9 ? "gb" : "g8"));
        if (slot == 7)
            copy(revision, charsmax(revision), "s4");
        formatex(g_View[index], charsmax(g_View[]), "models/incom/palette/v_palette_%d%s.mdl", slot, revision);
        formatex(g_Player[index], charsmax(g_Player[]), "models/incom/palette/p_palette_%d%s.mdl", slot, revision);
        if (slot < 9)
            replace(g_Player[index], charsmax(g_Player[]), "s2.mdl", "s3.mdl");
        if (slot == 12)
            replace(g_Player[index], charsmax(g_Player[]), "g8.mdl", "g9.mdl");
        if (slot <= 9)
        {
            replace(g_View[index], charsmax(g_View[]), ".mdl", "b1.mdl");
            replace(g_Player[index], charsmax(g_Player[]), ".mdl", "b1.mdl");
        }
    }
    for (new slot; slot < sizeof PALETTE_RIFLES; slot++)
    {
        new index = PALETTE_RIFLE_FIRST + slot;
        copy(g_SkinNames[index], charsmax(g_SkinNames[]), PALETTE_RIFLES[slot][PaletteRifleName]);
        formatex(g_View[index], charsmax(g_View[]), "models/incom/palette/v_palette_%s.mdl", PALETTE_RIFLES[slot][PaletteRifleFile]);
        formatex(g_Player[index], charsmax(g_Player[]), "models/incom/palette/p_palette_%s.mdl", PALETTE_RIFLES[slot][PaletteRifleFile]);
    }
    for (new slot; slot < sizeof HERITAGE_SKINS; slot++)
    {
        new index = HERITAGE_FIRST_SKIN + slot;
        if (CollectionSkinRetired(index))
            continue;
        copy(g_SkinNames[index], charsmax(g_SkinNames[]), HERITAGE_SKINS[slot][HeritageName]);
        formatex(g_View[index], charsmax(g_View[]), "models/incom/heritage/v_%s.mdl", HERITAGE_SKINS[slot][HeritageFile]);
        formatex(g_Player[index], charsmax(g_Player[]), "models/incom/heritage/p_%s.mdl", HERITAGE_SKINS[slot][HeritageFile]);
    }
}

public TrackModelPrecache(const model[])
{
    g_LastModelIndex = max(g_LastModelIndex, GetHookChainReturn(ATYPE_INTEGER));
}

public TrackBrushModel(entity, buffer)
{
    new key[8], model[16];
    get_kvd(buffer, KV_KeyName, key, charsmax(key));
    if (equal(key, "model"))
    {
        get_kvd(buffer, KV_Value, model, charsmax(model));
        if (model[0] == '*')
            g_LastModelIndex = max(g_LastModelIndex, engfunc(EngFunc_ModelIndex, model));
    }
}

LoadCollectionModels()
{
    // ServerActivate has spawned the BSP entities, and the engine is still accepting models.
    DisableHookChain(g_ModelPrecacheHook);
    unregister_forward(FM_KeyValue, g_BrushModelForward, true);
    new indexLimit = g_LastModelIndex, loaded, eligible;
    for (new rarity = CASE_RARITY_LEGENDARY; rarity >= CASE_RARITY_COMMON; rarity--)
        for (new skin; skin < GIFT_COLLECTION_SIZE; skin++)
        {
            if (!g_View[skin][0] || GiftSkinRarity(skin) != rarity)
                continue;
            eligible++;
            if (indexLimit + 2 > COLLECTION_MODEL_LAST_INDEX)
                continue;
            if (!file_exists(g_View[skin], true) || !file_exists(g_Player[skin], true))
            {
                log_amx("Missing collection models for skin %d: %s / %s", skin, g_View[skin], g_Player[skin]);
                continue;
            }
            new viewIndex = engfunc(EngFunc_PrecacheModel, g_View[skin]);
            new playerIndex = engfunc(EngFunc_PrecacheModel, g_Player[skin]);
            indexLimit = max(indexLimit, max(viewIndex, playerIndex));
            g_ModelsAvailable[skin] = true;
            loaded++;
        }
    server_print("[Cases] Loaded %d/%d skin pairs (model index %d).", loaded, eligible, indexLimit);
}

KnifeModelSuffix(variant, rarity)
{
    new suffix[5];
    if (variant >= GIFT_LEGACY_KNIFE_VARIANTS)
        copy(suffix, charsmax(suffix), "q");
    else if (variant == 23)
        copy(suffix, charsmax(suffix), "bk");
    else if (variant == 22)
        copy(suffix, charsmax(suffix), "bf");
    else if (rarity == CASE_RARITY_LEGENDARY)
        copy(suffix, charsmax(suffix), "b");
    if (variant < 8 || variant >= 16)
        add(suffix, charsmax(suffix), "a4");
    return suffix;
}

SetKnifePlayerModelPath(index)
{
    copy(g_Player[index], charsmax(g_Player[]), g_View[index]);
    new filename = strlen(g_Player[index]) - 1;
    while (filename > 0 && g_Player[index][filename - 1] != '/')
        filename--;
    g_Player[index][filename] = 'p';
    new variant = GiftSkinVariant(index);
    new revision[8] = "h10.mdl";
    if (variant < 8)
        copy(revision, charsmax(revision), "h5.mdl");
    else if (variant >= GIFT_LEGACY_KNIFE_VARIANTS)
        copy(revision, charsmax(revision), "h2.mdl");
    else if (variant >= 16)
        copy(revision, charsmax(revision), "h9.mdl");
    replace(g_Player[index], charsmax(g_Player[]), ".mdl", revision);
    new family = variant / 8;
    if (family == 0 || family == 2)
    {
        copy(revision, charsmax(revision), variant == 3 ? "s3.mdl" : "s1.mdl");
        replace(g_View[index], charsmax(g_View[]), ".mdl", revision);
        replace(g_Player[index], charsmax(g_Player[]), ".mdl", revision);
    }
}

public plugin_natives()
{
    register_library("incom_newyear_gifts");
    set_native_filter("FilterGiftHudVoteNatives");
    register_native("incom_newyear_snowflakes_credit", "NativeCreditSnowflakes");
    register_native("incom_newyear_snowflakes_admin_adjust", "NativeAdminAdjustSnowflakes");
    register_native("incom_newyear_gift_case_credit", "NativeNewYearGiftCaseCredit");
    register_native("incom_newyear_gift_effect_random", "NativeNewYearGiftEffectRandom");
    register_native("incom_inventory_prices", "NativeInventoryPrices");
    register_native("incom_inventory_value", "NativeInventoryValue");
}

public FilterGiftHudVoteNatives(const name[], index, trap)
{
    if (!trap && (equal(name, "is_vote_started") || equal(name, "incom_teamdm_shooting_vote_active")
        || equal(name, "incom_teamdm_ffa_mode") || equal(name, "incom_teamdm_record_mine_blast")
        || equal(name, "incom_teamdm_match_mode") || equal(name, "aes_get_player_bonus")
        || equal(name, "aes_set_player_bonus")))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public plugin_init()
{
    InitQuests();
    InitGiftEffects();
    register_plugin("INCOM New Year Gifts", "1.2", "INCOMSYSTEM");
    g_Enable = register_cvar("incom_newyear_gifts_enabled", "1");
    g_Interval = register_cvar("incom_newyear_gifts_interval", "60");
    g_MinPlayers = register_cvar("incom_newyear_gifts_min_players", "4");
    g_WaveMin = register_cvar("incom_newyear_gifts_wave_min", "2");
    g_WaveMax = register_cvar("incom_newyear_gifts_wave_max", "5");
    g_ActiveMax = register_cvar("incom_newyear_gifts_active_max", "5");
    g_Lifetime = register_cvar("incom_newyear_gifts_lifetime", "55");
    g_MineCooldown = register_cvar("incom_newyear_gifts_mine_cooldown", "5");
    g_MinePlantTime = register_cvar("incom_newyear_gifts_mine_plant_time", "3");
    g_MineRadius = register_cvar("incom_newyear_gifts_mine_radius", "40");
    g_MinePenalty = register_cvar("incom_newyear_gifts_mine_penalty", "30");
    g_RewardMin = register_cvar("incom_newyear_gifts_reward_min", "15");
    g_RewardMax = register_cvar("incom_newyear_gifts_reward_max", "21");
    g_RareChance = register_cvar("incom_newyear_gifts_rare_chance", "10");
    g_RareMultiplier = register_cvar("incom_newyear_gifts_rare_multiplier", "2.0");
    g_GiftCaseChance = register_cvar("incom_newyear_gifts_case_chance", "5");
    g_LegendaryChance = register_cvar("incom_newyear_gifts_legendary_chance", "1");
    g_LegendaryMultiplier = register_cvar("incom_newyear_gifts_legendary_multiplier", "10.0");
    g_KillReward = register_cvar("incom_newyear_gifts_kill_reward", "2");
    g_KillCooldown = register_cvar("incom_newyear_gifts_kill_cooldown", "20");
    g_DuplicateMultiplierKnife = register_cvar("incom_case_duplicate_multiplier_knife", "0.20");
    g_DuplicateMultiplierLegendary = register_cvar("incom_case_duplicate_multiplier_legendary_weapon", "6.0");
    g_DuplicateMultiplierEpic = register_cvar("incom_case_duplicate_multiplier_epic", "2.5");
    g_DuplicateMultiplierOther = register_cvar("incom_case_duplicate_multiplier_other", "0.65");
    g_PalettePrice = register_cvar("incom_palette_case_price", "60");
    g_HeritagePrice = register_cvar("incom_heritage_case_price", "100");
    g_CasePrice = register_cvar("incom_newyear_gifts_case_price", "90");
    g_CaseMotdUrl = register_cvar("incom_newyear_gifts_case_motd_url", "");
    g_ExchangeRate = register_cvar("incom_exchange_snowflakes", "2.0");

    register_touch(GIFT_CLASS, "player", "GiftTouch");
    register_forward(FM_AddToFullPack, "GiftMineFullPackPost", true);
    g_GiftMineScoreInfo = get_user_msgid("ScoreInfo");
    register_think(GIFT_CLASS, "GiftExpire");
    // Loaded after the ordinary skin plugins, so an equipped seasonal skin takes precedence.
    register_event("CurWeapon", "ApplyCurrentSkin", "be", "1=1");
    register_event("DeathMsg", "OnDeath", "a", "1>0");
    register_clcmd("say /case", "OpenCaseMenu");
    register_clcmd("say_team /case", "OpenCaseMenu");
    register_clcmd("say /snowflakes", "ShowBalance");
    register_clcmd("say /skins", "ShowCollection");
    register_clcmd("say_team /skins", "ShowCollection");
    register_clcmd("say /skins-inventory", "ShowSkinInventory");
    register_clcmd("say_team /skins-inventory", "ShowSkinInventory");
    register_clcmd("say /convert", "CmdConvert");
    register_clcmd("say_team /convert", "CmdConvert");
    register_concmd("amx_gift_add", "AddPoint", ADMIN_CFG, "- add a gift point at your feet");
    register_concmd("amx_gift_remove", "RemovePoint", ADMIN_CFG, "- remove the nearest gift point");
    register_concmd("amx_gift_show", "ToggleGiftShow", ADMIN_CFG, "- show/hide gift points");
    register_concmd("amx_gift_wave", "ForceWave", ADMIN_CFG, "- spawn a gift wave now");

    g_Vault = nvault_open("incom_newyear_gifts");
    if (g_Vault == INVALID_HANDLE)
        set_fail_state("Unable to open the snowflake wallet");
    g_MineVault = nvault_open("incom_newyear_gift_mines");
    if (g_MineVault == INVALID_HANDLE)
        set_fail_state("Unable to open the gift mine cooldown vault");
}

public plugin_cfg()
{
    LoadCollectionModels();
    new configs[96], map[48];
    get_configsdir(configs, charsmax(configs));
    get_mapname(map, charsmax(map));
    server_cmd("exec ^"%s/incom_newyear_gifts.cfg^"", configs);
    server_cmd("exec ^"%s/incom_palette.cfg^"", configs);
    server_cmd("exec ^"%s/incom_heritage.cfg^"", configs);
    server_exec();

    formatex(g_PointFile, charsmax(g_PointFile), "%s/incom_gift_points", configs);
    if (!dir_exists(g_PointFile))
        mkdir(g_PointFile);
    format(g_PointFile, charsmax(g_PointFile), "%s/%s.ini", g_PointFile, map);
    LoadPoints();
    server_print("[New Year] %d gift points loaded for %s", g_PointCount, map);
    g_LastWave = get_gametime();
    set_task(1.0, "CheckWaves", .flags = "b");
    set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
    if (g_MineVault != INVALID_HANDLE)
        nvault_close(g_MineVault);
}

// Компакция nvault: close сбрасывает буферизованный журнал на диск в .vault.
// Резкое закрытие консоли (крестик / Ctrl+C) убивает процесс без flush —
// без периодической компакции терялись бы покупки за последние минуты.
bool:SyncSnowflakeVault()
{
    if (g_Vault == INVALID_HANDLE)
        return false;
    nvault_close(g_Vault);
    g_Vault = nvault_open("incom_newyear_gifts");
    if (g_Vault == INVALID_HANDLE)
    {
        set_fail_state("Unable to reopen the snowflake wallet");
        return false;
    }
    return true;
}

public VaultSync()
{
    SyncSnowflakeVault();
    if (g_MineVault != INVALID_HANDLE)
    {
        nvault_close(g_MineVault);
        g_MineVault = nvault_open("incom_newyear_gift_mines");
    }
}

LoadPoints()
{
    new file = fopen(g_PointFile, "rt");
    if (!file)
        return;

    new line[128], x[24], y[24], z[24];
    while (g_PointCount < MAX_GIFT_POINTS && fgets(file, line, charsmax(line)))
    {
        trim(line);
        if (!line[0] || line[0] == ';' || parse(line, x, charsmax(x), y, charsmax(y), z, charsmax(z)) != 3)
            continue;
        new Float:position[3];
        position[0] = str_to_float(x);
        position[1] = str_to_float(y);
        position[2] = str_to_float(z);
        if (NearPoint(position, MIN_POINT_DISTANCE) < 0)
            CopyPoint(g_Points[g_PointCount++], position);
    }
    fclose(file);
}

bool:SavePoints()
{
    new temporary[172], backup[172];
    formatex(temporary, charsmax(temporary), "%s.tmp", g_PointFile);
    formatex(backup, charsmax(backup), "%s.bak", g_PointFile);
    new file = fopen(temporary, "wt");
    if (!file)
        return false;
    for (new i = 0; i < g_PointCount; i++)
        fprintf(file, "%.2f %.2f %.2f^n", g_Points[i][0], g_Points[i][1], g_Points[i][2]);
    fclose(file);

    new bool:hadFile = file_exists(g_PointFile) != 0;
    if (hadFile && !rename_file(g_PointFile, backup, 1))
    {
        delete_file(temporary);
        return false;
    }
    if (rename_file(temporary, g_PointFile, 1))
    {
        if (hadFile)
            delete_file(backup);
        return true;
    }
    if (hadFile && !rename_file(backup, g_PointFile, 1))
        log_amx("Gift point backup could not be restored: %s", backup);
    delete_file(temporary);
    return false;
}

CopyPoint(Float:destination[3], const Float:source[3])
{
    for (new axis = 0; axis < 3; axis++)
        destination[axis] = source[axis];
}

NearPoint(const Float:position[3], Float:distance)
{
    new nearest = -1;
    for (new i = 0; i < g_PointCount; i++)
    {
        new Float:gap = get_distance_f(position, g_Points[i]);
        if (gap < distance)
        {
            distance = gap;
            nearest = i;
        }
    }
    return nearest;
}

bool:FindFloor(const Float:point[3], Float:result[3], bool:staticFloor = false)
{
    new Float:start[3], Float:finish[3], Float:fraction, Float:normal[3];
    CopyPoint(start, point);
    CopyPoint(finish, point);
    start[2] += 16.0;
    finish[2] -= 96.0;
    new trace = create_tr2();
    engfunc(EngFunc_TraceLine, start, finish, IGNORE_MONSTERS, 0, trace);
    get_tr2(trace, TR_flFraction, fraction);
    get_tr2(trace, TR_vecPlaneNormal, normal);
    get_tr2(trace, TR_vecEndPos, result);
    new bool:valid = fraction < 1.0 && !get_tr2(trace, TR_StartSolid) && normal[2] >= 0.65;
    new hit = get_tr2(trace, TR_pHit);
    if (valid && staticFloor && hit > 0)
    {
        new classname[32];
        pev(hit, pev_classname, classname, charsmax(classname));
        valid = equal(classname, "func_wall") != 0;
    }
    free_tr2(trace);
    result[2] += 1.0;
    if (!valid || engfunc(EngFunc_PointContents, result) != CONTENTS_EMPTY)
        return false;

    for (new x = -13; x <= 13; x += 26)
        for (new y = -13; y <= 13; y += 26)
            for (new z = 3; z <= 27; z += 24)
            {
                new Float:corner[3];
                corner[0] = result[0] + float(x);
                corner[1] = result[1] + float(y);
                corner[2] = result[2] + float(z);
                if (engfunc(EngFunc_PointContents, corner) != CONTENTS_EMPTY)
                    return false;
            }
    return true;
}

public AddPoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1) || !id || !is_user_alive(id))
        return PLUGIN_HANDLED;

    new Float:origin[3], Float:floor[3];
    pev(id, pev_origin, origin);
    if (g_PointCount == MAX_GIFT_POINTS || !FindFloor(origin, floor) || NearPoint(floor, MIN_POINT_DISTANCE) >= 0)
    {
        console_print(id, "[New Year] Invalid floor, point too close, or point limit reached.");
        return PLUGIN_HANDLED;
    }

    CopyPoint(g_Points[g_PointCount++], floor);
    if (!SavePoints())
    {
        g_PointCount--;
        console_print(id, "[New Year] Could not save the gift point.");
        return PLUGIN_HANDLED;
    }
    console_print(id, "[New Year] Gift point saved. Points on this map: %d.", g_PointCount);
    return PLUGIN_HANDLED;
}

public RemovePoint(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1) || !id || !is_user_alive(id))
        return PLUGIN_HANDLED;

    new Float:position[3], Float:removed[3];
    pev(id, pev_origin, position);
    new point = NearPoint(position, 120.0);
    if (point < 0)
    {
        console_print(id, "[New Year] No gift point within 120 units.");
        return PLUGIN_HANDLED;
    }

    CopyPoint(removed, g_Points[point]);
    new last = --g_PointCount;
    CopyPoint(g_Points[point], g_Points[last]);
    if (!SavePoints())
    {
        CopyPoint(g_Points[last], g_Points[point]);
        CopyPoint(g_Points[point], removed);
        g_PointCount++;
        console_print(id, "[New Year] Could not save the updated gift points.");
        return PLUGIN_HANDLED;
    }
    for (new i = 0; i < MAX_GIFTS; i++)
    {
        if (!g_Gifts[i])
            continue;
        if (g_GiftPoint[i] == point)
            RemoveGift(i);
        else if (g_GiftPoint[i] == last)
            g_GiftPoint[i] = point;
    }
    for (new player = 1; player <= MaxClients; player++)
    {
        if (g_MineState[player] == MINE_PLANT_NONE)
            continue;
        if (g_MinePoint[player] == point)
            CancelMinePlant(player);
        else if (g_MinePoint[player] == last)
            g_MinePoint[player] = point;
    }
    console_print(id, "[New Year] Gift point removed. Points on this map: %d.", g_PointCount);
    return PLUGIN_HANDLED;
}

public ToggleGiftShow(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1))
        return PLUGIN_HANDLED;

    if (g_GiftShowAdmin)
    {
        StopGiftShow();
        if (id)
            console_print(id, "[New Year] Gift point display hidden.");
        return PLUGIN_HANDLED;
    }
    if (!id || !is_user_connected(id))
    {
        console_print(id, "[New Year] The display is drawn for one in-game admin.");
        return PLUGIN_HANDLED;
    }
    if (!g_PointCount)
    {
        console_print(id, "[New Year] This map has no gift points yet.");
        return PLUGIN_HANDLED;
    }

    g_GiftShowAdmin = id;
    BuildGiftShowRings();
    set_task(0.25, "DrawGiftShowRings", TASK_GIFT_SHOW, .flags = "b");
    console_print(id, "[New Year] Display enabled for %d point(s). Touching rings mark the minimum spacing (%.0f units).",
        g_PointCount, MIN_POINT_DISTANCE);
    return PLUGIN_HANDLED;
}

StopGiftShow()
{
    remove_task(TASK_GIFT_SHOW);
    g_GiftShowAdmin = 0;
    g_GiftShowCursor = 0;
}

// Ring endpoints are traced down to the floor so the circles follow the ground.
BuildGiftShowRings()
{
    g_GiftShowCount = g_PointCount;
    new trace = create_tr2();
    for (new i; i < g_GiftShowCount; i++)
        for (new j; j < GIFT_SHOW_SEGMENTS; j++)
        {
            new Float:angle = 360.0 * float(j) / float(GIFT_SHOW_SEGMENTS);
            new Float:end[3], Float:floor[3], Float:fraction;
            end[0] = g_Points[i][0] + GIFT_SHOW_RING_RADIUS * floatcos(angle, degrees);
            end[1] = g_Points[i][1] + GIFT_SHOW_RING_RADIUS * floatsin(angle, degrees);
            end[2] = g_Points[i][2] + 16.0;
            floor[0] = end[0];
            floor[1] = end[1];
            floor[2] = g_Points[i][2] - 96.0;
            engfunc(EngFunc_TraceLine, end, floor, IGNORE_MONSTERS, 0, trace);
            get_tr2(trace, TR_flFraction, fraction);
            if (fraction < 1.0 && !get_tr2(trace, TR_StartSolid))
            {
                get_tr2(trace, TR_vecEndPos, g_GiftShowRings[i][j]);
                g_GiftShowRings[i][j][2] += 2.0;
            }
            else
            {
                g_GiftShowRings[i][j] = end;
                g_GiftShowRings[i][j][2] = g_Points[i][2] + 2.0;
            }
        }
    free_tr2(trace);
}

public DrawGiftShowRings()
{
    if (!g_GiftShowAdmin || !is_user_connected(g_GiftShowAdmin))
    {
        StopGiftShow();
        return;
    }
    if (!g_PointCount)
    {
        StopGiftShow();
        return;
    }
    // Rebuild when points were added or removed while the display is open.
    if (g_GiftShowCount != g_PointCount)
        BuildGiftShowRings();

    // A couple of points per tick, rotating: many points would flood the
    // admin's datagram (SZ_GetSpace overflow) if drawn all at once.
    new drawn;
    for (new n; n < GIFT_SHOW_POINTS_PER_TICK && drawn < g_GiftShowCount; n++)
    {
        new i = (g_GiftShowCursor + n) % g_GiftShowCount;
        // Capture-zone style, orange to differ from spawn point rings.
        for (new j; j < GIFT_SHOW_SEGMENTS; j++)
        {
            new next = (j + 1) % GIFT_SHOW_SEGMENTS;
            DrawGiftShowBeam(g_GiftShowRings[i][j], g_GiftShowRings[i][next], 0.0, 0.0, GIFT_SHOW_COLOR);
            DrawGiftShowBeam(g_GiftShowRings[i][j], g_GiftShowRings[i][next], GIFT_SHOW_HEIGHT, GIFT_SHOW_HEIGHT, GIFT_SHOW_COLOR);
            if (j % 3 == 0)
                DrawGiftShowBeam(g_GiftShowRings[i][j], g_GiftShowRings[i][j], 0.0, GIFT_SHOW_HEIGHT, GIFT_SHOW_COLOR);
        }
        // A short post marks the exact gift spot inside the ring.
        new Float:top[3];
        top = g_GiftShowRings[i][0];
        top[2] += 40.0;
        DrawGiftShowBeam(g_GiftShowRings[i][0], top, 0.0, 0.0, GIFT_POST_COLOR);
        drawn++;
    }
    g_GiftShowCursor = (g_GiftShowCursor + GIFT_SHOW_POINTS_PER_TICK) % g_GiftShowCount;
}

DrawGiftShowBeam(const Float:start[3], const Float:end[3], Float:startHeight, Float:endHeight, const color[])
{
    message_begin(MSG_ONE_UNRELIABLE, SVC_TEMPENTITY, _, g_GiftShowAdmin);
    write_byte(TE_BEAMPOINTS);
    engfunc(EngFunc_WriteCoord, start[0]);
    engfunc(EngFunc_WriteCoord, start[1]);
    engfunc(EngFunc_WriteCoord, start[2] + startHeight);
    engfunc(EngFunc_WriteCoord, end[0]);
    engfunc(EngFunc_WriteCoord, end[1]);
    engfunc(EngFunc_WriteCoord, end[2] + endHeight);
    write_short(g_GiftShowBeam);
    write_byte(0);
    write_byte(0);
    write_byte(GIFT_SHOW_BEAM_LIFE);
    write_byte(GIFT_SHOW_BEAM_WIDTH);
    write_byte(0);
    write_byte(color[0]);
    write_byte(color[1]);
    write_byte(color[2]);
    write_byte(220);
    write_byte(0);
    message_end();
}

// Automatic points come from routes players have actually walked this map.
SampleGiftRoutes(Float:now)
{
    new players[MAX_PLAYERS], count;
    get_players(players, count, "ach");
    for (new i = 0; i < count; i++)
    {
        new id = players[i], Float:origin[3], Float:floor[3];
        if (!(pev(id, pev_flags) & FL_ONGROUND) || pev(id, pev_movetype) != MOVETYPE_WALK)
            continue;
        pev(id, pev_origin, origin);
        if (!FindFloor(origin, floor, true) || origin[2] - floor[2] > 40.0
            || NearPoint(floor, MIN_POINT_DISTANCE) >= 0)
            continue;

        new nearby = -1;
        for (new point = 0; point < MAX_GIFT_POINTS; point++)
        {
            if (g_AutoSeen[point] && get_distance_f(floor, g_AutoPoints[point]) < AUTO_POINT_SPACING)
            {
                nearby = point;
                break;
            }
        }
        if (nearby >= 0)
        {
            g_AutoSeen[nearby] = now;
            continue;
        }
        // Active gifts retain their point ID until picked up or expired.
        for (new attempt = 0; attempt < MAX_GIFT_POINTS; attempt++)
        {
            new point = g_AutoNext;
            g_AutoNext = (g_AutoNext + 1) % MAX_GIFT_POINTS;
            new bool:occupied;
            for (new slot = 0; slot < MAX_GIFTS; slot++)
            {
                if (g_Gifts[slot] && g_GiftPoint[slot] == MAX_GIFT_POINTS + point)
                {
                    occupied = true;
                    break;
                }
            }
            if (occupied)
                continue;
            CopyPoint(g_AutoPoints[point], floor);
            g_AutoSeen[point] = now;
            break;
        }
    }
}

public CheckWaves()
{
    new Float:now = get_gametime();
    if (!get_pcvar_num(g_Enable))
    {
        g_LastWave = now;
        for (new id = 1; id <= MaxClients; id++)
            CancelMinePlant(id);
        for (new i = 0; i < MAX_GIFTS; i++)
            RemoveGift(i);
        return;
    }
    SampleGiftRoutes(now);
    if (now - g_LastWave >= float(max(1, get_pcvar_num(g_Interval))))
    {
        g_LastWave = now;
        SpawnWave();
    }
}

public ForceWave(id, flags, command)
{
    if (!cmd_access(id, flags, command, 1))
        return PLUGIN_HANDLED;
    new count = get_pcvar_num(g_Enable) ? SpawnWave() : 0;
    if (count)
        g_LastWave = get_gametime();
    console_print(id, "[New Year] Gift wave spawned %d (configured points: %d).", count, g_PointCount);
    return PLUGIN_HANDLED;
}

SpawnWave()
{
    new minimum = clamp(get_pcvar_num(g_MinPlayers), 0, MaxClients);
    if (minimum)
    {
        new players[MAX_PLAYERS], count, playing;
        get_players(players, count, "ch");
        for (new i = 0; i < count; i++)
        {
            new CsTeams:team = cs_get_user_team(players[i]);
            if (team == CS_TEAM_T || team == CS_TEAM_CT)
                playing++;
        }
        if (playing < minimum)
            return 0;
    }

    new candidates[MAX_GIFT_POINTS * 2], bool:occupied[MAX_GIFT_POINTS * 2], active, freeCount;
    new cap = clamp(get_pcvar_num(g_ActiveMax), 0, MAX_GIFTS);
    for (new i = 0; i < MAX_GIFTS; i++)
    {
        if (IsGiftEntity(g_Gifts[i]))
        {
            occupied[g_GiftPoint[i]] = true;
            active++;
        }
        else
            g_Gifts[i] = 0;
    }
    active += MinePlantReservationCount();
    for (new i = 0; i < g_PointCount; i++)
    {
        if (!occupied[i] && !GiftPointReserved(i))
            candidates[freeCount++] = i;
    }
    new manualCount = freeCount;
    new Float:now = get_gametime();
    for (new i = 0; i < MAX_GIFT_POINTS; i++)
    {
        if (!occupied[MAX_GIFT_POINTS + i] && !GiftPointReserved(MAX_GIFT_POINTS + i)
            && g_AutoSeen[i] && now - g_AutoSeen[i] <= AUTO_POINT_LIFETIME)
            candidates[freeCount++] = MAX_GIFT_POINTS + i;
    }
    new upper = clamp(get_pcvar_num(g_WaveMax), 0, MAX_GIFTS);
    new lower = clamp(get_pcvar_num(g_WaveMin), 0, upper);
    new target = GiftWaveSize(random_num(lower, upper), active, cap, freeCount);
    new spawned, rareCount, legendaryCount;
    while (spawned < target && freeCount)
    {
        new take = random_num(0, (manualCount ? manualCount : freeCount) - 1);
        new point = candidates[take];
        if (manualCount)
        {
            candidates[take] = candidates[--manualCount];
            take = manualCount;
        }
        candidates[take] = candidates[--freeCount];
        new roll = random_num(0, 9999);
        new legendaryWeight = GiftWeight(g_LegendaryChance);
        new kind = GIFT_NORMAL;
        if (roll < legendaryWeight)
            kind = GIFT_LEGENDARY;
        else if (roll < legendaryWeight + GiftWeight(g_RareChance))
            kind = GIFT_RARE;

        if (SpawnGift(point, kind))
        {
            spawned++;
            rareCount += kind == GIFT_RARE ? 1 : 0;
            legendaryCount += kind == GIFT_LEGENDARY ? 1 : 0;
        }
    }
    if (spawned)
    {
        // Director HUD stack: transient notices must not occupy one of the
        // four regular HUD channels reserved for the permanent blocks.
        if (legendaryCount)
        {
            set_dhudmessage(255, 201, 70, -1.0, 0.22, 0, 0.0, 6.0, 0.1, 0.3);
            show_dhudmessage(0, "Легендарных подарков: %d!^nВсего подарков на карте: %d", legendaryCount, spawned);
        }
        else if (rareCount)
        {
            set_dhudmessage(110, 210, 255, -1.0, 0.22, 0, 0.0, 5.0, 0.1, 0.2);
            show_dhudmessage(0, "Подарков: %d, редких: %d^nПодойди к коробке, чтобы подобрать её.", spawned, rareCount);
        }
        else
        {
            set_dhudmessage(255, 200, 75, -1.0, 0.22, 0, 0.0, 5.0, 0.1, 0.2);
            show_dhudmessage(0, "Подарки на карте: +%d!^nПодойди к коробке, чтобы подобрать её.", spawned);
        }
        new players[MAX_PLAYERS], count;
        get_players(players, count, "ch");
        for (new i = 0; i < count; i++)
            rh_emit_sound2(players[i], players[i], CHAN_ITEM, GIFT_CHIME, VOL_NORM, ATTN_NONE);
    }
    return spawned;
}

GiftWeight(cvar)
{
    return floatround(floatclamp(get_pcvar_float(cvar), 0.0, 100.0) * 100.0);
}

bool:GiftChance(cvar)
{
    return random_num(0, 9999) < GiftWeight(cvar);
}

bool:SpawnGift(point, kind)
{
    new Float:floor[3], Float:location[3];
    new bool:automatic = point >= MAX_GIFT_POINTS;
    if (automatic)
        CopyPoint(location, g_AutoPoints[point - MAX_GIFT_POINTS]);
    else
        CopyPoint(location, g_Points[point]);
    if (!FindFloor(location, floor, automatic)
        || get_distance_f(location, floor) > (automatic ? 5.0 : MAX_FLOOR_SHIFT))
        return false;

    new players[MAX_PLAYERS], count;
    get_players(players, count, "a");
    for (new i = 0; i < count; i++)
    {
        new Float:origin[3];
        pev(players[i], pev_origin, origin);
        if (get_distance_f(origin, floor) < 50.0)
            return false;
    }

    for (new i = 0; i < MAX_GIFTS; i++)
    {
        if (!IsGiftEntity(g_Gifts[i]))
            continue;
        new Float:origin[3];
        pev(g_Gifts[i], pev_origin, origin);
        if (get_distance_f(origin, floor) < MIN_POINT_DISTANCE)
            return false;
    }

    return CreateGiftEntity(point, kind, floor) >= 0;
}

CreateGiftEntity(point, kind, const Float:origin[3])
{
    new slot;
    while (slot < MAX_GIFTS && g_Gifts[slot])
        slot++;
    if (slot == MAX_GIFTS)
        return -1;

    new gift = create_entity("info_target");
    if (!gift)
        return -1;
    entity_set_string(gift, EV_SZ_classname, GIFT_CLASS);
    entity_set_model(gift, GIFT_MODELS[kind]);
    entity_set_int(gift, EV_INT_movetype, MOVETYPE_NONE);
    entity_set_int(gift, EV_INT_solid, SOLID_TRIGGER);
    if (kind != GIFT_NORMAL)
        entity_set_size(gift, Float:{-10.4, -10.4, 0.0}, Float:{10.4, 10.4, 21.6});
    else
        entity_set_size(gift, Float:{-13.0, -13.0, 0.0}, Float:{13.0, 13.0, 27.0});
    g_GiftKind[slot] = kind;
    g_GiftPoint[slot] = point;
    g_GiftIsMine[slot] = false;
    g_GiftMineOwnerArmed[slot] = false;
    g_GiftMineOwner[slot] = 0;
    g_GiftMineAuth[slot][0] = 0;
    g_GiftMineName[slot][0] = 0;
    entity_set_origin(gift, origin);
    g_GiftExpires[slot] = get_gametime() + float(max(1, get_pcvar_num(g_Lifetime)));
    entity_set_float(gift, EV_FL_nextthink, get_gametime() + 0.1);
    g_Gifts[slot] = gift;
    return slot;
}

FindGiftSlot(gift)
{
    for (new i = 0; i < MAX_GIFTS; i++)
        if (g_Gifts[i] == gift)
            return i;
    return -1;
}

bool:IsGiftEntity(entity)
{
    if (!entity || !is_valid_ent(entity))
        return false;
    new classname[32];
    entity_get_string(entity, EV_SZ_classname, classname, charsmax(classname));
    return equal(classname, GIFT_CLASS) != 0;
}

RemoveGift(slot)
{
    new gift = g_Gifts[slot];
    g_Gifts[slot] = 0;
    g_GiftIsMine[slot] = false;
    g_GiftMineOwnerArmed[slot] = false;
    g_GiftMineOwner[slot] = 0;
    g_GiftMineAuth[slot][0] = 0;
    g_GiftMineName[slot][0] = 0;
    if (IsGiftEntity(gift))
        remove_entity(gift);
}

public GiftExpire(gift)
{
    new slot = FindGiftSlot(gift);
    if (slot < 0)
        return;
    new Float:now = get_gametime();
    if (now >= g_GiftExpires[slot])
    {
        RemoveGift(slot);
        return;
    }

    new Float:origin[3];
    pev(gift, pev_origin, origin);
    if (g_GiftIsMine[slot] && !g_GiftMineOwnerArmed[slot])
    {
        new owner = g_GiftMineOwner[slot];
        if (is_user_alive(owner))
        {
            new Float:ownerOrigin[3];
            pev(owner, pev_origin, ownerOrigin);
            if (get_distance_f(ownerOrigin, origin) > 48.0)
                g_GiftMineOwnerArmed[slot] = true;
        }
    }
    // Keep the box on the floor while the particles orbit.
    new kind = g_GiftKind[slot];
    if (kind == GIFT_LEGENDARY)
    {
        new Float:angles[3];
        angles[1] = float(floatround(now * 38.0 + float(slot) * 29.0) % 360);
        entity_set_vector(gift, EV_VEC_angles, angles);
        for (new i; i < 3; i++)
        {
            new Float:angle = now * 4.0 + float(i) * 2.0944;
            new Float:spark[3];
            spark[0] = origin[0] + 15.0 * floatcos(angle);
            spark[1] = origin[1] + 15.0 * floatsin(angle);
            spark[2] = origin[2] + 17.0 + 7.0 * floatsin(angle + now * 2.0);
            SendGiftSpark(spark, kind, 3 + i, 225);
        }
        entity_set_float(gift, EV_FL_nextthink, floatmin(now + 0.16, g_GiftExpires[slot]));
        return;
    }
    new bool:rare = kind == GIFT_RARE;
    new Float:angle = now * (rare ? 5.0 : 3.0) + float(slot);
    new Float:radius = rare ? 12.0 : 15.0;
    origin[0] += radius * floatcos(angle);
    origin[1] += radius * floatsin(angle);
    origin[2] += rare ? random_float(10.0, 25.0) : random_float(16.0, 29.0);

    SendGiftSpark(origin, kind, 3, rare ? 195 : 155);
    entity_set_float(gift, EV_FL_nextthink, floatmin(now + (rare ? 0.26 : 0.38), g_GiftExpires[slot]));
}

SendGiftSpark(const Float:origin[3], kind, scale, brightness)
{
    message_begin_f(MSG_PVS, SVC_TEMPENTITY, origin);
    write_byte(TE_SPRITE);
    write_coord_f(origin[0]);
    write_coord_f(origin[1]);
    write_coord_f(origin[2]);
    write_short(g_GiftSpark[kind]);
    write_byte(scale);
    write_byte(brightness);
    message_end();
}

public GiftMineFullPackPost(entityState, entityIndex, entity, host, hostFlags, player, set)
{
    if (player || !get_orig_retval())
        return FMRES_IGNORED;

    new slot = get_entvar(entity, var_iuser4) - 1;
    if (slot < 0 || slot >= MAX_GIFTS || g_Gifts[slot] != entity || !g_GiftIsMine[slot])
        return FMRES_IGNORED;

    new owner = g_GiftMineOwner[slot];
    if (!is_user_alive(host) || !is_user_connected(owner) || cs_get_user_team(host) != cs_get_user_team(owner))
        return FMRES_IGNORED;

    if (LibraryExists("incom_teamdm_shooting", LibType_Library)
        && incom_teamdm_ffa_mode())
        return FMRES_IGNORED;

    set_es(entityState, ES_RenderFx, kRenderFxGlowShell);
    set_es(entityState, ES_RenderMode, kRenderNormal);
    set_es(entityState, ES_RenderAmt, 22);
    set_es(entityState, ES_RenderColor, {255, 55, 60});
    return FMRES_IGNORED;
}

public GiftTouch(gift, player)
{
    if (!get_pcvar_num(g_Enable) || !is_user_alive(player))
        return;
    new slot = FindGiftSlot(gift);
    if (slot < 0)
        return;
    if (g_GiftIsMine[slot])
    {
        GiftMineTouch(player, slot);
        return;
    }
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(player, key, charsmax(key)))
        return;
    if (g_MineState[player] != MINE_PLANT_NONE)
        CancelMinePlant(player);
    LoadProfile(key, balance, inventory, cases);
    new kind = g_GiftKind[slot];
    new point = g_GiftPoint[slot];
    new Float:origin[3];
    pev(gift, pev_origin, origin);
    new award = incom_boost_increase_reward(player, GiftSnowflakeReward(kind));
    new total = GiftAddBalance(balance, award);
    new caseType = -1;
    if (kind != GIFT_LEGENDARY && GiftChance(g_GiftCaseChance))
        caseType = QueueGiftCase(CASE_EVENT_NEW_YEAR, cases);
    SaveProfile(key, total, inventory, cases);
    incom_case_stats_add(player, 0, total - balance, 0, 0, 0);
    RemoveGift(slot);
    if (caseType >= 0)
        client_print_color(player, print_team_blue, "^4[Новый год]^1 %s ^4+%d^1 снежинок. Кейс: ^3%s^1 (/case).",
                           GIFT_NAMES[kind], total - balance, CASE_TYPES[caseType][CaseName]);
    else
        client_print_color(player, print_team_blue, "^4[Новый год]^1 %s ^4+%d^1 снежинок.",
                           GIFT_NAMES[kind], total - balance);
    if (kind == GIFT_LEGENDARY)
        ApplyAllGiftEffects(player);
    else
        TryGiftEffect(player);
    OfferGiftMine(player, key, origin, point, kind);
}

OfferGiftMine(id, const key[], const Float:origin[3], point, kind)
{
    new remaining = MineCooldownRemaining(key);
    if (remaining > 0)
    {
        // Director HUD stack, below the tree prompt (y 0.42): one-shot
        // notices never occupy a regular HUD channel.
        set_dhudmessage(255, 200, 130, -1.0, 0.47, 0, 0.0, 2.5, 0.05, 0.0);
        show_dhudmessage(id, "Минирование^nДоступно через %d сек.", remaining);
        return;
    }

    g_MineState[id] = MINE_PLANT_OFFER;
    g_MineKind[id] = kind;
    g_MinePoint[id] = point;
    CopyPoint(g_MineOrigin[id], origin);
    g_MineOfferExpires[id] = get_gametime() + MINE_OFFER_SECONDS;
    set_dhudmessage(144, 235, 180, -1.0, 0.47, 0, 0.0, 2.5, 0.05, 0.0);
    show_dhudmessage(id, "Можно заминировать подарок^nУдерживай [E] рядом с местом подбора");
    set_task(0.1, "TaskGiftMinePlant", TASK_GIFT_MINE + id, "", 0, "b");
}

MineCooldownRemaining(const key[])
{
    new cooldown = clamp(get_pcvar_num(g_MineCooldown), 0, 1440) * 60;
    if (!cooldown || g_MineVault == INVALID_HANDLE)
        return 0;
    new record[16];
    if (!nvault_get(g_MineVault, key, record, charsmax(record)))
        return 0;
    new remaining = cooldown - (get_systime() - str_to_num(record));
    return clamp(remaining, 0, cooldown);
}

bool:IsAtMineSite(id)
{
    if (!(pev(id, pev_flags) & FL_ONGROUND))
        return false;

    new Float:origin[3], Float:mins[3];
    pev(id, pev_origin, origin);
    pev(id, pev_mins, mins);

    // Gifts sit on the floor, so compare against the player's feet.
    new Float:height = origin[2] + mins[2] - g_MineOrigin[id][2];
    new Float:x = origin[0] - g_MineOrigin[id][0];
    new Float:y = origin[1] - g_MineOrigin[id][1];
    return floatabs(height) <= MINE_SITE_STEP_HEIGHT
        && x * x + y * y <= MINE_SITE_RADIUS * MINE_SITE_RADIUS;
}

public TaskGiftMinePlant(taskid)
{
    new id = taskid - TASK_GIFT_MINE;
    if (id < 1 || id > MaxClients || !is_user_connected(id) || !is_user_alive(id)
        || !get_pcvar_num(g_Enable) || g_MineState[id] == MINE_PLANT_NONE)
    {
        if (id >= 1 && id <= MaxClients)
            CancelMinePlant(id);
        return;
    }

    new bool:holdingUse = (pev(id, pev_button) & IN_USE) != 0;
    new Float:now = get_gametime();
    if (g_MineState[id] == MINE_PLANT_OFFER)
    {
        if (now >= g_MineOfferExpires[id])
        {
            CancelMinePlant(id);
            return;
        }
        if (!holdingUse || !IsAtMineSite(id))
            return;
        g_MineState[id] = MINE_PLANTING;
        g_MinePlantStart[id] = now;
        g_MineStartHealth[id] = get_user_health(id);
        g_MineStartArmor[id] = cs_get_user_armor(id);
        g_MineStartTeam[id] = _:cs_get_user_team(id);
        rg_send_bartime(id, clamp(get_pcvar_num(g_MinePlantTime), 1, 10), true);
        return;
    }

    if (get_user_health(id) < g_MineStartHealth[id]
        || cs_get_user_armor(id) < g_MineStartArmor[id]
        || _:cs_get_user_team(id) != g_MineStartTeam[id])
    {
        CancelMinePlant(id);
        return;
    }

    if (!holdingUse || !IsAtMineSite(id))
    {
        if (now >= g_MineOfferExpires[id])
            CancelMinePlant(id);
        else
        {
            g_MineState[id] = MINE_PLANT_OFFER;
            rg_send_bartime(id, 0, true);
        }
        return;
    }

    new duration = clamp(get_pcvar_num(g_MinePlantTime), 1, 10);
    if (now - g_MinePlantStart[id] < float(duration))
        return;

    new key[40];
    if (!GetPlayerKey(id, key, charsmax(key)) || MineCooldownRemaining(key) > 0)
    {
        CancelMinePlant(id);
        return;
    }
    new slot = CreateGiftEntity(g_MinePoint[id], g_MineKind[id], g_MineOrigin[id]);
    if (slot < 0)
    {
        CancelMinePlant(id);
        return;
    }

    g_GiftIsMine[slot] = true;
    g_GiftMineOwnerArmed[slot] = false;
    g_GiftMineOwner[slot] = id;
    set_entvar(g_Gifts[slot], var_iuser4, slot + 1);
    copy(g_GiftMineAuth[slot], charsmax(g_GiftMineAuth[]), key);
    get_user_name(id, g_GiftMineName[slot], charsmax(g_GiftMineName[]));
    new stamp[16];
    num_to_str(get_systime(), stamp, charsmax(stamp));
    nvault_set(g_MineVault, key, stamp);
    CancelMinePlant(id);
}

CancelMinePlant(id)
{
    if (id < 1 || id > MaxClients || g_MineState[id] == MINE_PLANT_NONE)
        return;
    new bool:wasPlanting = g_MineState[id] == MINE_PLANTING;
    remove_task(TASK_GIFT_MINE + id);
    if (wasPlanting && is_user_connected(id))
        rg_send_bartime(id, 0, true);
    g_MineState[id] = MINE_PLANT_NONE;
    g_MineOfferExpires[id] = 0.0;
}

MinePlantReservationCount()
{
    new count;
    for (new id = 1; id <= MaxClients; id++)
        if (g_MineState[id] != MINE_PLANT_NONE)
            count++;
    return count;
}

bool:GiftPointReserved(point)
{
    for (new id = 1; id <= MaxClients; id++)
        if (g_MineState[id] != MINE_PLANT_NONE && g_MinePoint[id] == point)
            return true;
    return false;
}

GiftMineTouch(victim, slot)
{
    if (!is_user_connected(victim) || !is_user_alive(victim))
        return;
    new owner = g_GiftMineOwner[slot];
    if (!is_user_connected(owner))
    {
        RemoveGift(slot);
        return;
    }
    if (victim == owner && !g_GiftMineOwnerArmed[slot])
        return;

    new auth[40];
    get_user_authid(owner, auth, charsmax(auth));
    if (!equal(auth, g_GiftMineAuth[slot]))
    {
        RemoveGift(slot);
        return;
    }
    new victimName[MAX_NAME_LENGTH], ownerName[MAX_NAME_LENGTH];
    copy(ownerName, charsmax(ownerName), g_GiftMineName[slot]);
    new mine = g_Gifts[slot];
    new Float:origin[3];
    get_entvar(mine, var_origin, origin);
    origin[2] += 12.0;
    new Float:radius = float(clamp(get_pcvar_num(g_MineRadius), 1, 200));
    new players[MAX_PLAYERS], count, killed, fragsEarned, victims;
    new Float:scoreBefore = get_entvar(owner, var_frags);
    new bool:ownerDied;

    get_players(players, count, "ah");
    entity_set_int(mine, EV_INT_solid, SOLID_NOT);
    emit_sound(mine, CHAN_ITEM, MINE_EXPLOSION_SOUND, VOL_NORM, ATTN_NORM, 0, PITCH_NORM);
    for (new i; i < count; i++)
    {
        new target = players[i];
        if (!is_user_alive(target) || !IsInGiftMineRadius(target, origin, radius))
            continue;

        ExecuteHamB(Ham_TakeDamage, target, mine, owner, 9999.0, DMG_GRENADE);
        if (is_user_alive(target))
            continue;

        killed++;
        victims |= 1 << (target - 1);
        if (target == owner)
            ownerDied = true;
        else
            fragsEarned++;
        ApplyMinePenalty(target);
        get_user_name(target, victimName, charsmax(victimName));
    }
    RemoveGift(slot);
    if (killed && is_user_connected(owner))
    {
        if (LibraryExists("incom_teamdm_shooting", LibType_Library))
            incom_teamdm_record_mine_blast(owner, victims);

        // Keep death events and attribution while crediting mine kills on either team.
        new Float:score = scoreBefore + float(fragsEarned - (ownerDied ? 1 : 0));
        if (Float:get_entvar(owner, var_frags) != score)
        {
            set_entvar(owner, var_frags, score);
            message_begin(MSG_ALL, g_GiftMineScoreInfo);
            write_byte(owner);
            write_short(floatround(score));
            write_short(get_member(owner, m_iDeaths));
            write_short(0);
            write_short(_:cs_get_user_team(owner));
            message_end();
        }
    }

    if (killed == 1)
        client_print_color(0, print_team_red, "^4[Новый год]^1 Подарок игрока ^3%s^1 взорвал ^3%s^1.", ownerName, victimName);
    else if (killed > 1)
        client_print_color(0, print_team_red, "^4[Новый год]^1 Подарок игрока ^3%s^1 взорвался. Убито игроков: ^3%d^1.", ownerName, killed);
}

bool:IsInGiftMineRadius(id, const Float:origin[3], Float:radius)
{
    new Float:mins[3], Float:maxs[3], Float:closest[3];
    get_entvar(id, var_absmin, mins);
    get_entvar(id, var_absmax, maxs);
    for (new axis; axis < 3; axis++)
        closest[axis] = floatclamp(origin[axis], mins[axis], maxs[axis]);
    return get_distance_f(origin, closest) <= radius;
}

// Everyone killed by a gift mine pays a snowflake fine; without snowflakes the
// fine halves and is charged in tokens. Balances never go below zero.
ApplyMinePenalty(id)
{
    new penalty = clamp(get_pcvar_num(g_MinePenalty), 0, GIFT_MAX_BALANCE), key[40];
    if (!penalty || !GetPlayerKey(id, key, charsmax(key)))
        return;

    new balance, inventory[GIFT_COLLECTION_SIZE], cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    LoadProfile(key, balance, inventory, cases);
    if (balance > 0)
    {
        new take = min(balance, penalty);
        SaveProfile(key, balance - take, inventory, cases);
        incom_case_stats_add(id, 0, -take, 0, 0, 0, true);
        client_print_color(id, print_team_red, "^4[Новый год]^1 Вы взорвались на подарке: штраф ^3-%d снежинок^1.", take);
        return;
    }

    new tokens = penalty / 2;
    if (!tokens || !LibraryExists("incom_currency_admin", LibType_Library))
        return;
    new oldBalance, newBalance;
    if (!incom_tokens_admin_adjust(key, CURRENCY_TAKE, tokens, oldBalance, newBalance))
        return;
    incom_case_stats_add(id, 0, 0, -(oldBalance - newBalance), 0, 0, true);
    client_print_color(id, print_team_red, "^4[Новый год]^1 Вы взорвались на подарке: штраф ^3-%d жетонов^1.",
        oldBalance - newBalance);
}

RemoveOwnerMines(id)
{
    for (new slot = 0; slot < MAX_GIFTS; slot++)
        if (g_GiftIsMine[slot] && g_GiftMineOwner[slot] == id)
            RemoveGift(slot);
}

GiftSnowflakeReward(kind)
{
    new upper = clamp(get_pcvar_num(g_RewardMax), 0, GIFT_MAX_BALANCE);
    new lower = clamp(get_pcvar_num(g_RewardMin), 0, upper);
    new award = random_num(lower, upper);
    if (kind == GIFT_NORMAL)
        return award;

    new cvar = kind == GIFT_LEGENDARY ? g_LegendaryMultiplier : g_RareMultiplier;
    new Float:multiplier = floatmax(1.0, get_pcvar_float(cvar));
    return floatround(floatmin(float(GIFT_MAX_BALANCE), float(award) * multiplier));
}

QueueGiftCase(event, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1])
{
    new eligible[sizeof CASE_TYPES], count;
    for (new type; type < sizeof CASE_TYPES; type++)
    {
        if (CASE_TYPES[type][CaseEvent] == event && CASE_TYPES[type][CaseAvailable]
            && strlen(cases[type]) < CASE_STOCK_LIMIT)
            eligible[count++] = type;
    }
    if (!count)
        return -1;
    new type = eligible[random_num(0, count - 1)];
    return QueueCaseRewards(type, 1, cases[type], strlen(cases[type])) ? type : -1;
}

public client_disconnected(id)
{
    if (id == g_GiftShowAdmin)
        StopGiftShow();
    CancelMinePlant(id);
    RemoveOwnerMines(id);
    ClearGiftEffectsHud(id);
    ClearGiftEffect(id, false);
    remove_task(TASK_CASE_REVEAL + id);
    if (g_Revealing[id])
    {
        g_Revealing[id] = false;
        for (new i = g_RevealShown[id]; i < g_RevealCount[id]; i++)
            AnnounceCaseDrop(id, g_RevealReward[id][i]);
    }
    g_RevealCount[id] = 0;
    g_RevealFast[id] = false;
    g_SelectionLoaded[id] = false;
    arrayset(g_Selected[id], 0, sizeof g_Selected[]);
    for (new action; action < INVENTORY_ACTION_COUNT; action++)
        arrayset(g_InventoryPage[id][action], 0, sizeof SKIN_WEAPONS);
    g_InventoryView[id] = INVENTORY_BY_RARITY;
    g_InventoryTargetPage[id] = 0;
    g_InventoryPreview[id] = false;
    g_InventoryAction[id] = INVENTORY_ACTION_NONE;
    g_InventoryWeapon[id] = -1;
    g_InventorySkin[id] = -1;
    g_InventoryTarget[id] = 0;
    g_InventoryQuote[id] = -1;
    g_ConvertFrom[id] = CONVERT_FROM_SKINS;
    ResetUpgradeState(id);
    ResetSkinFallback(id);
    for (new other = 1; other <= MaxClients; other++)
    {
        g_LastKill[id][other] = 0.0;
        g_LastKill[other][id] = 0.0;
    }
}

public OnDeath()
{
    new killer = read_data(1), victim = read_data(2);
    if (victim >= 1 && victim <= MaxClients)
        CancelMinePlant(victim);
    if (!get_pcvar_num(g_Enable))
        return;

    if (killer == victim || !is_user_connected(killer) || !is_user_connected(victim)
        || is_user_bot(victim) || is_user_hltv(victim))
        return;

    new CsTeams:team = cs_get_user_team(killer);
    new CsTeams:enemy = cs_get_user_team(victim);
    if (!((team == CS_TEAM_T && enemy == CS_TEAM_CT) || (team == CS_TEAM_CT && enemy == CS_TEAM_T)))
        return;

    new Float:now = get_gametime();
    if (g_LastKill[killer][victim] && now-g_LastKill[killer][victim] < float(max(0, get_pcvar_num(g_KillCooldown))))
        return;

    new award = incom_boost_increase_reward(killer,
        clamp(get_pcvar_num(g_KillReward), 0, GIFT_MAX_BALANCE));
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    new weapon = QuestsEnabled() ? QuestWeapon() : -1;
    if ((!award && weapon < 0) || !GetPlayerKey(killer, key, charsmax(key)))
        return;

    LoadProfile(key, balance, inventory, cases);
    new previousBalance = balance;
    balance = GiftAddBalance(balance, award);
    new quests[QUEST_DATA];
    if (weapon >= 0)
        QuestCredit(killer, key, weapon, balance, cases, quests);
    SaveProfile(key, balance, inventory, cases, quests);
    incom_case_stats_add(killer, 0, balance - previousBalance, 0, 0, 0);
    g_LastKill[killer][victim] = now;
}

bool:GetPlayerKey(id, key[], length)
{
    if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id) || g_Vault == INVALID_HANDLE)
        return false;
    get_user_authid(id, key, length);
    return (equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6))
        && contain(key, ":") >= 0 && !equali(key, "STEAM_ID_PENDING");
}

// Stores count random New Year cases into the player's vault. Returns how many fit.
public NativeNewYearGiftCaseCredit(pluginId, params)
{
    new id = get_param(1), count = get_param(2), key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (count <= 0 || !GetPlayerKey(id, key, charsmax(key)))
        return 0;

    LoadProfile(key, balance, inventory, cases);
    new awarded;
    while (awarded < count && QueueGiftCase(CASE_EVENT_NEW_YEAR, cases) >= 0)
        awarded++;
    if (awarded)
        SaveProfile(key, balance, inventory, cases);
    return awarded;
}

// Applies a random gift effect (same pool as ordinary gifts) for duration seconds.
// Returns 1 when the effect was applied.
public NativeNewYearGiftEffectRandom(pluginId, params)
{
    new id = get_param(1), duration = get_param(2);
    if (duration <= 0 || !is_user_alive(id) || !get_pcvar_num(g_Enable))
        return 0;

    ApplyRandomGiftEffect(id, clamp(duration, 1, 300));
    return 1;
}

public NativeCreditSnowflakes(plugin, params)
{
    new id = get_param(1), amount = get_param(2), key[40];
    if (amount <= 0 || !g_Enable || !get_pcvar_num(g_Enable) || !GetPlayerKey(id, key, charsmax(key)))
        return 0;

    new balance, inventory[GIFT_COLLECTION_SIZE], cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    LoadProfile(key, balance, inventory, cases);
    new total = GiftAddBalance(balance, min(amount, GIFT_MAX_BALANCE));
    if (total != balance)
        SaveProfile(key, total, inventory, cases);
    new credited = total - balance;
    incom_case_stats_add(id, 0, credited, 0, 0, 0);
    return credited;
}

public NativeAdminAdjustSnowflakes(plugin, params)
{
    if (g_Vault == INVALID_HANDLE)
        return 0;

    new key[40], mode = get_param(2), amount = get_param(3);
    get_string(1, key, charsmax(key));
    if (amount < 0 || amount > 2000000000 || mode < CURRENCY_ADD || mode > CURRENCY_SET
        || !IsCurrencyAuthKey(key))
        return 0;

    new oldBalance, inventory[GIFT_COLLECTION_SIZE], cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    LoadProfile(key, oldBalance, inventory, cases);
    // Manual admin adjustments remain available while event earnings are disabled.
    new newBalance;
    switch (mode)
    {
        case CURRENCY_ADD: newBalance = GiftAddBalance(oldBalance, amount);
        case CURRENCY_TAKE: newBalance = max(0, oldBalance - min(amount, GIFT_MAX_BALANCE));
        case CURRENCY_SET: newBalance = min(amount, GIFT_MAX_BALANCE);
    }
    if (newBalance != oldBalance)
        SaveProfile(key, newBalance, inventory, cases);

    set_param_byref(4, oldBalance);
    set_param_byref(5, newBalance);
    return 1;
}

bool:IsCurrencyAuthKey(const key[])
{
    if (!((equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6)) && !equali(key, "STEAM_ID_PENDING")))
        return false;

    new colons;
    for (new i = 6; key[i]; i++)
    {
        if (key[i] == ':')
            colons++;
        else if (key[i] < '0' || key[i] > '9')
            return false;
    }
    return colons == 2;
}

LoadProfile(const key[], &balance, inventory[GIFT_COLLECTION_SIZE], cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1], bool:saveMigrations = true)
{
    new record[PROFILE_SIZE], offset;
    new bool:migratedSkins;
    nvault_get(g_Vault, key, record, charsmax(record));
    new tail = contain(record, "|");
    if (tail >= 0)
        record[tail++] = 0;
    balance = clamp(str_to_num(record), 0, GIFT_MAX_BALANCE);
    for (new i = 0; i < GIFT_WINTER_SKINS; i++)
    {
        while (record[offset] && record[offset] != ' ')
            offset++;
        if (record[offset])
            offset++;
        inventory[i] = clamp(str_to_num(record[offset]), 0, GIFT_MAX_BALANCE);
    }
    for (new i; i < sizeof GIFT_SKIN_REPLACEMENTS; i++)
    {
        new old = GIFT_SKIN_REPLACEMENTS[i][0], current = GIFT_SKIN_REPLACEMENTS[i][1];
        if (!inventory[old])
            continue;
        inventory[current] = max(inventory[current], inventory[old]);
        inventory[old] = 0;
        migratedSkins = true;
    }
    for (new type = 0; type < CASE_TYPE_COUNT; type++)
    {
        new length;
        if (tail > 0)
        {
            while (record[tail] && record[tail] != '|')
            {
                new code = record[tail++];
                if (length >= CASE_STOCK_MAX)
                    continue;
                new reward = CaseStoredSkin(type, code);
                if (reward < 0)
                    continue;
                new replacement = GiftSkinReplacement(reward);
                if (replacement != reward)
                {
                    code = CaseSkinCode(type, replacement);
                    migratedSkins = true;
                }
                cases[type][length++] = code;
            }
            if (record[tail] == '|')
                tail++;
        }
        cases[type][length] = 0;
    }
    for (new type = CASE_TYPE_PALETTE; type < sizeof CASE_TYPES; type++)
        LoadTokenCaseProfile(key, type, cases[type], inventory, saveMigrations);
    if (migratedSkins && saveMigrations)
        SaveProfile(key, balance, inventory, cases);
}

LoadTokenCaseProfile(const key[], type, queue[], inventory[GIFT_COLLECTION_SIZE], bool:saveMigrations)
{
    new counts[TOKEN_CASE_SLOTS], count = TokenCaseSkinCount(type);
    incom_tokens_case_load_counts(key, type - CASE_TYPE_PALETTE, queue, CASE_STOCK_MAX, counts);
    new bool:migrated;
    for (new i; queue[i]; i++)
    {
        new reward = CaseStoredSkin(type, queue[i]);
        new replacement = GiftSkinReplacement(reward);
        if (replacement != reward)
        {
            queue[i] = CaseSkinCode(type, replacement);
            migrated = true;
        }
    }
    for (new slot; slot < count; slot++)
    {
        new skin = TokenCaseSkin(type, slot);
        new replacement = GiftSkinReplacement(skin);
        if (replacement == skin || !counts[slot])
            continue;
        new destination = TokenCaseSlot(type, replacement);
        counts[destination] = max(counts[destination], counts[slot]);
        counts[slot] = 0;
        migrated = true;
    }
    if (migrated && saveMigrations)
        incom_tokens_case_commit_counts(key, type - CASE_TYPE_PALETTE, 0, queue, counts);
    for (new slot; slot < count; slot++)
        inventory[TokenCaseSkin(type, slot)] = counts[slot];
}

SaveProfile(const key[], balance, const inventory[GIFT_COLLECTION_SIZE], const cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1], const quests[] = "")
{
    static record[PROFILE_SIZE], previous[PROFILE_SIZE];
    new length = num_to_str(balance, record, charsmax(record));
    for (new i = 0; i < GIFT_WINTER_SKINS; i++)
        length += formatex(record[length], charsmax(record) - length, " %d", inventory[i]);
    for (new type = 0; type < CASE_TYPE_COUNT; type++)
        length += formatex(record[length], charsmax(record) - length, "|%s", cases[type]);
    if (quests[0])
        add(record, charsmax(record), quests);
    else
    {
        previous[0] = 0;
        nvault_get(g_Vault, key, previous, charsmax(previous));
        new offset = contain(previous, QUEST_MARKER);
        if (offset >= 0)
            add(record, charsmax(record), previous[offset]);
    }
    nvault_set(g_Vault, key, record);
}

public ShowBalance(id)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (GetPlayerKey(id, key, charsmax(key)))
    {
        LoadProfile(key, balance, inventory, cases);
        client_print_color(id, print_team_blue, "^4[Новый год]^1 Баланс: ^3%d^1 снежинок.", balance);
    }
    else
        client_print_color(id, print_team_red, "^4[Новый год]^1 Баланс доступен ^3после авторизации^1.");
    return PLUGIN_HANDLED;
}

// ===== Currency exchange =====
// Snowflakes and tokens convert both ways. AES bonuses only convert to tokens.

ExchangeRateHundredth()
{
    new Float:rate = floatclamp(get_pcvar_float(g_ExchangeRate), 0.01, 1000.0);
    return max(1, floatround(rate * 100.0));
}

ExchangeRateLabel(direction, label[], length)
{
    new rate = ExchangeRateHundredth(), whole = rate / 100, frac = rate % 100;
    if (direction == CONVERT_TOKENS_TO_SNOW)
    {
        if (frac)
            formatex(label, length, "1 жетон = %d.%02d снежинок", whole, frac);
        else
            formatex(label, length, "1 жетон = %d снежинок", whole);
    }
    else
    {
        if (frac)
            formatex(label, length, "%d.%02d снежинок = 1 жетон", whole, frac);
        else
            formatex(label, length, "%d снежинок = 1 жетон", whole);
    }
}

public ShowConvertMenu(id)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new title[128];
    formatex(title, charsmax(title), "\yКонвертация валюты^n\wСнежинки: \y%d \w| Жетоны: \y%d",
             balance, incom_tokens_balance(key));
    new menu = CreateWinterMenu(title, "SelectConvertDirection");
    new rate[48], label[104];
    ExchangeRateLabel(CONVERT_TOKENS_TO_SNOW, rate, charsmax(rate));
    formatex(label, charsmax(label), "\wЖетоны \y→\w Снежинки \d(%s)", rate);
    menu_additem(menu, label, "0");
    ExchangeRateLabel(CONVERT_SNOW_TO_TOKENS, rate, charsmax(rate));
    formatex(label, charsmax(label), "\wСнежинки \y→\w Жетоны \d(%s)", rate);
    menu_additem(menu, label, "1");
    if (LibraryExists("aes", LibType_Library))
    {
        new data[4];
        num_to_str(CONVERT_ANEW_TO_TOKENS, data, charsmax(data));
        formatex(label, charsmax(label), "\wANEW \y→\w Жетоны \d(1 ANEW = %d жетонов)", ANEW_TO_TOKEN_RATE);
        menu_additem(menu, label, data);
    }
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public CmdConvert(id)
{
    g_ConvertFrom[id] = CONVERT_FROM_SKINS;
    return ShowConvertMenu(id);
}

public SelectConvertDirection(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return g_ConvertFrom[id] == CONVERT_FROM_CASES ? OpenCaseMenu(id) : ShowCollection(id);
    return ShowConvertAmount(id, str_to_num(info));
}

ShowConvertAmount(id, direction)
{
    if (direction == CONVERT_ANEW_TO_TOKENS)
        return ShowAnewConvertAmount(id);
    if (direction != CONVERT_TOKENS_TO_SNOW && direction != CONVERT_SNOW_TO_TOKENS)
        return ShowConvertMenu(id);
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new tokens = incom_tokens_balance(key), rate = ExchangeRateHundredth();
    new snowRoom = GIFT_MAX_BALANCE - balance;
    new tokenRoom = max(0, incom_tokens_limit() - tokens);
    new title[176], label[104], data[16];
    if (direction == CONVERT_TOKENS_TO_SNOW)
        formatex(title, charsmax(title), "\yОбмен · Жетоны → Снежинки^n\wСнежинки: \y%d \w| Жетоны: \y%d",
                 balance, tokens);
    else
        formatex(title, charsmax(title), "\yОбмен · Снежинки → Жетоны^n\wСнежинки: \y%d \w| Жетоны: \y%d",
                 balance, tokens);
    new menu = CreateWinterMenu(title, "SelectConvertAmount");
    for (new i; i < sizeof CONVERT_AMOUNTS; i++)
    {
        new amount = CONVERT_AMOUNTS[i], spend, receive, blocked;
        if (direction == CONVERT_TOKENS_TO_SNOW)
        {
            spend = amount;
            receive = (amount * rate + 99) / 100;
            blocked = spend > tokens || receive > snowRoom;
        }
        else
        {
            new base = min(amount, balance);
            receive = min(base * 100 / rate, tokenRoom);
            spend = receive * rate / 100;
            blocked = base < amount || receive <= 0 || spend <= 0;
        }
        formatex(data, charsmax(data), "%d %d", direction, amount);
        if (blocked)
        {
            formatex(label, charsmax(label), "\d%d %s → %d %s (не хватает)",
                     amount, direction == CONVERT_TOKENS_TO_SNOW ? "жетонов" : "снежинок",
                     direction == CONVERT_TOKENS_TO_SNOW ? (amount * rate + 99) / 100 : amount * 100 / rate,
                     direction == CONVERT_TOKENS_TO_SNOW ? "снежинок" : "жетонов");
        }
        else
        {
            formatex(label, charsmax(label), "\w%d %s \y→\w %d %s",
                     spend, direction == CONVERT_TOKENS_TO_SNOW ? "жетонов" : "снежинок",
                     receive, direction == CONVERT_TOKENS_TO_SNOW ? "снежинок" : "жетонов");
        }
        menu_additem(menu, label, data);
    }
    new allSpend, allReceive;
    if (direction == CONVERT_TOKENS_TO_SNOW)
    {
        allSpend = min(tokens, snowRoom * 100 / rate);
        allReceive = (allSpend * rate + 99) / 100;
    }
    else
    {
        allReceive = min(balance * 100 / rate, tokenRoom);
        allSpend = min(balance, allReceive * rate / 100);
    }
    formatex(data, charsmax(data), "%d -1", direction);
    if (allSpend > 0 && allReceive > 0)
        formatex(label, charsmax(label), "\yВсе возможные \w(%d %s → %d %s)",
                 allSpend, direction == CONVERT_TOKENS_TO_SNOW ? "жетонов" : "снежинок",
                 allReceive, direction == CONVERT_TOKENS_TO_SNOW ? "снежинок" : "жетонов");
    else
        formatex(label, charsmax(label), "\dВсе возможные (лимит баланса)");
    menu_additem(menu, label, data);
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

ShowAnewConvertAmount(id)
{
    new key[40], title[144], label[104], data[16];
    if (!LibraryExists("aes", LibType_Library))
        return ShowConvertMenu(id);
    if (!GetPlayerKey(id, key, charsmax(key)) || !IsCurrencyAuthKey(key))
        return ShowBalance(id);

    new bonuses = max(0, aes_get_player_bonus(id)), tokens = incom_tokens_balance(key);
    new available = AnewExchangeLimit(bonuses, tokens);
    formatex(title, charsmax(title), "\yОбмен · ANEW → Жетоны^n\wANEW: \y%d \w| Жетоны: \y%d", bonuses, tokens);
    new menu = CreateWinterMenu(title, "SelectConvertAmount");
    for (new i; i < sizeof CONVERT_AMOUNTS; i++)
    {
        new amount = CONVERT_AMOUNTS[i];
        formatex(data, charsmax(data), "%d %d", CONVERT_ANEW_TO_TOKENS, amount);
        formatex(label, charsmax(label), "%s%d ANEW → %d жетонов",
                 amount <= available ? "\w" : "\d", amount, amount * ANEW_TO_TOKEN_RATE);
        menu_additem(menu, label, data);
    }
    formatex(data, charsmax(data), "%d -1", CONVERT_ANEW_TO_TOKENS);
    if (available)
        formatex(label, charsmax(label), "\yВсе возможные \w(%d ANEW → %d жетонов)", available, available * ANEW_TO_TOKEN_RATE);
    else
        copy(label, charsmax(label), "\dВсе возможные (обмен недоступен)");
    menu_additem(menu, label, data);
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

AnewExchangeLimit(bonuses, tokens)
{
    return min(max(0, bonuses), max(0, incom_tokens_limit() - tokens) / ANEW_TO_TOKEN_RATE);
}

public SelectConvertAmount(id, menu, item)
{
    new data[16], directionText[4], amountText[8], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, data, charsmax(data), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(data, "back"))
        return ShowConvertMenu(id);
    parse(data, directionText, charsmax(directionText), amountText, charsmax(amountText));
    return ExecuteConvert(id, str_to_num(directionText), str_to_num(amountText));
}

ExecuteConvert(id, direction, amount)
{
    if (direction == CONVERT_ANEW_TO_TOKENS)
        return ExecuteAnewConvert(id, amount);

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new rate = ExchangeRateHundredth();
    new spend, receive;
    if (direction == CONVERT_TOKENS_TO_SNOW)
    {
        new tokens = incom_tokens_balance(key);
        spend = amount > 0 ? min(amount, tokens)
            : min(tokens, (GIFT_MAX_BALANCE - balance) * 100 / rate);
        receive = (spend * rate + 99) / 100;
        // Keep the payout within the snowflake cap even with fractional rates.
        while (receive > GIFT_MAX_BALANCE - balance)
        {
            spend--;
            receive = (spend * rate + 99) / 100;
        }
    }
    else
    {
        // The base never exceeds the snowflake balance: spending is capped before
        // any wallet write, so a stale menu click cannot mint tokens from nothing.
        new base = amount > 0 ? min(amount, balance) : balance;
        receive = min(base * 100 / rate,
                      max(0, incom_tokens_limit() - incom_tokens_balance(key)));
        spend = receive * rate / 100;
    }
    if (spend <= 0 || receive <= 0)
    {
        client_print_color(id, print_team_red, "^4[Конвертация]^1 Обмен недоступен: не хватает валюты или достигнут лимит баланса.");
        return ShowConvertAmount(id, direction);
    }
    if (direction == CONVERT_TOKENS_TO_SNOW)
    {
        new queue[CASE_STOCK_MAX + 1], owned;
        incom_tokens_case_load(key, TOKEN_CASE_PALETTE, queue, CASE_STOCK_MAX, owned);
        if (!incom_tokens_case_commit(key, TOKEN_CASE_PALETTE, -spend, queue, owned))
        {
            client_print_color(id, print_team_red, "^4[Конвертация]^1 Не удалось списать жетоны. Попробуй ещё раз.");
            return ShowConvertMenu(id);
        }
        SaveProfile(key, balance + receive, inventory, cases);
        incom_case_stats_add(id, 0, receive, 0, 0, 0);
        client_print_color(id, print_team_default, "^4[Конвертация]^1 Обменяно ^3%d^1 жетонов → ^4+%d^1 снежинок. Снежинки: ^3%d^1 | Жетоны: ^4%d^1.",
                           spend, receive, balance + receive, incom_tokens_balance(key));
    }
    else
    {
        SaveProfile(key, balance - spend, inventory, cases);
        new queue[CASE_STOCK_MAX + 1], owned;
        incom_tokens_case_load(key, TOKEN_CASE_PALETTE, queue, CASE_STOCK_MAX, owned);
        if (!incom_tokens_case_commit(key, TOKEN_CASE_PALETTE, receive, queue, owned))
        {
            SaveProfile(key, balance, inventory, cases);
            client_print_color(id, print_team_red, "^4[Конвертация]^1 Не удалось начислить жетоны. Попробуй ещё раз.");
            return ShowConvertMenu(id);
        }
        incom_case_stats_add(id, 0, 0, receive, 0, 0);
        client_print_color(id, print_team_default, "^4[Конвертация]^1 Обменяно ^3%d^1 снежинок → ^4+%d^1 жетонов. Снежинки: ^3%d^1 | Жетоны: ^4%d^1.",
                           spend, receive, balance - spend, incom_tokens_balance(key));
    }
    return ShowConvertAmount(id, direction);
}

ExecuteAnewConvert(id, amount)
{
    new key[40], oldTokens, newTokens;
    if (!LibraryExists("aes", LibType_Library))
        return ShowConvertMenu(id);
    if (!GetPlayerKey(id, key, charsmax(key)) || !IsCurrencyAuthKey(key))
        return ShowBalance(id);

    new bonuses = aes_get_player_bonus(id);
    new available = AnewExchangeLimit(bonuses, incom_tokens_balance(key));
    new spend = amount == -1 ? available : amount;
    if (spend <= 0 || spend > available)
    {
        client_print_color(id, print_team_red, "^4[Конвертация]^1 Не хватает ANEW или места для жетонов.");
        return ShowAnewConvertAmount(id);
    }
    if (aes_set_player_bonus(id, bonuses - spend) != AES_RT_YES)
    {
        client_print_color(id, print_team_red, "^4[Конвертация]^1 Не удалось списать ANEW. Попробуй ещё раз.");
        return ShowAnewConvertAmount(id);
    }

    new receive = spend * ANEW_TO_TOKEN_RATE;
    if (!incom_tokens_admin_adjust(key, CURRENCY_ADD, receive, oldTokens, newTokens) || newTokens - oldTokens != receive)
    {
        if (aes_set_player_bonus(id, bonuses, .force = true) != AES_RT_YES)
            log_amx("Could not refund ANEW exchange for %s", key);
        client_print_color(id, print_team_red, "^4[Конвертация]^1 Не удалось начислить жетоны.");
        return ShowAnewConvertAmount(id);
    }

    incom_case_stats_add(id, 0, 0, receive, 0, 0);
    client_print_color(id, print_team_default, "^4[Конвертация]^1 Обменяно ^3%d ANEW^1 → ^4+%d^1 жетонов. ANEW: ^3%d^1 | Жетоны: ^4%d^1.",
                       spend, receive, bonuses - spend, newTokens);
    return ShowAnewConvertAmount(id);
}

CreateWinterMenu(const title[], const handler[])
{
    new menu = menu_create(title, handler);
    menu_setprop(menu, MPROP_BACKNAME, "Пред. страница");
    menu_setprop(menu, MPROP_NEXTNAME, "След. страница");
    menu_setprop(menu, MPROP_EXITNAME, "Закрыть");
    return menu;
}

public OpenCaseMenu(id)
{
    return SelectCaseEvents(id);
}

bool:ReadCaseMenuItem(menu, item, data[], length)
{
    new access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, data, length, .callback = callback);
    menu_destroy(menu);
    return valid;
}

public SelectCaseEvent(id, menu, item)
{
    new data[8];
    if (!ReadCaseMenuItem(menu, item, data, charsmax(data)))
        return PLUGIN_HANDLED;
    if (equal(data, "skins"))
        return ShowCollection(id);
    if (equal(data, "upgrade"))
        return ShowUpgradeWeapons(id);
    if (equal(data, "convert"))
    {
        g_ConvertFrom[id] = CONVERT_FROM_CASES;
        return ShowConvertMenu(id);
    }
    return ShowCaseGroup(id, str_to_num(data));
}

ShowCaseGroup(id, event)
{
    if (event < 0 || event >= sizeof CASE_EVENTS)
        return PLUGIN_HANDLED;
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new stored;
    for (new type; type < sizeof CASE_TYPES; type++)
        if (CASE_TYPES[type][CaseEvent] == event)
            stored += strlen(cases[type]);
    new title[144], label[72], data[8];
    formatex(title, charsmax(title), "\y%s^n\w%s: \y%d", CASE_EVENTS[event],
             event == CASE_EVENT_TOKENS ? "Жетоны" : "Снежинки",
             event == CASE_EVENT_TOKENS ? incom_tokens_balance(key) : balance);
    new menu = CreateWinterMenu(title, "SelectCaseGroupAction");
    formatex(data, charsmax(data), "%d 0", event);
    menu_additem(menu, "\wКупить кейсы", data);
    formatex(data, charsmax(data), "%d 1", event);
    formatex(label, charsmax(label), "\wОткрыть кейсы \y[%d]", stored);
    menu_additem(menu, label, data);
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCaseGroupAction(id, menu, item)
{
    new data[8], group[4], action[4];
    if (!ReadCaseMenuItem(menu, item, data, charsmax(data)))
        return PLUGIN_HANDLED;
    if (equal(data, "back"))
        return OpenCaseMenu(id);
    parse(data, group, charsmax(group), action, charsmax(action));
    new event = str_to_num(group);
    return str_to_num(action) ? ShowCaseStorage(id, event) : ShowEventCases(id, event);
}

CasePrice(type)
{
    new price = g_CasePrice;
    if (type == CASE_TYPE_PALETTE)
        price = g_PalettePrice;
    else if (type == CASE_TYPE_HERITAGE)
        price = g_HeritagePrice;
    return clamp(get_pcvar_num(price), 1, GIFT_MAX_BALANCE);
}

// Firearm prices use a fixed rarity ladder scaled by the live case price.
new const PRICE_STEPS[CASE_RARITY_COUNT] = {10, 37, 133, 800};

// Multipliers are converted to hundredths for the price calculation.
stock DuplicateMultiplierHundredth(group)
{
    new cvar = g_DuplicateMultiplierOther;
    if (group == CASE_RARITY_COUNT)
        cvar = g_DuplicateMultiplierKnife;
    else if (group == CASE_RARITY_LEGENDARY)
        cvar = g_DuplicateMultiplierLegendary;
    else if (group == CASE_RARITY_EPIC)
        cvar = g_DuplicateMultiplierEpic;
    return floatround(floatclamp(get_pcvar_float(cvar), 0.0, 100.0) * 100.0);
}

stock SkinValue(type, skin)
{
    new group = CaseRewardGroup(skin);
    new multiplier = DuplicateMultiplierHundredth(group);
    new price = CasePrice(type);
    if (group == CASE_RARITY_COUNT)
    {
        new weight = CaseGroupWeight(type, group);
        if (!weight)
            return 0;
        return ScaleRewardRoundedUp(price * (CASE_DROP_ROLL_COUNT / 100), multiplier, weight);
    }

    new head = PRICE_STEPS[group] * multiplier;
    new remainder = head % 12000;
    // Scale both factors before multiplying their remainders.
    return head / 12000 * price + price / 12000 * remainder
        + (remainder * (price % 12000) + 11999) / 12000;
}

ScaleRewardRoundedUp(amount, multiplier, divisor)
{
    if (amount <= 0 || multiplier <= 0)
        return 0;
    // Scale the remainder separately to avoid overflowing the Pawn cell.
    new whole = amount / divisor;
    new tail = (amount % divisor * multiplier + divisor - 1) / divisor;
    if (whole > (cellmax - tail) / multiplier)
        return cellmax;
    return whole * multiplier + tail;
}

bool:CaseUsesTokens(type)
{
    return CASE_TYPES[type][CaseEvent] == CASE_EVENT_TOKENS;
}

// Keep the saved ownership bits and reward codes stable for both token cases.
TokenCaseSkin(type, slot)
{
    if (type == CASE_TYPE_HERITAGE)
        return HERITAGE_FIRST_SKIN + slot;
    if (slot < PALETTE_LEGACY_COUNT)
        return GIFT_WINTER_SKINS + slot;
    return PALETTE_RIFLE_FIRST + slot - PALETTE_LEGACY_COUNT;
}

TokenCaseSlot(type, skin)
{
    if (type == CASE_TYPE_HERITAGE)
        return skin - HERITAGE_FIRST_SKIN;
    if (skin < PALETTE_RIFLE_FIRST)
        return skin - GIFT_WINTER_SKINS;
    return PALETTE_LEGACY_COUNT + skin - PALETTE_RIFLE_FIRST;
}

TokenCaseSkinCount(type)
{
    return type == CASE_TYPE_HERITAGE ? HERITAGE_SKIN_COUNT : PALETTE_SKIN_COUNT;
}

CaseCurrency(type, label[], length, bool:heading = false)
{
    if (CaseUsesTokens(type))
        copy(label, length, heading ? "Жетоны" : "жетонов");
    else
        copy(label, length, heading ? "Снежинки" : "снежинок");
}

ShowEventCases(id, event)
{
    if (event < 0 || event >= sizeof CASE_EVENTS)
        return PLUGIN_HANDLED;

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);

    new title[148], label[104], data[8];
    if (event == CASE_EVENT_NEW_YEAR)
    {
        new cost = clamp(get_pcvar_num(g_CasePrice), 1, GIFT_MAX_BALANCE);
        formatex(title, charsmax(title), "\yМагазин · %s^n\wСнежинки: \y%d \w| за кейс: \y%d", CASE_EVENTS[event], balance, cost);
    }
    else
    {
        formatex(title, charsmax(title), "\yМагазин · %s^n\wЖетоны: \y%d", CASE_EVENTS[event], incom_tokens_balance(key));
    }
    new menu = CreateWinterMenu(title, "SelectCasePurchase");
    for (new type = 0; type < sizeof CASE_TYPES; type++)
    {
        if (CASE_TYPES[type][CaseEvent] != event || !CASE_TYPES[type][CaseAvailable])
            continue;
        num_to_str(type, data, charsmax(data));
        new first = CaseFirearm(type, 0), second = CaseFirearm(type, 1);
        if (CaseUsesTokens(type))
            formatex(label, charsmax(label), "\w%s \d· %s / ножи \y%d жетонов",
                     CASE_TYPES[type][CaseName], "Оружие", CasePrice(type));
        else if (second >= 0)
            formatex(label, charsmax(label), "\y[%s] \w%s \d· %s / %s / ножи", CASE_EVENTS[event],
                     CASE_TYPES[type][CaseName], WEAPON_NAMES[first], WEAPON_NAMES[second]);
        else
            formatex(label, charsmax(label), "\y[%s] \w%s \d· %s / ножи", CASE_EVENTS[event],
                     CASE_TYPES[type][CaseName], WEAPON_NAMES[first]);
        menu_additem(menu, label, data);
    }
    formatex(data, charsmax(data), "b%d", event);
    menu_additem(menu, "\dНазад", data);
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCasePurchase(id, menu, item)
{
    new data[8];
    if (!ReadCaseMenuItem(menu, item, data, charsmax(data)))
        return PLUGIN_HANDLED;
    if (data[0] == 'b')
        return ShowCaseGroup(id, str_to_num(data[1]));
    return ShowCaseQuantity(id, str_to_num(data), true);
}

SelectCaseEvents(id)
{
    new data[8], menu = CreateWinterMenu("\yКейсы^n\wВыбери группу", "SelectCaseEvent");
    num_to_str(CASE_EVENT_TOKENS, data, charsmax(data));
    menu_additem(menu, CASE_EVENTS[CASE_EVENT_TOKENS], data);
    for (new event = 0; event < sizeof CASE_EVENTS; event++)
    {
        if (event == CASE_EVENT_TOKENS)
            continue;
        num_to_str(event, data, charsmax(data));
        menu_additem(menu, CASE_EVENTS[event], data);
    }
    menu_additem(menu, "\yАпгрейд скина", "upgrade");
    menu_additem(menu, "\wКонвертация валюты", "convert");
    menu_additem(menu, "\wМои скины", "skins");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

ShowCaseStorage(id, event)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);

    new menu = CreateWinterMenu("\yМои кейсы^n\wВыбери, что открыть", "SelectStoredCase");
    menu_setprop(menu, MPROP_PERPAGE, 5);
    new data[8], label[96], listed;
    for (new type = 0; type < sizeof CASE_TYPES; type++)
    {
        new count = strlen(cases[type]);
        if (!count || CASE_TYPES[type][CaseEvent] != event)
            continue;
        num_to_str(type, data, charsmax(data));
        formatex(label, charsmax(label), "\y[%s] \w%s \y×%d%s", CASE_EVENTS[CASE_TYPES[type][CaseEvent]],
                 CASE_TYPES[type][CaseName], count, CASE_TYPES[type][CaseAvailable] ? "" : " \d(прежний)");
        menu_additem(menu, label, data);
        listed++;
    }
    if (!listed)
        menu_addtext2(menu, "\dВ хранилище пока пусто.");
    formatex(data, charsmax(data), "s%d", event);
    menu_additem(menu, "\wВ магазин", data);
    formatex(data, charsmax(data), "b%d", event);
    menu_additem(menu, "\dНазад", data);
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectStoredCase(id, menu, item)
{
    new data[8];
    if (!ReadCaseMenuItem(menu, item, data, charsmax(data)))
        return PLUGIN_HANDLED;
    if (data[0] == 'b')
        return ShowCaseGroup(id, str_to_num(data[1]));
    if (data[0] == 's')
        return ShowEventCases(id, str_to_num(data[1]));
    return ShowCaseQuantity(id, str_to_num(data), false);
}

ShowCaseQuantity(id, type, bool:purchase)
{
    if (type < 0 || type >= sizeof CASE_TYPES || (purchase && !CASE_TYPES[type][CaseAvailable]))
        return PLUGIN_HANDLED;

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new stored = strlen(cases[type]);
    new limit = purchase ? max(0, CASE_STOCK_LIMIT - stored) : min(CASE_BATCH_MAX, stored);
    if (!limit && !purchase)
        return ShowCaseStorage(id, CASE_TYPES[type][CaseEvent]);

    if (CaseUsesTokens(type))
        balance = incom_tokens_balance(key);
    new title[160], label[80], data[16], unit[24];
    CaseCurrency(type, unit, charsmax(unit), true);
    if (purchase)
        formatex(title, charsmax(title), "\yКупить «%s»^n\w%s: \y%d \w| В наличии: \y%d/%d",
                 CASE_TYPES[type][CaseName], unit, balance, stored, CASE_STOCK_LIMIT);
    else
        formatex(title, charsmax(title), "\yОткрыть «%s»^n\wВ наличии: \y%d",
                 CASE_TYPES[type][CaseName], stored);
    new menu = CreateWinterMenu(title, purchase ? "BuyCaseQuantity" : "OpenCaseQuantity");
    if (!purchase)
        menu_setprop(menu, MPROP_PERPAGE, 0);
    if (!limit)
        menu_addtext2(menu, "Хранилище заполнено.");
    new cost = CasePrice(type);
    CaseCurrency(type, unit, charsmax(unit));
    for (new i; i < sizeof CASE_BATCH_QUANTITIES; i++)
    {
        new count = CASE_BATCH_QUANTITIES[i];
        if (count > limit)
            break;
        formatex(data, charsmax(data), "%d %d", type, count);
        if (purchase && balance >= count * cost)
            formatex(label, charsmax(label), "\w%d шт. — \y%d \w%s", count, cost * count, unit);
        else if (purchase)
            formatex(label, charsmax(label), "\d%d шт. — %d (не хватает)", count, cost * count);
        else
            formatex(label, charsmax(label), "\wОткрыть \y%d \wшт.", count);
        menu_additem(menu, label, data);
    }
    if (!purchase)
    {
        new animatedCount = min(stored, CASE_ROULETTE_MAX);
        formatex(data, charsmax(data), "%d %d", type, CASE_OPEN_ALL);
        formatex(label, charsmax(label), "\yОткрыть подряд \w(%d шт.)", animatedCount);
        menu_additem(menu, label, data);
        if (animatedCount > 1)
        {
            formatex(data, charsmax(data), "%d %d", type, CASE_OPEN_ALL_FAST);
            formatex(label, charsmax(label), "\yОткрыть быстро \w(%d шт., по %d)", animatedCount, CASE_FAST_BATCH);
            menu_additem(menu, label, data);
        }
        formatex(data, charsmax(data), "%d %d", type, CASE_OPEN_INSTANT);
        formatex(label, charsmax(label), "\yОткрыть моментально \w(%d шт.)", stored);
        menu_additem(menu, label, data);
    }
    formatex(data, charsmax(data), "%d %d", type, CASE_VIEW_CONTENTS);
    menu_additem(menu, "\yПросмотр содержимого", data);
    formatex(data, charsmax(data), "%d 0", type);
    menu_additem(menu, "\dНазад", data);
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

bool:ReadCaseQuantity(menu, item, &type, &count)
{
    new data[16], typeText[6], countText[6];
    if (!ReadCaseMenuItem(menu, item, data, charsmax(data)))
        return false;

    parse(data, typeText, charsmax(typeText), countText, charsmax(countText));
    type = str_to_num(typeText);
    count = str_to_num(countText);
    return type >= 0 && type < sizeof CASE_TYPES
        && (count == 0 || count == 1 || count == 2 || count == CASE_BATCH_MAX || count == CASE_PURCHASE_MAX
            || count == CASE_OPEN_ALL || count == CASE_OPEN_ALL_FAST
            || count == CASE_OPEN_INSTANT || count == CASE_VIEW_CONTENTS);
}

ShowCaseContents(id, type)
{
    new url[256], packet[192], address[511], owned[(sizeof CASE_ALPHABET + 3) / 5 + 1];
    if (!GetCaseMotdUrl(url, charsmax(url))
        || !BuildCaseContents(type, packet, charsmax(packet))
        || strlen(url) + strlen(packet) + 48 + sizeof owned > charsmax(address))
    {
        client_print_color(id, print_team_red, "^4[Кейсы]^1 Содержимое кейса временно недоступно.");
        return PLUGIN_HANDLED;
    }
    BuildCaseOwnership(id, type, owned);
    formatex(address, charsmax(address), "%s%ccontentview=4&view=%d#!contents;%d;%s%s%s",
             url, contain(url, "?") >= 0 ? '&' : '?', ++g_CaseSceneSerial, type, packet,
             owned[0] ? ";" : "", owned);
    show_motd(id, address, CASE_TYPES[type][CaseName]);
    return PLUGIN_HANDLED;
}

BuildCaseOwnership(id, type, owned[])
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return;
    LoadProfile(key, balance, inventory, cases, false);

    // Each URL-safe character describes ownership of five case slots.
    new written;
    for (new start; start < sizeof CASE_ALPHABET - 1; start += 5)
    {
        new mask;
        for (new bit; bit < 5 && start + bit < sizeof CASE_ALPHABET - 1; bit++)
        {
            new skin = CaseStoredSkin(type, CASE_ALPHABET[start + bit]);
            if (skin >= 0 && inventory[GiftSkinReplacement(skin)] > 0)
                mask |= 1 << bit;
        }
        owned[written++] = CASE_ALPHABET[mask];
    }
    owned[written] = 0;
}

bool:BuildCaseContents(type, packet[], size)
{
    new offset;
    packet[0] = 0;
    if (CaseUsesTokens(type))
    {
        for (new group = CASE_RARITY_COUNT; group >= CASE_RARITY_COMMON; group--)
        {
            new skins[5], count = TokenGroupSkins(type, group, skins);
            if (!AppendCaseContentsGroup(type, skins, count, CaseGroupWeight(type, group), packet, size, offset))
                return false;
        }
    }
    else
    {
        for (new rarity = CASE_RARITY_LEGENDARY; rarity >= CASE_RARITY_COMMON; rarity--)
            for (new group; group < 3; group++)
            {
                new weapon = group == 0 ? CASE_WEAPON_BUTTERFLY : CaseFirearm(type, group - 1);
                new weight = CaseDropWeight(type, weapon, rarity);
                if (!weight)
                    continue;
                new skins[GIFT_KNIFE_VARIANTS], count = GiftRaritySkins(weapon, rarity, skins);
                if (!AppendCaseContentsGroup(type, skins, count, weight, packet, size, offset))
                    return false;
            }
    }
    return offset > 0;
}

bool:AppendCaseContentsGroup(type, const skins[], count, weight, packet[], size, &offset)
{
    if (!count || !weight)
        return true;
    // Each group sends its total weight and all equipable reward codes sharing it.
    new group[8];
    new prefix = formatex(group, charsmax(group), "%s%d:", offset ? "," : "", weight);
    if (offset + prefix + count > size)
        return false;
    copy(packet[offset], size - offset, group);
    offset += prefix;
    for (new i; i < count; i++)
        packet[offset++] = CaseSkinCode(type, skins[i]);
    packet[offset] = 0;
    return true;
}

CaseStoredSkin(type, code)
{
    new slot = code >= '0' && code <= '9' ? code - '0'
        : (code >= 'a' && code <= 'z' ? code - 'a' + 10 : code - 'A' + 36);
    if (slot < 0 || slot >= sizeof CASE_ALPHABET - 1 || CASE_ALPHABET[slot] != code)
        return -1;
    if (CaseUsesTokens(type))
        return slot < TokenCaseSkinCount(type) ? TokenCaseSkin(type, slot) : -1;
    if (slot < GIFT_WEAPON_VARIANTS)
        return GiftVariantIndex(CaseFirearm(type, 0), slot);
    if (slot < GIFT_WEAPON_VARIANTS + GIFT_LEGACY_KNIFE_VARIANTS)
        return GiftVariantIndex(CASE_WEAPON_BUTTERFLY, slot - GIFT_WEAPON_VARIANTS);
    if (slot >= 2 * GIFT_WEAPON_VARIANTS + GIFT_LEGACY_KNIFE_VARIANTS)
        return GiftVariantIndex(CASE_WEAPON_BUTTERFLY, slot - 2 * GIFT_WEAPON_VARIANTS);

    new second = CaseFirearm(type, 1);
    if (second < 0)
        return -1;
    return GiftVariantIndex(second, slot - GIFT_WEAPON_VARIANTS - GIFT_LEGACY_KNIFE_VARIANTS);
}

CaseSkinCode(type, skin)
{
    if (CaseUsesTokens(type))
        return CASE_ALPHABET[TokenCaseSlot(type, skin)];
    new weapon = GiftSkinWeapon(skin), slot = GiftSkinVariant(skin);
    if (weapon == CASE_WEAPON_BUTTERFLY)
        slot += slot < GIFT_LEGACY_KNIFE_VARIANTS ? GIFT_WEAPON_VARIANTS : 2 * GIFT_WEAPON_VARIANTS;
    else if (weapon == CaseFirearm(type, 1))
        slot += GIFT_WEAPON_VARIANTS + GIFT_LEGACY_KNIFE_VARIANTS;
    return CASE_ALPHABET[slot];
}

public BuyCaseQuantity(id, menu, item)
{
    new type, count;
    if (!ReadCaseQuantity(menu, item, type, count) || count > CASE_PURCHASE_MAX || !CASE_TYPES[type][CaseAvailable])
        return PLUGIN_HANDLED;
    if (count == CASE_VIEW_CONTENTS)
        return ShowCaseContents(id, type);
    if (!count)
        return ShowEventCases(id, CASE_TYPES[type][CaseEvent]);

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new bool:tokens = CaseUsesTokens(type);
    new available = tokens ? incom_tokens_balance(key) : balance;
    new total = CasePrice(type) * count, unit[24];
    CaseCurrency(type, unit, charsmax(unit));
    if (available < total)
    {
        client_print_color(id, print_team_red, "^4[Кейсы]^1 Не хватает ^3%d^1 %s.", total - available, unit);
        return ShowCaseQuantity(id, type, true);
    }
    new stored = strlen(cases[type]);
    if (count > CASE_STOCK_LIMIT - stored)
    {
        client_print_color(id, print_team_red, "^4[Кейсы]^1 Лимит хранилища: ^3%d^1 одного типа.", CASE_STOCK_LIMIT);
        return ShowCaseStorage(id, CASE_TYPES[type][CaseEvent]);
    }
    if (!QueueCaseRewards(type, count, cases[type], stored))
        return PLUGIN_HANDLED;
    if (tokens)
    {
        if (!CommitTokenCaseInventory(key, type, -total, cases[type], inventory))
            return ShowCaseQuantity(id, type, true);
    }
    else
    {
        SaveProfile(key, balance - total, inventory, cases);
        if (!SyncSnowflakeVault())
            return PLUGIN_HANDLED;
    }
    client_print_color(id, print_team_blue, "^4[Кейсы]^1 «%s»: куплено ^4%d^1, потрачено ^3%d^1 %s.",
                       CASE_TYPES[type][CaseName], count, total, unit);
    return ShowCaseReceipt(id, type, stored + count, available - total);
}

ShowCaseReceipt(id, type, stored, balance)
{
    new title[148], data[16], unit[24];
    CaseCurrency(type, unit, charsmax(unit), true);
    formatex(title, charsmax(title), "\yПокупка · «%s»^n\wВ наличии: \y%d \w| %s: \y%d",
             CASE_TYPES[type][CaseName], stored, unit, balance);
    new menu = CreateWinterMenu(title, "SelectCaseReceipt");
    new const labels[][] = {"\yОткрыть этот тип", "\wКупить ещё", "\wМои кейсы"};
    for (new action; action < sizeof labels; action++)
    {
        formatex(data, charsmax(data), "%d %d", type, action);
        menu_additem(menu, labels[action], data);
    }
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCaseReceipt(id, menu, item)
{
    new type, action;
    if (!ReadCaseQuantity(menu, item, type, action))
        return PLUGIN_HANDLED;
    if (action == 2)
        return ShowCaseStorage(id, CASE_TYPES[type][CaseEvent]);
    return ShowCaseQuantity(id, type, action == 1);
}

bool:CommitTokenCaseInventory(const key[], type, delta, const queue[], const inventory[GIFT_COLLECTION_SIZE])
{
    new counts[TOKEN_CASE_SLOTS], count = TokenCaseSkinCount(type);
    for (new slot; slot < count; slot++)
        counts[slot] = inventory[TokenCaseSkin(type, slot)];
    return incom_tokens_case_commit_counts(key, type - CASE_TYPE_PALETTE, delta, queue, counts);
}

CaseRewardGroup(skin)
{
    return GiftSkinWeapon(skin) == CASE_WEAPON_BUTTERFLY ? CASE_RARITY_COUNT : GiftSkinRarity(skin);
}

TokenGroupSkins(type, group, skins[5])
{
    new count, slots = TokenCaseSkinCount(type);
    for (new slot; slot < slots; slot++)
    {
        // Keep previously issued AWP skins available in inventories and queued cases.
        if (type == CASE_TYPE_PALETTE && (slot == 0 || slot == 3))
            continue;
        new index = TokenCaseSkin(type, slot);
        if (CaseRewardGroup(index) == group && !CollectionSkinRetired(index))
            skins[count++] = index;
    }
    return count;
}

CaseGroupWeight(type, group)
{
    if (type == CASE_TYPE_PALETTE)
        return PALETTE_WEIGHTS[group];
    return group == CASE_RARITY_COUNT ? CASE_DROP_WEIGHTS[1][CASE_RARITY_LEGENDARY] : CASE_DROP_WEIGHTS[0][group];
}

TokenCaseRoll(type, roll)
{
    for (new group; group <= CASE_RARITY_COUNT; group++)
    {
        new weight = CaseGroupWeight(type, group);
        if (roll < weight)
        {
            new skins[5], count = TokenGroupSkins(type, group, skins);
            return count ? skins[random_num(0, count - 1)] : -1;
        }
        roll -= weight;
    }
    return -1;
}

bool:QueueCaseRewards(type, count, queue[CASE_STOCK_MAX + 1], stored)
{
    for (new i = 0; i < count; i++)
    {
        if (CaseUsesTokens(type))
        {
            new reward = TokenCaseRoll(type, random_num(0, CASE_DROP_ROLL_COUNT - 1));
            if (reward < 0)
                return false;
            queue[stored + i] = CaseSkinCode(type, reward);
            continue;
        }
        new weapon, rarity;
        if (!incom_case_roll(type, weapon, rarity))
            return false;
        queue[stored + i] = CaseSkinCode(type, GiftRollSkin(weapon, rarity));
    }
    queue[stored + count] = 0;
    return true;
}

public OpenCaseQuantity(id, menu, item)
{
    new type, count;
    if (!ReadCaseQuantity(menu, item, type, count) || count == CASE_PURCHASE_MAX)
        return PLUGIN_HANDLED;
    if (count == CASE_VIEW_CONTENTS)
        return ShowCaseContents(id, type);
    if (!count)
        return ShowCaseStorage(id, CASE_TYPES[type][CaseEvent]);
    if (g_Revealing[id])
    {
        client_print_color(id, print_team_red, "^4[Кейсы]^1 Дождись окончания ^3текущей рулетки^1.");
        return PLUGIN_HANDLED;
    }

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    new stored = strlen(cases[type]);
    new bool:fast = count == CASE_OPEN_ALL_FAST;
    new bool:instant = count == CASE_OPEN_INSTANT;
    if (instant)
        count = stored;
    else if (count == CASE_OPEN_ALL || fast)
        count = min(stored, CASE_ROULETTE_MAX);
    if (!count || stored < count)
        return ShowCaseStorage(id, CASE_TYPES[type][CaseEvent]);

    new bool:tokens = CaseUsesTokens(type);
    if (tokens)
        balance = incom_tokens_balance(key);
    new originalBalance = balance;
    if (!DeliverStoredCases(id, type, count, cases[type], stored, balance, inventory, LoadAutoSellMask(key)))
        return PLUGIN_HANDLED;
    if (tokens)
    {
        if (!CommitTokenCaseInventory(key, type, balance - originalBalance, cases[type], inventory))
            return PLUGIN_HANDLED;
    }
    else
    {
        SaveProfile(key, balance, inventory, cases);
        if (!SyncSnowflakeVault())
            return PLUGIN_HANDLED;
    }
    RememberCaseSkins(id, key, count);
    new legendary, knives, groups[CASE_STOCK_MAX];
    for (new i; i < count; i++)
    {
        new reward = g_RevealReward[id][i];
        groups[i] = CaseRewardGroup(reward);
        if (GiftSkinRarity(reward) == CASE_RARITY_LEGENDARY)
            legendary++;
        if (GiftSkinWeapon(reward) == CASE_WEAPON_BUTTERFLY)
            knives++;
    }
    if (!incom_case_stats_record_openings(id, count, tokens ? 0 : balance - originalBalance,
        tokens ? balance - originalBalance : 0, legendary, knives,
        g_RevealReward[id], groups, g_RevealCredit[id], tokens))
        log_amx("Could not save case history after saving the inventory (player slot %d, %d cases)", id, count);
    g_RevealCount[id] = count;
    g_RevealFast[id] = fast;
    StartCaseReveal(id, type, balance, instant);
    return PLUGIN_HANDLED;
}

#define AUTO_SELL_DEFAULT ((1 << CASE_RARITY_LEGENDARY) - 1)
#define AUTO_SELL_GROUPS (CASE_RARITY_COUNT + 1)

LoadAutoSellMask(const key[])
{
    new vaultKey[56], value[12];
    formatex(vaultKey, charsmax(vaultKey), "autosell:%s", key);
    if (!nvault_get(g_Vault, vaultKey, value, charsmax(value)))
        return AUTO_SELL_DEFAULT;
    return str_to_num(value) & ((1 << AUTO_SELL_GROUPS) - 1);
}

bool:DeliverStoredCases(id, type, count, queue[CASE_STOCK_MAX + 1], stored, &balance,
                        inventory[GIFT_COLLECTION_SIZE], autoSellMask)
{
    new bool:tokens = CaseUsesTokens(type);
    for (new i = 0; i < count; i++)
    {
        new reward = CaseStoredSkin(type, queue[i]);
        if (reward < 0)
            return false;
        if (!tokens && GiftSkinWeapon(reward) == CASE_WEAPON_BUTTERFLY)
        {
            new replacement = ReplacedLegendaryKnifeVariant(GiftSkinVariant(reward));
            if (replacement >= 0)
                reward = GiftVariantIndex(CASE_WEAPON_BUTTERFLY, replacement);
            else if (GiftSkinRarity(reward) < CASE_RARITY_LEGENDARY)
            {
                new position = CaseFirearm(type, 1) < 0 ? 0 : random_num(0, 1);
                reward = GiftRollSkin(CaseFirearm(type, position), CASE_RARITY_EPIC);
            }
        }
        g_RevealReward[id][i] = reward;
        g_RevealCredit[id][i] = 0;
        if (inventory[reward] && (autoSellMask & (1 << CaseRewardGroup(reward))))
        {
            new sale = SkinValue(type, reward);
            new limit = tokens ? incom_tokens_limit() : GIFT_MAX_BALANCE;
            new credit = min(sale, max(0, limit - balance));
            if (credit > 0)
            {
                g_RevealCredit[id][i] = credit;
                balance += credit;
                continue;
            }
        }
        if (inventory[reward] >= GIFT_MAX_BALANCE)
        {
            client_print_color(id, print_team_red, "^4[Кейсы]^1 Достигнут лимит копий скина ^3%s^1.", g_SkinNames[reward]);
            return false;
        }
        inventory[reward]++;
    }

    for (new i = 0; i <= stored - count; i++)
        queue[i] = queue[i + count];
    return true;
}

CaseFillerSkin(caseId)
{
    new roll = random_num(0, CASE_DROP_ROLL_COUNT - 1);
    if (CaseUsesTokens(caseId))
        return TokenCaseRoll(caseId, roll);
    new weapon, rarity;
    return CaseDropResolve(caseId, roll, weapon, rarity) ? GiftRollSkin(weapon, rarity) : -1;
}

bool:GetCaseMotdUrl(url[], size)
{
    get_pcvar_string(g_CaseMotdUrl, url, size);
    trim(url);
    if (!url[0])
    {
        get_cvar_string("sv_downloadurl", url, size);
        trim(url);
        if (!url[0] || strlen(url) > size - 25)
            return false;
        if (url[strlen(url) - 1] != '/')
            add(url, size, "/");
        add(url, size, "motd/newyear/index.html");
    }
    return (equali(url, "http://", 7) || equali(url, "https://", 8)) && contain(url, "#") < 0;
}

bool:ShowCaseScene(id, caseId, balance)
{
    new url[256];
    if (!GetCaseMotdUrl(url, charsmax(url)))
        return false;

    new packet[CASE_ROULETTE_MAX + 1], sold[(CASE_ROULETTE_MAX + 4) / 5 + 1], filler[CASE_MOTD_ITEMS + 1];
    new epic[sizeof CASE_ALPHABET], legendary[sizeof CASE_ALPHABET], epicCount, legendaryCount;
    new epicWeight, legendaryWeight;
    if (CaseUsesTokens(caseId))
    {
        new knives[5];
        legendaryCount = TokenGroupSkins(caseId, CASE_RARITY_COUNT, knives);
        for (new i; i < legendaryCount; i++)
            legendary[i] = CaseSkinCode(caseId, knives[i]);
        legendaryWeight = CaseGroupWeight(caseId, CASE_RARITY_COUNT);
    }
    else
    {
        for (new variant; variant < GiftVariantCount(CASE_WEAPON_BUTTERFLY); variant++)
        {
            new skin = GiftVariantIndex(CASE_WEAPON_BUTTERFLY, variant);
            if (CollectionSkinRetired(skin))
                continue;
            new rarity = GiftSkinRarity(skin);
            if (rarity == CASE_RARITY_EPIC)
                epic[epicCount++] = CaseSkinCode(caseId, skin);
            else if (rarity == CASE_RARITY_LEGENDARY)
                legendary[legendaryCount++] = CaseSkinCode(caseId, skin);
        }
        epicWeight = CaseDropWeight(caseId, CASE_WEAPON_BUTTERFLY, CASE_RARITY_EPIC);
        legendaryWeight = CaseDropWeight(caseId, CASE_WEAPON_BUTTERFLY, CASE_RARITY_LEGENDARY);
    }
    // A bit per sale plus one price per rarity keeps large batches inside the MOTD URL limit.
    new prices[CASE_RARITY_COUNT + 1], partialIndex, partialCredit, mask;
    for (new i; i < g_RevealCount[id]; i++)
    {
        new reward = g_RevealReward[id][i], credit = g_RevealCredit[id][i], bit = i % 5;
        packet[i] = CaseSkinCode(caseId, reward);
        if (credit)
        {
            new group = CaseRewardGroup(reward);
            mask |= 1 << bit;
            if (!prices[group])
                prices[group] = credit;
            else if (prices[group] != credit)
            {
                // At most the sale that fills the wallet can have a reduced payout.
                partialIndex = i + 1;
                partialCredit = credit;
            }
        }
        if (bit == 4 || i + 1 == g_RevealCount[id])
        {
            sold[i / 5] = CASE_ALPHABET[mask];
            mask = 0;
        }
    }
    for (new i; i < CASE_MOTD_ITEMS; i++)
    {
        new skin;
        do
        {
            skin = CaseFillerSkin(caseId);
            if (skin < 0)
                return false;
        } while (GiftSkinWeapon(skin) == CASE_WEAPON_BUTTERFLY);
        filler[i] = CaseSkinCode(caseId, skin);
    }
    new address[768];
    new length = formatex(address, charsmax(address), "%s%ccaseview=28&turn=%d-%d#!~%s;%s;%d;%d;%d;%d;%d;%s;%s;%d;%d;%d~%s;%d,%d,%d,%d,%d;%d;%d",
             url, contain(url, "?") >= 0 ? '&' : '?', get_systime(), ++g_CaseSceneSerial,
             packet, filler, CASE_MOTD_START, CASE_MOTD_TARGET, balance, CASE_MOTD_SPIN_MS, caseId,
             epic, legendary, epicWeight, legendaryWeight, g_RevealFast[id] ? 1 : 0,
             sold, prices[0], prices[1], prices[2], prices[3], prices[4], partialIndex, partialCredit);
    if (length > 510)
        return false;
    show_motd(id, address, CASE_TYPES[caseId][CaseName]);
    return true;
}

ShowBulkCaseSummary(id, caseId)
{
    new url[256];
    if (!GetCaseMotdUrl(url, charsmax(url)))
        return;

    new kept[GIFT_COLLECTION_SIZE], proceeds, sold, featured, featuredRank = -1;
    for (new i; i < g_RevealCount[id]; i++)
    {
        new skin = g_RevealReward[id][i], credit = g_RevealCredit[id][i];
        new rank = CaseRewardGroup(skin);
        if (rank > featuredRank)
        {
            featured = skin;
            featuredRank = rank;
        }
        if (credit > 0)
        {
            proceeds += credit;
            sold++;
        }
        else
            kept[skin]++;
    }

    // Two digits for the catalog ID, two for the number of kept copies.
    new packet[GIFT_COLLECTION_SIZE * 4 + 1], offset;
    new base = sizeof CASE_ALPHABET - 1;
    for (new skin; skin < sizeof kept; skin++)
    {
        if (!kept[skin])
            continue;
        packet[offset++] = CASE_ALPHABET[skin / base];
        packet[offset++] = CASE_ALPHABET[skin % base];
        packet[offset++] = CASE_ALPHABET[kept[skin] / base];
        packet[offset++] = CASE_ALPHABET[kept[skin] % base];
    }

    new address[1024];
    new length = formatex(address, charsmax(address), "%s%ccaseview=30&turn=%d-%d#!bulk;%d;%d;%d;%d;%d;%s",
        url, contain(url, "?") >= 0 ? '&' : '?', get_systime(), ++g_CaseSceneSerial,
        caseId, g_RevealCount[id], sold, proceeds, featured, packet);
    if (length <= 510)
        show_motd(id, address, CASE_TYPES[caseId][CaseName]);
}

AnnounceBulkCaseDrops(id)
{
    new legendary, knives;
    for (new i; i < g_RevealCount[id]; i++)
    {
        switch (CaseRewardGroup(g_RevealReward[id][i]))
        {
            case CASE_RARITY_LEGENDARY: legendary++;
            case CASE_RARITY_COUNT: knives++;
        }
    }
    if (legendary || knives)
        client_print_color(0, print_team_red, "^4[Кейсы]^1 ^3%s^1 открыл ^3%d^1 кейсов. Легендарных: ^4%d^1, ножей: ^4%d^1.",
            g_RevealName[id], g_RevealCount[id], legendary, knives);
}

StartCaseReveal(id, caseId, balance, bool:instant)
{
    g_Revealing[id] = true;
    g_RevealShown[id] = 0;
    get_user_name(id, g_RevealName[id], charsmax(g_RevealName[]));
    if (instant)
    {
        ShowBulkCaseSummary(id, caseId);
        if (g_RevealCount[id] == 1)
            PrintCaseResult(id, 0);
        else
            AnnounceBulkCaseDrops(id);
        g_RevealShown[id] = g_RevealCount[id];
        FinishCaseReveal(id);
        return;
    }
    g_RevealStep[id] = -1;
    g_RevealDeadline[id] = get_gametime() + CASE_BOX_OPEN_TIME + float(CASE_MOTD_SPIN_MS) / 1000.0;
    if (ShowCaseScene(id, caseId, balance))
        set_task(CASE_BOX_OPEN_TIME, "CaseMotdTick", TASK_CASE_REVEAL + id);
    else
        set_task(CASE_BOX_OPEN_TIME + float(CASE_MOTD_SPIN_MS) / 1000.0,
                 "CaseTextResult", TASK_CASE_REVEAL + id);
}

public CaseTextResult(taskId)
{
    new id = taskId - TASK_CASE_REVEAL;
    if (g_Revealing[id] && is_user_connected(id))
        FinishCaseReveal(id);
}

public CaseMotdTick(taskId)
{
    new id = taskId - TASK_CASE_REVEAL;
    if (!g_Revealing[id] || !is_user_connected(id))
        return;

    new Float:remaining = g_RevealDeadline[id] - get_gametime();
    if (remaining <= 0.0)
    {
        if (g_RevealFast[id])
        {
            new batch = min(CASE_FAST_BATCH, g_RevealCount[id] - g_RevealShown[id]);
            for (new i; i < batch; i++)
                PrintCaseResult(id, g_RevealShown[id]++);
            if (g_RevealShown[id] < g_RevealCount[id])
            {
                g_RevealStep[id] = -1;
                g_RevealDeadline[id] = get_gametime() + CASE_RESULT_HOLD + CASE_BOX_OPEN_TIME
                    + float(CASE_MOTD_SPIN_MS) / 1000.0;
                set_task(CASE_RESULT_HOLD + CASE_BOX_OPEN_TIME, "CaseMotdTick", taskId);
            }
            else
                FinishCaseReveal(id);
            return;
        }
        PrintCaseResult(id, g_RevealShown[id]++);
        if (g_RevealShown[id] < g_RevealCount[id])
        {
            g_RevealStep[id] = -1;
            g_RevealDeadline[id] = get_gametime() + CASE_RESULT_HOLD + CASE_BOX_OPEN_TIME
                + float(CASE_MOTD_SPIN_MS) / 1000.0;
            set_task(CASE_RESULT_HOLD + CASE_BOX_OPEN_TIME, "CaseMotdTick", taskId);
            return;
        }
        FinishCaseReveal(id);
        return;
    }

    new Float:duration = float(CASE_MOTD_SPIN_MS) / 1000.0;
    new position = floatround(CaseMotdEase(floatclamp(1.0 - remaining / duration, 0.0, 1.0))
                              * float(CASE_MOTD_TARGET - CASE_MOTD_START));
    if (position != g_RevealStep[id])
    {
        g_RevealStep[id] = position;
        rh_emit_sound2(id, id, CHAN_ITEM, CASE_TICK, 0.65, ATTN_NONE);
    }
    set_task(0.1, "CaseMotdTick", taskId);
}

FinishCaseReveal(id)
{
    g_Revealing[id] = false;
    for (new i = g_RevealShown[id]; i < g_RevealCount[id]; i++)
        PrintCaseResult(id, i);
    if (g_RevealCount[id] > 1)
    {
        new credits, sold;
        for (new i; i < g_RevealCount[id]; i++)
        {
            credits += g_RevealCredit[id][i];
            if (g_RevealCredit[id][i] > 0)
                sold++;
        }
        if (sold)
        {
            new currency[16];
            FormatCurrencyLabel(g_RevealReward[id][0], currency, charsmax(currency));
            client_print_color(id, print_team_blue,
                "^4[Кейсы]^1 Открыто ^3%d^1, в инвентарь ^3%d^1. Автопродажа ^4+%d^1 %s.",
                g_RevealCount[id], g_RevealCount[id] - sold, credits, currency);
        }
        else
            client_print_color(id, print_team_blue, "^4[Кейсы]^1 Добавлено скинов в инвентарь ^3%d^1.", g_RevealCount[id]);
    }
    g_RevealCount[id] = 0;
}

PrintCaseResult(id, i)
{
    new reward = g_RevealReward[id][i];
    AnnounceCaseDrop(id, reward);
    if (g_RevealCount[id] == 1)
    {
        new rarity = GiftSkinRarity(reward), weaponName[24];
        SkinWeaponLabel(reward, weaponName, charsmax(weaponName));
        new sale[64];
        if (g_RevealCredit[id][i])
            formatex(sale, charsmax(sale), " · Дубликат ^4+%d^1.", g_RevealCredit[id][i]);
        else
            copy(sale, charsmax(sale), " · Добавлено в инвентарь.");
        client_print_color(id, WinterRarityColor(rarity), "^4[Кейсы]^1 #%d ^3[%s]^1 %s · ^4%s^1%s",
                           i + 1, RARITY_NAMES[rarity], weaponName, g_SkinNames[reward], sale);
    }
}

AnnounceCaseDrop(id, reward)
{
    new rarity = GiftSkinRarity(reward);
    if (!CaseRevealIsPublic(rarity, GiftSkinWeapon(reward)))
        return;

    new weaponName[24];
    SkinWeaponLabel(reward, weaponName, charsmax(weaponName));
    new players[MAX_PLAYERS], count;
    get_players(players, count, "ch");
    for (new i = 0; i < count; i++)
    {
        if (players[i] == id)
            continue;
        client_print_color(players[i], WinterRarityColor(rarity),
                       "^4[%s]^1 ^4%s^1 получил ^3[%s]^1 %s · ^4%s^1.",
                       reward >= GIFT_WINTER_SKINS ? "Палитра" : "Новый год", g_RevealName[id], RARITY_NAMES[rarity], weaponName, g_SkinNames[reward]);
    }
}

WinterRarityColor(rarity)
{
    new const colors[CASE_RARITY_COUNT] = {print_team_grey, print_team_blue, print_team_blue, print_team_red};
    return colors[rarity];
}

SkinWeaponLabel(index, label[], size)
{
    new weapon = GiftSkinWeapon(index);
    if (weapon == CASE_WEAPON_BUTTERFLY)
    {
        new variant = GiftSkinVariant(index);
        new family = index < GIFT_WINTER_SKINS ? variant / 8 : (variant == GIFT_KNIFE_VARIANTS ? 0 : 2);
        if (IsHeritageSkin(index))
            family = HERITAGE_SKINS[index - HERITAGE_FIRST_SKIN][HeritageKnifeFamily];
        copy(label, size, KNIFE_NAMES[family]);
    }
    else
        copy(label, size, WEAPON_NAMES[weapon]);
}

// ===== Universal skin upgrade =====

enum
{
    UPGRADE_CURRENCY_SNOWFLAKES,
    UPGRADE_CURRENCY_TOKENS
};

// The single place that maps a collection skin to its wager currency. New case groups
// plug in here together with InventorySaleValue and the profile ownership they share.
UpgradeSkinCurrency(skin)
{
    return skin >= GIFT_WINTER_SKINS ? UPGRADE_CURRENCY_TOKENS : UPGRADE_CURRENCY_SNOWFLAKES;
}

ResetUpgradeState(id)
{
    remove_task(TASK_UPGRADE_REVEAL + id);
    g_Upgrading[id] = false;
    g_UpgradeCurrency[id] = -1;
    g_UpgradeWeapon[id] = -1;
    g_UpgradeSkin[id] = -1;
    g_UpgradeMultiplier[id] = -1;
    g_UpgradeStake[id] = 0;
    g_UpgradeWin[id] = 0;
    g_UpgradeResult[id] = 0;
}

UpgradeOwnsSkin(const inventory[GIFT_COLLECTION_SIZE], skin)
{
    return inventory[skin] != 0;
}

UpgradeBalanceRoom(currency, const key[], balance)
{
    if (currency == UPGRADE_CURRENCY_TOKENS)
        return max(0, incom_tokens_limit() - incom_tokens_balance(key));
    return max(0, GIFT_MAX_BALANCE - balance);
}

UpgradeCurrencyUnit(currency, label[], length)
{
    copy(label, length, currency == UPGRADE_CURRENCY_TOKENS ? "жетонов" : "снежинок");
}

// Full payout (stake * multiplier) rounded in the player's favour, minus the kept skin.
UpgradeWinAmount(stake, index)
{
    return ScaleRewardRoundedUp(stake, UPGRADE_MULTIPLIERS[index] - 100, 100);
}

UpgradeMultiplierLabel(index, label[], length)
{
    new mult = UPGRADE_MULTIPLIERS[index];
    if (mult % 100 == 0)
        formatex(label, length, "x%d", mult / 100);
    else
        formatex(label, length, "x%d.%d", mult / 100, mult % 100 / 10);
}

UpgradeChanceLabel(index, label[], length)
{
    new weight = UPGRADE_WIN_WEIGHTS[index];
    if (weight % 100 == 0)
        formatex(label, length, "%d%%", weight / 100);
    else
        formatex(label, length, "%d.%02d%%", weight / 100, weight % 100);
}

public ShowUpgradeWeapons(id)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);

    g_UpgradeCurrency[id] = -1;
    g_UpgradeWeapon[id] = -1;
    g_UpgradeSkin[id] = -1;
    new title[96];
    formatex(title, charsmax(title), "\yАпгрейд скина^n\wСнежинки: \y%d \w| Жетоны: \y%d",
             balance, incom_tokens_balance(key));
    new menu = CreateWinterMenu(title, "SelectUpgradeWeapon");
    menu_setprop(menu, MPROP_PERPAGE, 6);
    new info[5], count;
    for (new weapon = 0; weapon < sizeof SKIN_WEAPONS; weapon++)
    {
        for (new variant; variant < CollectionVariantCount(weapon); variant++)
        {
            if (UpgradeOwnsSkin(inventory, CollectionVariantIndex(weapon, variant)))
            {
                num_to_str(weapon, info, charsmax(info));
                menu_additem(menu, WEAPON_NAMES[weapon], info);
                count++;
                break;
            }
        }
    }
    if (!count)
        menu_addtext2(menu, "Нет скинов для апгрейда.");
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectUpgradeWeapon(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return OpenCaseMenu(id);
    return ShowUpgradeSkins(id, str_to_num(info));
}

public ShowUpgradeSkins(id, weapon)
{
    if (weapon < 0 || weapon >= sizeof SKIN_WEAPONS)
        return ShowUpgradeWeapons(id);
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    g_UpgradeWeapon[id] = weapon;

    new title[112];
    formatex(title, charsmax(title), "\yАпгрейд · %s^n\wСнежинки: \y%d \w| Жетоны: \y%d",
             WEAPON_NAMES[weapon], balance, incom_tokens_balance(key));
    new menu = CreateWinterMenu(title, "SelectUpgradeSkin");
    menu_setprop(menu, MPROP_PERPAGE, weapon == CASE_WEAPON_BUTTERFLY ? 3 : 4);
    new const colors[CASE_RARITY_COUNT][] = {"\d", "\w", "\r", "\y"};
    new name[168], info[8], unit[12], count;
    for (new tier = CASE_RARITY_COUNT - 1; tier >= 0; tier--)
    {
        for (new variant; variant < CollectionVariantCount(weapon); variant++)
        {
            new skin = CollectionVariantIndex(weapon, variant), rarity = GiftSkinRarity(skin);
            if (rarity != tier || !UpgradeOwnsSkin(inventory, skin))
                continue;
            new label[24];
            SkinWeaponLabel(skin, label, charsmax(label));
            UpgradeCurrencyUnit(UpgradeSkinCurrency(skin), unit, charsmax(unit));
            formatex(name, charsmax(name), "%s[%s]\w %s%s%s%s \y· %d %s",
                     colors[rarity], RARITY_NAMES[rarity], label, label[0] ? " · " : "",
                     g_SkinNames[skin], CollectionSkinRetired(skin) ? " \d[Архив]" : "",
                     InventorySaleValue(skin), unit);
            AppendSkinCopies(name, charsmax(name), inventory[skin]);
            num_to_str(skin, info, charsmax(info));
            menu_additem(menu, name, info);
            count++;
        }
    }
    if (!count)
    {
        menu_destroy(menu);
        return ShowUpgradeWeapons(id);
    }
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectUpgradeSkin(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid || equal(info, "back"))
        return ShowUpgradeWeapons(id);

    new skin = str_to_num(info);
    if (skin < 0 || skin >= GIFT_COLLECTION_SIZE)
        return ShowUpgradeSkins(id, g_UpgradeWeapon[id]);
    g_UpgradeSkin[id] = skin;
    g_UpgradeCurrency[id] = UpgradeSkinCurrency(skin);
    return ShowUpgradeMultipliers(id);
}

public ShowUpgradeMultipliers(id)
{
    new skin = g_UpgradeSkin[id], currency = g_UpgradeCurrency[id];
    if (skin < 0 || skin >= GIFT_COLLECTION_SIZE || currency < UPGRADE_CURRENCY_SNOWFLAKES
        || currency > UPGRADE_CURRENCY_TOKENS)
        return ShowUpgradeWeapons(id);
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    if (!UpgradeOwnsSkin(inventory, skin))
        return ShowUpgradeSkins(id, g_UpgradeWeapon[id]);

    new stake = InventorySaleValue(skin);
    if (stake <= 0)
        return ShowUpgradeSkins(id, g_UpgradeWeapon[id]);
    g_UpgradeStake[id] = stake;
    new room = UpgradeBalanceRoom(currency, key, balance);

    new title[168], unit[12], label[24];
    UpgradeCurrencyUnit(currency, unit, charsmax(unit));
    SkinWeaponLabel(skin, label, charsmax(label));
    formatex(title, charsmax(title), "\yАпгрейд · %s%s%s^n\wСтавка: \y%d %s \w| Баланс: \y%d %s",
             label, label[0] ? " · " : "", g_SkinNames[skin], stake, unit,
             currency == UPGRADE_CURRENCY_TOKENS ? incom_tokens_balance(key) : balance, unit);
    new menu = CreateWinterMenu(title, "SelectUpgradeMultiplier");
    new data[8], item[96], chance[12], multLabel[8];
    for (new i; i < UPGRADE_MULTIPLIER_COUNT; i++)
    {
        new win = UpgradeWinAmount(stake, i);
        UpgradeMultiplierLabel(i, multLabel, charsmax(multLabel));
        UpgradeChanceLabel(i, chance, charsmax(chance));
        num_to_str(UPGRADE_MULTIPLIERS[i], data, charsmax(data));
        if (win <= room)
            formatex(item, charsmax(item), "\w%s \d· \y%s \d→ \y+%d %s", multLabel, chance, win, unit);
        else
            formatex(item, charsmax(item), "\d%s · %s → +%d %s (нет места)", multLabel, chance, win, unit);
        menu_additem(menu, item, data);
    }
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectUpgradeMultiplier(id, menu, item)
{
    new data[8], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, data, charsmax(data), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(data, "back"))
        return ShowUpgradeSkins(id, g_UpgradeWeapon[id]);

    new mult = str_to_num(data), index = -1;
    for (new i; i < UPGRADE_MULTIPLIER_COUNT; i++)
    {
        if (UPGRADE_MULTIPLIERS[i] == mult)
        {
            index = i;
            break;
        }
    }
    if (index < 0)
        return PLUGIN_HANDLED;
    return TryInventoryUpgrade(id, index, false);
}

bool:NeedsProtectedSkinConfirmation(skin)
{
    return skin >= 0 && skin < GIFT_COLLECTION_SIZE
        && (GiftSkinWeapon(skin) == CASE_WEAPON_BUTTERFLY || GiftSkinRarity(skin) == CASE_RARITY_LEGENDARY);
}

ShowUpgradeConfirmation(id, skin, currency, stake, index)
{
    new title[240], label[24], unit[12], multiplier[8], chance[12], info[20];
    g_UpgradeStake[id] = stake;
    SkinWeaponLabel(skin, label, charsmax(label));
    UpgradeCurrencyUnit(currency, unit, charsmax(unit));
    UpgradeMultiplierLabel(index, multiplier, charsmax(multiplier));
    UpgradeChanceLabel(index, chance, charsmax(chance));
    formatex(title, charsmax(title),
             "\yПодтверждение апгрейда^n\w%s%s%s^nСтавка: \y%d %s^n\wМножитель: \y%s \w| Шанс: \y%s^n\rПри неудаче скин будет потерян.",
             label, label[0] ? " · " : "", g_SkinNames[skin], stake, unit, multiplier, chance);
    formatex(info, charsmax(info), "%d %d", skin, index);
    new menu = CreateWinterMenu(title, "SelectUpgradeConfirmation");
    menu_additem(menu, "\wНазад", "back");
    if (index == 1)
        menu_addblank2(menu);
    menu_additem(menu, "\yЗапустить апгрейд", info);
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectUpgradeConfirmation(id, menu, item)
{
    new info[20], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowUpgradeMultipliers(id);

    new separator = contain(info, " ");
    if (separator < 0 || str_to_num(info) != g_UpgradeSkin[id])
        return ShowUpgradeMultipliers(id);
    new index = str_to_num(info[separator + 1]);
    if (index < 0 || index >= UPGRADE_MULTIPLIER_COUNT)
        return ShowUpgradeMultipliers(id);
    return TryInventoryUpgrade(id, index, true);
}

TryInventoryUpgrade(id, index, bool:confirmed)
{
    if (g_Upgrading[id])
    {
        client_print_color(id, print_team_red, "^4[Апгрейд]^1 Дождись окончания ^3текущей рулетки^1.");
        return PLUGIN_HANDLED;
    }

    new skin = g_UpgradeSkin[id], currency = g_UpgradeCurrency[id];
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)) || skin < 0 || skin >= GIFT_COLLECTION_SIZE)
        return ShowUpgradeWeapons(id);
    LoadProfile(key, balance, inventory, cases);
    if (!UpgradeOwnsSkin(inventory, skin))
    {
        client_print_color(id, print_team_red, "^4[Апгрейд]^1 Этого скина больше нет в инвентаре.");
        return ShowUpgradeSkins(id, g_UpgradeWeapon[id]);
    }

    new stake = InventorySaleValue(skin);
    if (stake <= 0)
        return ShowUpgradeMultipliers(id);
    new win = UpgradeWinAmount(stake, index);
    if (win > UpgradeBalanceRoom(currency, key, balance))
        return ShowUpgradeMultipliers(id);
    if (NeedsProtectedSkinConfirmation(skin) && (!confirmed || stake != g_UpgradeStake[id]))
        return ShowUpgradeConfirmation(id, skin, currency, stake, index);

    new bool:success = random_num(0, 9999) < UPGRADE_WIN_WEIGHTS[index];
    if (currency == UPGRADE_CURRENCY_TOKENS)
    {
        new type = IsHeritageSkin(skin) ? CASE_TYPE_HERITAGE : CASE_TYPE_PALETTE;
        if (!success)
            inventory[skin]--;
        if (!CommitTokenCaseInventory(key, type, success ? win : 0, cases[type], inventory))
        {
            client_print_color(id, print_team_red, "^4[Апгрейд]^1 Не удалось сохранить результат. Попробуй ещё раз.");
            return ShowUpgradeMultipliers(id);
        }
        if (success)
            balance = incom_tokens_balance(key);
    }
    else
    {
        if (success)
            balance = GiftAddBalance(balance, win);
        else
            inventory[skin]--;
        SaveProfile(key, balance, inventory, cases);
    }
    if (!SyncInventoryChange(id, key, skin, inventory[skin], currency == UPGRADE_CURRENCY_SNOWFLAKES))
        return PLUGIN_HANDLED;

    if (success && !incom_case_stats_add(id, 0, currency == UPGRADE_CURRENCY_SNOWFLAKES ? win : 0,
                                         currency == UPGRADE_CURRENCY_TOKENS ? win : 0, 0, 0, true))
        log_amx("Could not save upgrade statistics after saving the inventory (player slot %d)", id);

    g_UpgradeMultiplier[id] = index;
    g_UpgradeStake[id] = stake;
    g_UpgradeWin[id] = win;
    g_UpgradeResult[id] = success;
    g_UpgradeBalance[id] = balance;
    StartUpgradeReveal(id);
    return PLUGIN_HANDLED;
}

// The roll is decided and saved before the MOTD opens; the page only replays the outcome.
StartUpgradeReveal(id)
{
    // The win zone straddles the bottom of the wheel: 40% spans 20% left, 20% right.
    new sector = 360 * UPGRADE_WIN_WEIGHTS[g_UpgradeMultiplier[id]] / 10000;
    new target;
    if (g_UpgradeResult[id])
        target = 180 - sector / 2 + sector * 12 / 100 + random_num(0, sector * 76 / 100);
    else
    {
        new rest = 360 - sector;
        target = 180 + sector / 2 + rest * 12 / 100 + random_num(0, rest * 76 / 100);
    }
    g_UpgradeSector[id] = sector;
    g_UpgradeTargetDeg[id] = target;
    g_UpgradeTotalDeg[id] = UPGRADE_FULL_TURNS * 360 + target;
    g_Upgrading[id] = true;
    g_UpgradeStep[id] = -1;
    g_UpgradeDeadline[id] = get_gametime() + UPGRADE_LANDING_TIME + float(UPGRADE_SPIN_MS) / 1000.0;
    if (ShowUpgradeScene(id))
        set_task(0.1, "UpgradeMotdTick", TASK_UPGRADE_REVEAL + id);
    else
        set_task(UPGRADE_LANDING_TIME + float(UPGRADE_SPIN_MS) / 1000.0,
                 "UpgradeTextResult", TASK_UPGRADE_REVEAL + id);
}

bool:ShowUpgradeScene(id)
{
    new url[256], address[511];
    if (!GetCaseMotdUrl(url, charsmax(url)))
        return false;
    // Only the outcome and the win-chance wedge travel to the page; it picks its own
    // random stop point inside the outcome sector so the spin always looks surprising.
    formatex(address, charsmax(address),
             "%s%cupgradeview=1&turn=%d-%d#!upgrade;%d;%d;%d;%d;%d;%d;%d;%d;%d",
             url, contain(url, "?") >= 0 ? '&' : '?', get_systime(), ++g_CaseSceneSerial,
             g_UpgradeSkin[id], g_UpgradeStake[id], UPGRADE_MULTIPLIERS[g_UpgradeMultiplier[id]],
             g_UpgradeResult[id], g_UpgradeWin[id], g_UpgradeBalance[id], UPGRADE_SPIN_MS,
             g_UpgradeSector[id], g_UpgradeCurrency[id] == UPGRADE_CURRENCY_TOKENS);
    show_motd(id, address, "Апгрейд скина");
    return true;
}

public UpgradeTextResult(taskId)
{
    new id = taskId - TASK_UPGRADE_REVEAL;
    if (g_Upgrading[id] && is_user_connected(id))
        FinishUpgradeReveal(id);
}

public UpgradeMotdTick(taskId)
{
    new id = taskId - TASK_UPGRADE_REVEAL;
    if (!g_Upgrading[id] || !is_user_connected(id))
        return;

    new Float:remaining = g_UpgradeDeadline[id] - get_gametime();
    if (remaining <= 0.0)
    {
        FinishUpgradeReveal(id);
        return;
    }

    new Float:duration = float(UPGRADE_SPIN_MS) / 1000.0;
    new position = floatround(UpgradeEase(floatclamp(1.0 - remaining / duration, 0.0, 1.0))
                              * float(g_UpgradeTotalDeg[id]));
    if (position / UPGRADE_TICK_DEG != g_UpgradeStep[id])
    {
        g_UpgradeStep[id] = position / UPGRADE_TICK_DEG;
        rh_emit_sound2(id, id, CHAN_ITEM, CASE_TICK, 0.65, ATTN_NONE);
    }
    set_task(0.1, "UpgradeMotdTick", taskId);
}

FinishUpgradeReveal(id)
{
    g_Upgrading[id] = false;
    PrintUpgradeResult(id);
}

PrintUpgradeResult(id)
{
    new skin = g_UpgradeSkin[id];
    if (skin < 0 || skin >= GIFT_COLLECTION_SIZE)
        return;
    new label[24], unit[12];
    SkinWeaponLabel(skin, label, charsmax(label));
    UpgradeCurrencyUnit(UpgradeSkinCurrency(skin), unit, charsmax(unit));
    if (g_UpgradeResult[id])
        client_print_color(id, WinterRarityColor(GiftSkinRarity(skin)),
                           "^4[Апгрейд]^1 Получилось! ^3[%s]^1 %s%s%s → ^4+%d^1 %s. Баланс: ^3%d^1.",
                           RARITY_NAMES[GiftSkinRarity(skin)], label, label[0] ? " · " : "",
                           g_SkinNames[skin], g_UpgradeWin[id], unit, g_UpgradeBalance[id]);
    else
        client_print_color(id, print_team_red,
                           "^4[Апгрейд]^1 Не получилось. Ставка ^3[%s]^1 %s%s%s ^1(%d %s) потеряна.",
                           RARITY_NAMES[GiftSkinRarity(skin)], label, label[0] ? " · " : "",
                           g_SkinNames[skin], g_UpgradeStake[id], unit);
}

public ShowCollection(id)
{

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);

    LoadProfile(key, balance, inventory, cases);
    new title[148];
    formatex(title, charsmax(title), "\yМои скины^n\wСнежинки: \y%d \w| Жетоны: \y%d",
             balance, incom_tokens_balance(key));
    new menu = CreateWinterMenu(title, "SelectCollectionAction");
    menu_setprop(menu, MPROP_PERPAGE, 0);
    menu_additem(menu, "\wПосмотреть инвентарь \d· фильтры и предпросмотр", "inventory");
    menu_additem(menu, "\wЭкипировать", "equip");
    menu_additem(menu, "\wПродать", "sell");
    menu_additem(menu, "\wПередать", "transfer");
    menu_additem(menu, "\wНастройки", "settings");
    menu_additem(menu, "\wКонвертация валюты", "convert");
    menu_additem(menu, "\dКейсы", "cases");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectCollectionAction(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "cases"))
        return OpenCaseMenu(id);
    if (equal(info, "inventory") || equal(info, "equip"))
    {
        g_InventoryPreview[id] = equal(info, "inventory") != 0;
        return ShowEquipWeapons(id);
    }
    if (equal(info, "sell"))
        return ShowSellMode(id);
    if (equal(info, "settings"))
        return ShowSkinSettings(id);
    if (equal(info, "transfer"))
        return ShowInventoryWeapons(id, INVENTORY_ACTION_TRANSFER);
    if (equal(info, "convert"))
    {
        g_ConvertFrom[id] = CONVERT_FROM_SKINS;
        return ShowConvertMenu(id);
    }
    return ShowCollection(id);
}

ShowSkinSettings(id)
{
    new menu = CreateWinterMenu("\yНастройки инвентаря", "SelectSkinSettings");
    menu_additem(menu, "\wАвтопродажа дубликатов", "auto");
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectSkinSettings(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    return equal(info, "auto") ? ShowAutoSellSettings(id) : ShowCollection(id);
}

ShowAutoSellSettings(id)
{
    new key[40];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    new menu = CreateWinterMenu("\yАвтопродажа дубликатов", "SelectAutoSellSetting");
    menu_setprop(menu, MPROP_PERPAGE, 0);
    new const labels[AUTO_SELL_GROUPS][] = {"Обычные", "Редкие", "Эпические", "Легендарное оружие", "Ножи"};
    new mask = LoadAutoSellMask(key), item[80], info[4];
    for (new group; group < AUTO_SELL_GROUPS; group++)
    {
        formatex(item, charsmax(item), "\w%s \d· \y%s", labels[group], (mask & (1 << group)) ? "Продавать" : "Сохранять");
        num_to_str(group, info, charsmax(info));
        menu_additem(menu, item, info);
    }
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectAutoSellSetting(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowSkinSettings(id);

    new key[40], vaultKey[56], value[12], group = str_to_num(info);
    if (group < 0 || group >= AUTO_SELL_GROUPS || !GetPlayerKey(id, key, charsmax(key)))
        return ShowCollection(id);
    formatex(vaultKey, charsmax(vaultKey), "autosell:%s", key);
    num_to_str(LoadAutoSellMask(key) ^ (1 << group), value, charsmax(value));
    nvault_set(g_Vault, vaultKey, value);
    if (!SyncSnowflakeVault())
        return PLUGIN_HANDLED;
    return ShowAutoSellSettings(id);
}

ShowSellMode(id)
{
    new menu = CreateWinterMenu("\yПродажа скинов", "SelectSellMode");
    menu_additem(menu, "\yБыстрая продажа \d· выбор сразу продаёт копию", "quick");
    menu_additem(menu, "\wПродажа с подтверждением", "confirm");
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectSellMode(id, menu, item)
{
    new info[12], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowCollection(id);
    return ShowInventoryWeapons(id, equal(info, "quick") ? INVENTORY_ACTION_QUICK_SELL : INVENTORY_ACTION_SELL);
}

// Equipping lives in its own weapon list so the root /skins menu stays compact.
ShowEquipWeapons(id)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);

    LoadProfile(key, balance, inventory, cases);
    new menu = CreateWinterMenu(g_InventoryPreview[id] ? "\yИнвентарь^n\wВыбери оружие" : "\yЭкипировка^n\wВыбери оружие", "SelectEquipWeapon");
    menu_setprop(menu, MPROP_PERPAGE, 0);
    new info[5], count;
    for (new weapon = 0; weapon < sizeof SKIN_WEAPONS; weapon++)
    {
        for (new variant = 0; variant < CollectionVariantCount(weapon); variant++)
        {
            if (!inventory[CollectionVariantIndex(weapon, variant)])
                continue;
            num_to_str(weapon, info, charsmax(info));
            menu_additem(menu, WEAPON_NAMES[weapon], info);
            count++;
            break;
        }
    }
    if (!count)
        menu_addtext2(menu, "Открой кейс, чтобы получить первый скин.");
    menu_additem(menu, "\wОбщая галерея", "gallery");
    menu_additem(menu, "\dНазад", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectEquipWeapon(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowCollection(id);
    if (equal(info, "gallery"))
        return ShowSkinInventory(id);
    return ShowCollectionWeapon(id, str_to_num(info));
}

ShowInventoryWeapons(id, action)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance;
    new cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    g_InventoryAction[id] = action;
    g_InventoryWeapon[id] = -1;
    g_InventorySkin[id] = -1;
    g_InventoryTarget[id] = 0;

    new title[64];
    formatex(title, charsmax(title), "\y%s скина^n\wВыбери оружие", action == INVENTORY_ACTION_TRANSFER ? "Передача" : "Продажа");
    new menu = CreateWinterMenu(title, "SelectInventoryWeapon");
    menu_setprop(menu, MPROP_PERPAGE, 6);
    new info[5], count;
    for (new weapon = 0; weapon < sizeof SKIN_WEAPONS; weapon++)
    {
        for (new variant; variant < CollectionVariantCount(weapon); variant++)
        {
            if (!inventory[CollectionVariantIndex(weapon, variant)])
                continue;
            num_to_str(weapon, info, charsmax(info));
            menu_additem(menu, WEAPON_NAMES[weapon], info);
            count++;
            break;
        }
    }
    menu_additem(menu, "\dНазад", "back");
    if (!count)
        menu_addtext2(menu, "В инвентаре пока нет скинов.");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectInventoryWeapon(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowCollection(id);

    g_InventoryWeapon[id] = str_to_num(info);
    return ShowInventorySkins(id, g_InventoryWeapon[id]);
}

ShowInventorySkins(id, weapon)
{
    if (weapon < 0 || weapon >= sizeof SKIN_WEAPONS)
        return ShowInventoryWeapons(id, g_InventoryAction[id]);
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);
    LoadSelections(id);

    new title[144], action = g_InventoryAction[id], view = g_InventoryView[id];
    formatex(title, charsmax(title), "\y%s · %s^n\w%s", action == INVENTORY_ACTION_TRANSFER ? "Передать"
             : action == INVENTORY_ACTION_QUICK_SELL ? "Быстрая продажа" : "Продать", WEAPON_NAMES[weapon], INVENTORY_VIEW_NAMES[view]);
    new menu = CreateWinterMenu(title, "SelectInventorySkin");
    menu_additem(menu, "\wФильтр и сортировка", "filter");
    new tokenBalance = action == INVENTORY_ACTION_TRANSFER ? 0 : incom_tokens_balance(key);
    new ordered[GIFT_COLLECTION_SIZE], count = BuildInventorySkinList(id, key, weapon, view, inventory, ordered);
    new name[176], info[20];
    for (new i; i < count; i++)
    {
        new skin = ordered[i];
        FormatInventorySkin(id, skin, inventory[skin], name, charsmax(name));
        if (action != INVENTORY_ACTION_TRANSFER)
        {
            new proceeds = SkinSaleProceeds(skin, skin < GIFT_WINTER_SKINS ? balance : tokenBalance);
            new offset = strlen(name), currency[16];
            FormatCurrencyLabel(skin, currency, charsmax(currency));
            formatex(name[offset], charsmax(name) - offset, " \y· %d %s", proceeds, currency);
            formatex(info, charsmax(info), "%d %d", skin, proceeds);
        }
        else
            num_to_str(skin, info, charsmax(info));
        menu_additem(menu, name, info);
    }
    return DisplayInventoryPage(id, menu, action, weapon, count);
}

public SelectInventorySkin(id, menu, item)
{
    new info[20], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowInventoryWeapons(id, g_InventoryAction[id]);
    SaveInventoryPage(id, item);
    if (equal(info, "filter"))
        return ShowInventoryViewMenu(id);

    new skin = str_to_num(info);
    if (skin < 0 || skin >= GIFT_COLLECTION_SIZE)
        return ShowInventoryWeapons(id, g_InventoryAction[id]);
    g_InventorySkin[id] = skin;
    if (g_InventoryAction[id] == INVENTORY_ACTION_TRANSFER)
    {
        g_InventoryTargetPage[id] = 0;
        return ShowTransferTargets(id);
    }
    if (g_InventoryAction[id] == INVENTORY_ACTION_SELL)
        return ShowSellConfirmation(id);
    if (g_InventoryAction[id] == INVENTORY_ACTION_QUICK_SELL)
    {
        if (NeedsProtectedSkinConfirmation(skin))
            return ShowSellConfirmation(id, true);
        new separator = contain(info, " ");
        if (separator < 0)
            return ShowInventorySkins(id, g_InventoryWeapon[id]);
        g_InventoryQuote[id] = str_to_num(info[separator + 1]);
        return SellInventorySkin(id);
    }
    return ShowCollection(id);
}

ShowSellConfirmation(id, bool:finalCheck = false)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance;
    new cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)) || g_InventorySkin[id] < 0 || g_InventorySkin[id] >= GIFT_COLLECTION_SIZE)
        return ShowCollection(id);
    LoadProfile(key, balance, inventory, cases);
    new skin = g_InventorySkin[id];
    if (!inventory[skin])
        return ShowInventorySkins(id, g_InventoryWeapon[id]);

    new currency[16];
    FormatCurrencyLabel(skin, currency, charsmax(currency));
    new proceeds = SkinSaleProceeds(skin, skin < GIFT_WINTER_SKINS ? balance : incom_tokens_balance(key));
    g_InventoryQuote[id] = proceeds;
    new label[24], title[192];
    new rarity = GiftSkinRarity(skin);
    new const rarityColors[CASE_RARITY_COUNT][] = {"\d", "\w", "\r", "\y"};
    SkinWeaponLabel(skin, label, charsmax(label));
    formatex(title, charsmax(title), "\y%s^n\w%s[%s]\w %s%s%s^n\wНачислится: \y%d %s",
             finalCheck ? "Окончательное подтверждение продажи" : "Продать скин?",
             rarityColors[rarity], RARITY_NAMES[rarity], label, label[0] ? " · " : "",
             g_SkinNames[skin], proceeds, currency);
    new menu = CreateWinterMenu(title, "SelectSellConfirmation");
    if (finalCheck)
    {
        menu_additem(menu, "\wНазад", "back");
        if (g_InventoryAction[id] == INVENTORY_ACTION_QUICK_SELL)
            for (new i; i < 3; i++)
                menu_addblank2(menu);
    }
    menu_additem(menu, proceeds > 0 ? "\yПодтвердить продажу" : "\dБаланс достиг лимита",
                 proceeds > 0 ? (finalCheck ? "apply" : "confirm") : "blocked");
    if (!finalCheck)
        menu_additem(menu, "\wОтмена", "cancel");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectSellConfirmation(id, menu, item)
{
    new info[16], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "apply") || (equal(info, "confirm") && !NeedsProtectedSkinConfirmation(g_InventorySkin[id])))
        return SellInventorySkin(id);
    if (equal(info, "confirm"))
        return ShowSellConfirmation(id, true);
    if (equal(info, "back") && g_InventoryAction[id] == INVENTORY_ACTION_SELL)
        return ShowSellConfirmation(id);
    return ShowInventorySkins(id, g_InventoryWeapon[id]);
}

SkinSaleProceeds(skin, balance)
{
    new limit = skin < GIFT_WINTER_SKINS ? GIFT_MAX_BALANCE : incom_tokens_limit();
    return min(InventorySaleValue(skin), max(0, limit - balance));
}

SellInventorySkin(id)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance;
    new cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1], skin = g_InventorySkin[id];
    if (skin < 0 || skin >= GIFT_COLLECTION_SIZE || !GetPlayerKey(id, key, charsmax(key)))
        return ShowCollection(id);
    LoadProfile(key, balance, inventory, cases);
    if (!inventory[skin])
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Этого скина больше нет в инвентаре.");
        return ShowInventorySkins(id, g_InventoryWeapon[id]);
    }

    new bool:tokens = skin >= GIFT_WINTER_SKINS;
    new proceeds = SkinSaleProceeds(skin, tokens ? incom_tokens_balance(key) : balance);
    if (proceeds <= 0)
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Нельзя продать: нет доступного начисления.");
        return ShowInventorySkins(id, g_InventoryWeapon[id]);
    }
    if (proceeds != g_InventoryQuote[id])
    {
        client_print_color(id, print_team_grey, "^4[Скины]^1 Сумма изменилась. Проверь новую цену.");
        if (g_InventoryAction[id] == INVENTORY_ACTION_SELL)
            return ShowSellConfirmation(id);
        return ShowInventorySkins(id, g_InventoryWeapon[id]);
    }

    inventory[skin]--;
    if (tokens)
    {
        new type = IsHeritageSkin(skin) ? CASE_TYPE_HERITAGE : CASE_TYPE_PALETTE;
        if (!CommitTokenCaseInventory(key, type, proceeds, cases[type], inventory))
        {
            client_print_color(id, print_team_red, "^4[Скины]^1 Не удалось сохранить продажу. Попробуй ещё раз.");
            return ShowInventorySkins(id, g_InventoryWeapon[id]);
        }
    }
    else
        SaveProfile(key, balance + proceeds, inventory, cases);

    if (!SyncInventoryChange(id, key, skin, inventory[skin], !tokens))
        return PLUGIN_HANDLED;
    if (!incom_case_stats_add(id, 0, tokens ? 0 : proceeds, tokens ? proceeds : 0, 0, 0, true))
        log_amx("Could not save sale statistics after saving the inventory (player slot %d)", id);

    new currency[16];
    FormatCurrencyLabel(skin, currency, charsmax(currency));
    client_print_color(id, WinterRarityColor(GiftSkinRarity(skin)), "^4[Скины]^1 Продан ^3[%s]^1 %s · ^4%d^1 %s.",
                       RARITY_NAMES[GiftSkinRarity(skin)], g_SkinNames[skin], proceeds, currency);
    return ShowInventorySkins(id, g_InventoryWeapon[id]);
}

ShowTransferTargets(id)
{
    new title[80];
    formatex(title, charsmax(title), "\yПередать скин^n\wВыбери игрока");
    new menu = CreateWinterMenu(title, "SelectTransferTarget");
    menu_setprop(menu, MPROP_PERPAGE, 6);
    new key[40], info[16], name[MAX_NAME_LENGTH], count;
    for (new target = 1; target <= MaxClients; target++)
    {
        if (target == id || !is_user_connected(target) || is_user_bot(target) || is_user_hltv(target)
            || !GetPlayerKey(target, key, charsmax(key)))
            continue;
        get_user_name(target, name, charsmax(name));
        num_to_str(get_user_userid(target), info, charsmax(info));
        menu_additem(menu, name, info);
        count++;
    }
    menu_additem(menu, "\dНазад", "back");
    if (!count)
        menu_addtext2(menu, "Нет других авторизованных игроков на сервере.");
    g_InventoryTargetPage[id] = min(g_InventoryTargetPage[id], count / 6);
    menu_display(id, menu, g_InventoryTargetPage[id]);
    return PLUGIN_HANDLED;
}

public SelectTransferTarget(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowInventorySkins(id, g_InventoryWeapon[id]);

    g_InventoryTargetPage[id] = item / 6;
    g_InventoryTarget[id] = str_to_num(info);
    if (!FindConnectedUserId(g_InventoryTarget[id]))
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Игрок уже отключился.");
        return ShowTransferTargets(id);
    }
    return ShowTransferConfirmation(id);
}

ShowTransferConfirmation(id, bool:finalCheck = false)
{
    new target = FindConnectedUserId(g_InventoryTarget[id]);
    new skin = g_InventorySkin[id], targetName[MAX_NAME_LENGTH], label[24], title[192];
    if (!target || skin < 0 || skin >= GIFT_COLLECTION_SIZE)
        return ShowTransferTargets(id);
    get_user_name(target, targetName, charsmax(targetName));
    SkinWeaponLabel(skin, label, charsmax(label));
    new rarity = GiftSkinRarity(skin);
    new const rarityColors[CASE_RARITY_COUNT][] = {"\d", "\w", "\r", "\y"};
    formatex(title, charsmax(title), "\y%s^n\w%s[%s]\w %s%s%s^n\wПолучатель: \y%s",
             finalCheck ? "Окончательное подтверждение передачи" : "Передать скин?",
             rarityColors[rarity], RARITY_NAMES[rarity],
             label, label[0] ? " · " : "", g_SkinNames[skin], targetName);
    new menu = CreateWinterMenu(title, "SelectTransferConfirmation");
    if (finalCheck)
        menu_additem(menu, "\wНазад", "back");
    menu_additem(menu, "\yПодтвердить передачу", finalCheck ? "apply" : "confirm");
    menu_additem(menu, "\wОтмена", "cancel");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectTransferConfirmation(id, menu, item)
{
    new info[16], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "cancel"))
        return ShowInventorySkins(id, g_InventoryWeapon[id]);
    if (equal(info, "back"))
        return ShowTransferConfirmation(id);
    if (equal(info, "confirm") && NeedsProtectedSkinConfirmation(g_InventorySkin[id]))
        return ShowTransferConfirmation(id, true);
    if (!equal(info, "confirm") && !equal(info, "apply"))
        return ShowTransferTargets(id);

    new sourceKey[40], targetKey[40], sourceInventory[GIFT_COLLECTION_SIZE], targetInventory[GIFT_COLLECTION_SIZE];
    new sourceBalance, targetBalance, sourceCases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    new targetCases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    new target = FindConnectedUserId(g_InventoryTarget[id]);
    new skin = g_InventorySkin[id];
    if (skin < 0 || skin >= GIFT_COLLECTION_SIZE || !target
        || !GetPlayerKey(id, sourceKey, charsmax(sourceKey)) || !GetPlayerKey(target, targetKey, charsmax(targetKey)))
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Передача отменена: игрок отключился или не авторизован.");
        return ShowTransferTargets(id);
    }
    LoadProfile(sourceKey, sourceBalance, sourceInventory, sourceCases);
    LoadProfile(targetKey, targetBalance, targetInventory, targetCases);
    if (!sourceInventory[skin])
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Этого скина больше нет в инвентаре.");
        return ShowInventorySkins(id, g_InventoryWeapon[id]);
    }
    if (equal(sourceKey, targetKey))
        return ShowTransferTargets(id);
    if (targetInventory[skin] >= GIFT_MAX_BALANCE)
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 У получателя уже максимум копий этого скина.");
        return ShowTransferTargets(id);
    }

    sourceInventory[skin]--;
    targetInventory[skin]++;
    if (skin < GIFT_WINTER_SKINS)
    {
        SaveProfile(targetKey, targetBalance, targetInventory, targetCases);
        SaveProfile(sourceKey, sourceBalance, sourceInventory, sourceCases);
    }
    else
    {
        new type = IsHeritageSkin(skin) ? CASE_TYPE_HERITAGE : CASE_TYPE_PALETTE;
        if (!incom_tokens_case_transfer_skin(sourceKey, targetKey, type - CASE_TYPE_PALETTE, TokenCaseSlot(type, skin)))
        {
            client_print_color(id, print_team_red, "^4[Скины]^1 Передача не завершена, попробуй ещё раз.");
            return ShowTransferTargets(id);
        }
    }
    if (!SyncInventoryChange(id, sourceKey, skin, sourceInventory[skin], skin < GIFT_WINTER_SKINS))
        return PLUGIN_HANDLED;
    new senderName[MAX_NAME_LENGTH], targetName[MAX_NAME_LENGTH], label[24];
    get_user_name(id, senderName, charsmax(senderName));
    get_user_name(target, targetName, charsmax(targetName));
    SkinWeaponLabel(skin, label, charsmax(label));
    client_print_color(id, WinterRarityColor(GiftSkinRarity(skin)), "^4[Скины]^1 Ты передал игроку ^3%s^1 скин ^3[%s]^1 %s%s%s.",
                       targetName, RARITY_NAMES[GiftSkinRarity(skin)], label, label[0] ? " · " : "", g_SkinNames[skin]);
    client_print_color(target, WinterRarityColor(GiftSkinRarity(skin)), "^4[Скины]^1 Игрок ^3%s^1 передал тебе скин ^3[%s]^1 %s%s%s.",
                       senderName, RARITY_NAMES[GiftSkinRarity(skin)], label, label[0] ? " · " : "", g_SkinNames[skin]);
    return ShowInventorySkins(id, g_InventoryWeapon[id]);
}

public NativeInventoryPrices(plugin, params)
{
    if (g_Vault == INVALID_HANDLE || get_param(2) != GIFT_COLLECTION_SIZE)
        return false;
    new Float:prices[GIFT_COLLECTION_SIZE], Float:tokenPerSnowflake = 100.0 / float(ExchangeRateHundredth());
    for (new skin; skin < sizeof prices; skin++)
    {
        prices[skin] = float(InventorySaleValue(skin));
        if (skin < GIFT_WINTER_SKINS)
            prices[skin] *= tokenPerSnowflake;
    }
    set_array_f(1, prices, sizeof prices);
    return true;
}

public Float:NativeInventoryValue(plugin, params)
{
    new key[40], balance, inventory[GIFT_COLLECTION_SIZE], cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    new mostValuableSkin = -1;
    if (params >= 4)
        set_param_byref(4, mostValuableSkin);
    if (g_Vault == INVALID_HANDLE || get_param(3) != GIFT_COLLECTION_SIZE)
        return 0.0;
    get_string(1, key, charsmax(key));
    LoadProfile(key, balance, inventory, cases, false);

    new Float:prices[GIFT_COLLECTION_SIZE], Float:total;
    get_array_f(2, prices, sizeof prices);
    for (new skin; skin < sizeof inventory; skin++)
        if (inventory[skin])
        {
            total += prices[skin];
            if (mostValuableSkin < 0 || prices[skin] > prices[mostValuableSkin])
                mostValuableSkin = skin;
        }
    if (params >= 4 && mostValuableSkin >= 0)
        set_param_byref(4, mostValuableSkin);
    return total;
}

InventorySaleValue(skin)
{
    new weapon = GiftSkinWeapon(skin);
    if (skin >= GIFT_WINTER_SKINS)
    {
        new type = IsHeritageSkin(skin) ? CASE_TYPE_HERITAGE : CASE_TYPE_PALETTE;
        return SkinValue(type, skin);
    }
    new caseId = CASE_TYPE_CT;
    if (weapon == CASE_WEAPON_AK47 || weapon == CASE_WEAPON_GLOCK)
        caseId = CASE_TYPE_T;
    else if (weapon == CASE_WEAPON_AWP || weapon == CASE_WEAPON_DEAGLE)
        caseId = CASE_TYPE_SNIPER;
    return SkinValue(caseId, skin);
}

FindConnectedUserId(userId)
{
    if (!userId)
        return 0;
    for (new player = 1; player <= MaxClients; player++)
        if (is_user_connected(player) && get_user_userid(player) == userId)
            return player;
    return 0;
}

FormatCurrencyLabel(skin, label[], length)
{
    copy(label, length, skin < GIFT_WINTER_SKINS ? "снежинок" : "жетонов");
}

bool:SyncInventoryChange(id, const key[], skin, copies, bool:snowflakeProfile)
{
    new bool:selectionCleared;
    if (!copies)
    {
        selectionCleared = ClearRemovedSkinSelection(id, key, skin);
        RemoveRecentSkin(id, key, skin);
    }
    return !(snowflakeProfile || selectionCleared) || SyncSnowflakeVault();
}

bool:ClearRemovedSkinSelection(id, const key[], skin)
{
    if (!LoadSelections(id))
        return false;
    new weapon = GiftSkinWeapon(skin), selected = g_Selected[id][weapon] - 1;
    if (selected < 0 || CollectionVariantIndex(weapon, selected) != skin)
        return false;
    g_Selected[id][weapon] = 0;
    new vaultKey[56], record[CASE_WEAPON_BUTTERFLY + 2];
    formatex(vaultKey, charsmax(vaultKey), "equip:%s", key);
    for (new i = 0; i < sizeof g_Selected[]; i++)
        record[i] = '0' + g_Selected[id][i];
    record[sizeof g_Selected[]] = 0;
    nvault_set(g_Vault, vaultKey, record);
    if (is_user_alive(id) && get_user_weapon(id) == SKIN_WEAPONS[weapon])
        ApplySkin(id, SKIN_WEAPONS[weapon]);
    return true;
}

CaseCodeDigit(code)
{
    return code >= '0' && code <= '9' ? code - '0'
        : (code >= 'a' && code <= 'z' ? code - 'a' + 10 : code - 'A' + 36);
}

AppendSkinCopies(label[], size, count)
{
    if (count > 1)
    {
        new length = strlen(label);
        formatex(label[length], size - length, " \y×%d", count);
    }
}

public ShowSkinInventory(id)
{
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return ShowBalance(id);
    LoadProfile(key, balance, inventory, cases);

    new url[256], address[511], payload[320], length;
    if (!GetCaseMotdUrl(url, charsmax(url)))
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Страница инвентаря временно недоступна.");
        return PLUGIN_HANDLED;
    }
    for (new rarity = CASE_RARITY_COMMON; rarity <= CASE_RARITY_LEGENDARY; rarity++)
        for (new weapon = 0; weapon < CASE_WEAPON_BUTTERFLY; weapon++)
            for (new variant; variant < CollectionVariantCount(weapon); variant++)
            {
                new skin = CollectionVariantIndex(weapon, variant);
                if (!inventory[skin] || GiftSkinRarity(skin) != rarity)
                    continue;
                if (length + 2 >= charsmax(payload))
                    break;
                payload[length++] = CASE_ALPHABET[skin / (sizeof CASE_ALPHABET - 1)];
                payload[length++] = CASE_ALPHABET[skin % (sizeof CASE_ALPHABET - 1)];
            }
    for (new variant; variant < CollectionVariantCount(CASE_WEAPON_BUTTERFLY); variant++)
    {
        new skin = CollectionVariantIndex(CASE_WEAPON_BUTTERFLY, variant);
        if (!inventory[skin])
            continue;
        if (length + 2 >= charsmax(payload))
            break;
        payload[length++] = CASE_ALPHABET[skin / (sizeof CASE_ALPHABET - 1)];
        payload[length++] = CASE_ALPHABET[skin % (sizeof CASE_ALPHABET - 1)];
    }
    payload[length] = 0;
    if (strlen(url) + length + 40 > charsmax(address))
        return ShowLargeSkinInventory(id);
    length = formatex(address, charsmax(address), "%s%ccontentview=3&view=%d#!inventory;%s",
                      url, contain(url, "?") >= 0 ? '&' : '?', ++g_CaseSceneSerial, payload);
    new base = sizeof CASE_ALPHABET - 1, appended;
    for (new i; payload[i]; i += 2)
    {
        new skin = CaseCodeDigit(payload[i]) * base + CaseCodeDigit(payload[i + 1]);
        if (inventory[skin] < 2)
            continue;
        new entry[12];
        new written = formatex(entry, charsmax(entry), "%c%c%c%d", appended ? ',' : ';', payload[i], payload[i + 1], inventory[skin]);
        if (length + written > charsmax(address))
            return ShowLargeSkinInventory(id);
        copy(address[length], charsmax(address) - length, entry);
        length += written;
        appended++;
    }
    show_motd(id, address, "Инвентарь скинов");
    return PLUGIN_HANDLED;
}

ShowLargeSkinInventory(id)
{
    client_print_color(id, print_team_grey, "^4[Скины]^1 Полный инвентарь открыт в игровом меню.");
    return ShowEquipWeapons(id);
}

ShowCollectionWeapon(id, weapon)
{
    if (weapon < 0 || weapon >= sizeof SKIN_WEAPONS)
        return ShowEquipWeapons(id);
    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return PLUGIN_HANDLED;
    LoadProfile(key, balance, inventory, cases);
    LoadSelections(id);
    g_InventoryAction[id] = INVENTORY_ACTION_EQUIP;
    g_InventoryWeapon[id] = weapon;

    new title[164], view = g_InventoryView[id];
    formatex(title, charsmax(title), "\y%s · %s^n\w%s", g_InventoryPreview[id] ? "Предпросмотр" : "Экипировка",
             WEAPON_NAMES[weapon], INVENTORY_VIEW_NAMES[view]);
    new menu = CreateWinterMenu(title, "SelectCollectionSkin");
    menu_additem(menu, "Фильтр, сортировка и предпросмотр", "filter");
    new ordered[GIFT_COLLECTION_SIZE], count = BuildInventorySkinList(id, key, weapon, view, inventory, ordered);
    new name[176], info[5];
    for (new i; i < count; i++)
    {
        new skin = ordered[i];
        FormatInventorySkin(id, skin, inventory[skin], name, charsmax(name));
        num_to_str(skin, info, charsmax(info));
        menu_additem(menu, name, info);
    }
    return DisplayInventoryPage(id, menu, INVENTORY_ACTION_EQUIP, weapon, count);
}

public SelectCollectionSkin(id, menu, item)
{
    new info[8], access, callback;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info), .callback = callback);
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowEquipWeapons(id);
    SaveInventoryPage(id, item);
    if (equal(info, "filter"))
        return ShowInventoryViewMenu(id);

    new key[40], inventory[GIFT_COLLECTION_SIZE], balance, cases[sizeof CASE_TYPES][CASE_STOCK_MAX + 1];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return PLUGIN_HANDLED;

    new index = str_to_num(info);
    if (index < 0 || index >= GIFT_COLLECTION_SIZE)
        return PLUGIN_HANDLED;
    LoadProfile(key, balance, inventory, cases);
    if (!inventory[index])
        return ShowCollectionWeapon(id, GiftSkinWeapon(index));
    if (g_InventoryPreview[id])
    {
        PreviewInventorySkin(id, index, inventory[index]);
        return ShowCollectionWeapon(id, GiftSkinWeapon(index));
    }
    if (CollectionSkinRetired(index))
    {
        client_print_color(id, print_team_grey, "^4[Скины]^1 Этот скин в архиве и сейчас недоступен для экипировки.");
        return ShowCollectionWeapon(id, GiftSkinWeapon(index));
    }

    LoadSelections(id);
    new weapon = GiftSkinWeapon(index), rarity = GiftSkinRarity(index), variant = GiftSkinVariant(index);
    new bool:removing = g_Selected[id][weapon] == variant + 1;
    g_Selected[id][weapon] = removing ? 0 : variant + 1;
    new vaultKey[56], record[CASE_WEAPON_BUTTERFLY + 2];
    formatex(vaultKey, charsmax(vaultKey), "equip:%s", key);
    for (new i = 0; i < sizeof g_Selected[]; i++)
        record[i] = '0' + g_Selected[id][i];
    nvault_set(g_Vault, vaultKey, record);

    if (is_user_alive(id) && get_user_weapon(id) == SKIN_WEAPONS[weapon])
        ApplySkin(id, SKIN_WEAPONS[weapon]);
    new label[24];
    SkinWeaponLabel(index, label, charsmax(label));
    client_print_color(id, WinterRarityColor(rarity), "^4[Скины]^1 %s ^3[%s]^1 %s · ^4%s^1.",
                       removing ? "Снят" : "Экипирован", RARITY_NAMES[rarity], label, g_SkinNames[index]);
    return ShowCollectionWeapon(id, weapon);
}

InventoryItemsPerPage(weapon)
{
    return weapon == CASE_WEAPON_BUTTERFLY ? 3 : 4;
}

SaveInventoryPage(id, item)
{
    new weapon = g_InventoryWeapon[id], action = g_InventoryAction[id];
    g_InventoryPage[id][action][weapon] = item / InventoryItemsPerPage(weapon);
}

DisplayInventoryPage(id, menu, action, weapon, count)
{
    new perPage = InventoryItemsPerPage(weapon);
    menu_setprop(menu, MPROP_PERPAGE, perPage);
    menu_additem(menu, "\dК выбору оружия", "back");
    if (!count)
        menu_addtext2(menu, "По этому фильтру скинов нет.");
    new page = min(g_InventoryPage[id][action][weapon], (menu_items(menu) - 1) / perPage);
    g_InventoryPage[id][action][weapon] = page;
    menu_display(id, menu, page);
    return PLUGIN_HANDLED;
}

ShowInventoryViewMenu(id)
{
    new menu = CreateWinterMenu("\yНастроить список скинов", "SelectInventoryView");
    new label[96], info[8];
    for (new view; view < sizeof INVENTORY_VIEW_NAMES; view++)
    {
        formatex(label, charsmax(label), "%s%s", INVENTORY_VIEW_NAMES[view], g_InventoryView[id] == view ? " \y[Выбрано]" : "");
        num_to_str(view, info, charsmax(info));
        menu_additem(menu, label, info);
    }
    if (g_InventoryAction[id] == INVENTORY_ACTION_EQUIP)
    {
        formatex(label, charsmax(label), "При выборе скина: \y%s", g_InventoryPreview[id] ? "Предпросмотр" : "Экипировка");
        menu_additem(menu, label, "preview");
    }
    menu_additem(menu, "\wК списку", "back");
    menu_display(id, menu);
    return PLUGIN_HANDLED;
}

public SelectInventoryView(id, menu, item)
{
    new info[8], access;
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;

    new action = g_InventoryAction[id], weapon = g_InventoryWeapon[id];
    if (equal(info, "preview"))
        g_InventoryPreview[id] = !g_InventoryPreview[id];
    else if (!equal(info, "back"))
    {
        new view = str_to_num(info);
        if (view != g_InventoryView[id])
        {
            g_InventoryView[id] = view;
            for (new i; i < INVENTORY_ACTION_COUNT; i++)
                arrayset(g_InventoryPage[id][i], 0, sizeof SKIN_WEAPONS);
        }
    }
    return action == INVENTORY_ACTION_EQUIP ? ShowCollectionWeapon(id, weapon) : ShowInventorySkins(id, weapon);
}

FormatInventorySkin(id, skin, copies, label[], length)
{
    new const colors[CASE_RARITY_COUNT][] = {"\d", "\w", "\r", "\y"};
    new rarity = GiftSkinRarity(skin), weapon = GiftSkinWeapon(skin), name[24];
    if (weapon == CASE_WEAPON_BUTTERFLY)
        SkinWeaponLabel(skin, name, charsmax(name));
    new bool:equipped = g_Selected[id][weapon] == GiftSkinVariant(skin) + 1;
    formatex(label, length, "%s[%s]\w %s%s%s%s", colors[rarity], RARITY_NAMES[rarity],
        name, name[0] ? " · " : "", g_SkinNames[skin],
        CollectionSkinRetired(skin) ? " \d[Архив]" : equipped ? " \y[Экип.]" : "");
    new offset = strlen(label);
    formatex(label[offset], length - offset, " \y×%d", copies);
}

BuildInventorySkinList(id, const key[], weapon, view, const inventory[GIFT_COLLECTION_SIZE], ordered[GIFT_COLLECTION_SIZE])
{
    new count;
    if (view == INVENTORY_RECENT)
    {
        new recent[RECENT_SKIN_LIMIT], total = LoadRecentSkins(id, key, recent);
        for (new i; i < total; i++)
            if (inventory[recent[i]] > 0 && GiftSkinWeapon(recent[i]) == weapon)
                ordered[count++] = recent[i];
        return count;
    }

    new bool:sortByCopies = view == INVENTORY_BY_COPIES || view == INVENTORY_DUPLICATES;
    new minimumCopies = view == INVENTORY_DUPLICATES ? 2 : 1;
    for (new tier = CASE_RARITY_COUNT - 1; tier >= 0; tier--)
        for (new variant; variant < CollectionVariantCount(weapon); variant++)
        {
            new skin = CollectionVariantIndex(weapon, variant);
            if (inventory[skin] < minimumCopies || GiftSkinRarity(skin) != tier)
                continue;
            new at = count++;
            while (sortByCopies && at > 0 && inventory[ordered[at - 1]] < inventory[skin])
            {
                ordered[at] = ordered[at - 1];
                at--;
            }
            ordered[at] = skin;
        }
    return count;
}

LoadRecentSkins(id, const key[], recent[RECENT_SKIN_LIMIT])
{
    new vaultKey[56], record[2 * RECENT_SKIN_LIMIT + 1];
    formatex(vaultKey, charsmax(vaultKey), "recent_skins:%s", key);
    new length = nvault_get(g_Vault, vaultKey, record, charsmax(record));
    new count, base = sizeof CASE_ALPHABET - 1;
    if (!length)
    {
        // Seed older accounts with the kept drops available in case history.
        new history[RECENT_SKIN_LIMIT], total = incom_case_stats_recent_skins(id, history, sizeof history);
        for (new i; i < total; i++)
            if (history[i] >= 0 && history[i] < GIFT_COLLECTION_SIZE)
                count = AppendRecentSkin(recent, count, GiftSkinReplacement(history[i]));
        SaveRecentSkins(key, recent, count);
        return count;
    }
    for (new i; i + 1 < length; i += 2)
    {
        new high = CaseCodeDigit(record[i]), low = CaseCodeDigit(record[i + 1]);
        if (high < 0 || high >= base || low < 0 || low >= base
            || CASE_ALPHABET[high] != record[i] || CASE_ALPHABET[low] != record[i + 1])
            continue;
        new skin = high * base + low;
        if (skin < GIFT_COLLECTION_SIZE)
            count = AppendRecentSkin(recent, count, GiftSkinReplacement(skin));
    }
    return count;
}

AppendRecentSkin(recent[RECENT_SKIN_LIMIT], count, skin)
{
    if (count >= RECENT_SKIN_LIMIT)
        return count;
    for (new i; i < count; i++)
        if (recent[i] == skin)
            return count;
    recent[count] = skin;
    return count + 1;
}

SaveRecentSkins(const key[], const recent[RECENT_SKIN_LIMIT], count)
{
    new vaultKey[56], record[2 * RECENT_SKIN_LIMIT + 1], base = sizeof CASE_ALPHABET - 1;
    formatex(vaultKey, charsmax(vaultKey), "recent_skins:%s", key);
    for (new i; i < count; i++)
    {
        record[2 * i] = CASE_ALPHABET[recent[i] / base];
        record[2 * i + 1] = CASE_ALPHABET[recent[i] % base];
    }
    if (!count)
        copy(record, charsmax(record), "-");
    else
        record[2 * count] = 0;
    nvault_set(g_Vault, vaultKey, record);
}

RememberCaseSkins(id, const key[], count)
{
    new recent[RECENT_SKIN_LIMIT], total;
    for (new i = count - 1; i >= 0 && total < RECENT_SKIN_LIMIT; i--)
        if (!g_RevealCredit[id][i])
            total = AppendRecentSkin(recent, total, g_RevealReward[id][i]);
    if (!total)
        return;

    new previous[RECENT_SKIN_LIMIT], existing = LoadRecentSkins(id, key, previous);
    for (new i; i < existing && total < RECENT_SKIN_LIMIT; i++)
        total = AppendRecentSkin(recent, total, previous[i]);
    SaveRecentSkins(key, recent, total);
}

RemoveRecentSkin(id, const key[], skin)
{
    new recent[RECENT_SKIN_LIMIT], total = LoadRecentSkins(id, key, recent);
    for (new i; i < total; i++)
    {
        if (recent[i] != skin)
            continue;
        for (new next = i + 1; next < total; next++)
            recent[next - 1] = recent[next];
        SaveRecentSkins(key, recent, total - 1);
        return;
    }
}

PreviewInventorySkin(id, skin, copies)
{
    new url[256], address[511], payload[20], base = sizeof CASE_ALPHABET - 1;
    if (!GetCaseMotdUrl(url, charsmax(url)))
    {
        client_print_color(id, print_team_red, "^4[Скины]^1 Предпросмотр временно недоступен.");
        return;
    }

    new high = CASE_ALPHABET[skin / base], low = CASE_ALPHABET[skin % base];
    if (copies > 1)
        formatex(payload, charsmax(payload), "%c%c;%c%c%d", high, low, high, low, copies);
    else
        formatex(payload, charsmax(payload), "%c%c", high, low);
    formatex(address, charsmax(address), "%s%ccontentview=3&view=%d#!inventory;%s",
        url, contain(url, "?") >= 0 ? '&' : '?', ++g_CaseSceneSerial, payload);
    show_motd(id, address, g_SkinNames[skin]);
}

bool:LoadSelections(id)
{
    if (g_SelectionLoaded[id])
        return true;
    new key[40], vaultKey[56], record[CASE_WEAPON_BUTTERFLY + 2];
    if (!GetPlayerKey(id, key, charsmax(key)))
        return false;
    formatex(vaultKey, charsmax(vaultKey), "equip:%s", key);
    new length = nvault_get(g_Vault, vaultKey, record, charsmax(record));
    if (length)
    {
        new bool:migratedSkins;
        for (new i = 0; i < sizeof g_Selected[] && record[i]; i++)
        {
            new selection = record[i] - '0';
            if (selection >= 1 && selection <= CollectionVariantCount(i))
            {
                new skin = CollectionVariantIndex(i, selection - 1);
                new replacement = GiftSkinReplacement(skin);
                if (replacement != skin)
                {
                    selection = GiftSkinWeapon(replacement) == i ? GiftSkinVariant(replacement) + 1 : 0;
                    record[i] = '0' + selection;
                    migratedSkins = true;
                }
            }
            g_Selected[id][i] = selection >= 1 && selection <= CollectionVariantCount(i) ? selection : 0;
        }
        if (migratedSkins)
            nvault_set(g_Vault, vaultKey, record);
    }
    g_SelectionLoaded[id] = true;
    return true;
}

public ApplyCurrentSkin(id)
{
    ApplySkin(id, read_data(2));
}

ApplySkin(id, weaponId)
{
    if (g_LastSkinWeapon[id] != weaponId)
    {
        ResetSkinFallback(id);
        g_LastSkinWeapon[id] = weaponId;
    }

    new weapon = -1;
    for (new i = 0; i < sizeof SKIN_WEAPONS; i++)
    {
        if (SKIN_WEAPONS[i] == weaponId)
        {
            weapon = i;
            break;
        }
    }
    if (weapon < 0 || !LoadSelections(id))
        return;

    new view[128], player[128];
    pev(id, pev_viewmodel2, view, charsmax(view));
    pev(id, pev_weaponmodel2, player, charsmax(player));
    new bool:isSeasonalView = IsCollectionModel(view);
    new bool:isSeasonalPlayer = IsCollectionModel(player);

    new index = g_Selected[id][weapon] ? CollectionVariantIndex(weapon, g_Selected[id][weapon] - 1) : -1;
    if (index < 0 || CollectionSkinRetired(index) || !g_ModelsAvailable[index])
    {
        if (isSeasonalView && g_OldView[id][0])
            set_pev(id, pev_viewmodel2, g_OldView[id]);
        if (isSeasonalPlayer && g_OldPlayer[id][0])
            set_pev(id, pev_weaponmodel2, g_OldPlayer[id]);
        return;
    }

    if (!isSeasonalView)
        copy(g_OldView[id], charsmax(g_OldView[]), view);
    if (!isSeasonalPlayer)
        copy(g_OldPlayer[id], charsmax(g_OldPlayer[]), player);

    if (!equal(view, g_View[index]))
        set_pev(id, pev_viewmodel2, g_View[index]);
    if (g_Player[index][0] && !equal(player, g_Player[index]))
        set_pev(id, pev_weaponmodel2, g_Player[index]);

}

bool:IsCollectionModel(const model[])
{
    return equal(model, "models/incom/newyear/", 21) != 0
        || equal(model, "models/incom/palette/", 21) != 0
        || equal(model, "models/incom/heritage/", 22) != 0;
}

ResetSkinFallback(id)
{
    g_LastSkinWeapon[id] = 0;
    g_OldView[id][0] = 0;
    g_OldPlayer[id][0] = 0;
}

#include <incom_newyear_quests>
#include <incom_newyear_gift_effects>
