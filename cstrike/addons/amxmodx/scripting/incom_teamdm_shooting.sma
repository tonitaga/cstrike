#include <amxmodx>
#include <fakemeta>
#include <nvault>
#include <map_manager>
#include <reapi>
#include <incom_teamdm_shooting>
#include <incom_teamdm_layout>
#include <incom_spawn_points>
#include <incom_retake>
#include <incom_mode_vote_ui>

enum _:Ballot
{
    BALLOT_NONE,
    BALLOT_MODE,
    BALLOT_MODE_RUNOFF,
    BALLOT_FLAGS,
    BALLOT_POINTS,
    BALLOT_ARMS,
    BALLOT_TEAMGOAL,
    BALLOT_MEATGOAL,
    BALLOT_SPECIAL_SOLO_GOAL,
    BALLOT_SHOOTING
};

new const MODE_NAMES[][] = {"Командный бой", "Захват флага", "Гонка вооружений", "Захват точек", "Мясорубка", "Перехват", "Бомбардировка", "Последний патрон"};
// Same team palette the capture zones and the flag use: gold neutral,
// red Terrorists, blue Counter-Terrorists.
new const TEAM_HUD_COLORS[3][3] = {{240, 216, 118}, {255, 65, 65}, {60, 170, 255}};
new const FLAG_GOALS[] = {10, 15, 20, 30};
new const POINT_GOALS[] = {300, 400, 500};
// Team match lasts until one team lands the voted number of kills.
new const TEAM_GOALS[] = {100, 150, 200};
// Meat match counts every player's kills together against one shared goal.
new const MEAT_GOALS[] = {200, 250, 300};
new const SPECIAL_SOLO_GOALS[] = {150, 200, 250};
new const SHOOTING_NAMES[][] = {"Без ограничений", "Только в голову"};
new const AMMO_NAMES[][] = {"Разрывные", "Обычные"};
new const ARMS_MODE_NAMES[][] = {"Командный бой", "Мясорубка"};
// Arms race order: rifles, snipers, SMGs, shotguns, machine gun, pistols, knife.
new const ARMS_WEAPONS[][] =
{
    "weapon_galil", "weapon_famas", "weapon_ak47", "weapon_m4a1", "weapon_sg552", "weapon_aug",
    "weapon_scout", "weapon_sg550", "weapon_g3sg1", "weapon_awp",
    "weapon_mac10", "weapon_tmp", "weapon_mp5navy", "weapon_ump45", "weapon_p90",
    "weapon_m3", "weapon_xm1014",
    "weapon_m249",
    "weapon_glock18", "weapon_usp", "weapon_p228", "weapon_fiveseven", "weapon_deagle", "weapon_elite",
    "weapon_knife"
};
new const ARMS_LABELS[][] =
{
    "Galil", "FAMAS", "AK-47", "M4A1", "SG 552", "AUG",
    "Scout", "SG 550", "G3SG1", "AWP",
    "MAC-10", "TMP", "MP5", "UMP45", "P90",
    "M3", "XM1014",
    "M249",
    "Glock", "USP", "P228", "Five-SeveN", "Desert Eagle", "Dual Elites",
    "Нож"
};

const KILLS_PER_WEAPON = 2;
const KNIFE_STAGE = sizeof ARMS_WEAPONS - 1;
// Finish stretch widths: match lines blink gold this close to the goal.
const MATCH_BLINK_KILLS = 10;
const MEAT_BLINK_KILLS = 25;
const RESULT_SECONDS = 7;
const TASK_NEXT_MAP = 28160;
const TASK_EXTENSION_RESET = 28161;
const TASK_EXTENDED_MODE_RESTART = 28162;
// One vote slot per possible menu choice across all ballots.
const MAX_BALLOT_CHOICES = 7;
// Winner MOTD row caps: the team table lists every winner, meat keeps a top ten.
const TEAM_STATS_ROWS = 16;
const MEAT_STATS_ROWS = 10;
// Match announcer clips live under docs/announcer.md. One mp3 per mode
// combination (kind + goal + rule), 48 kbps CBR: play length is the file
// size times 8 / 48000.
const TASK_ANNOUNCER = 28200;
const Float:ANNOUNCER_PAD = 0.5;
const Float:ANNOUNCER_MAX_SECONDS = 30.0;
new const ANNOUNCER_DIR[] = "sound/incom/announcer";

new g_TeamDm, g_VoteTime, g_MinPlayers, g_VoteDelay, g_MeatMinSpawns, g_Hud, g_ResultForward, g_MatchResetForward;
new g_ScoreHud[2];
new g_ScreenFade, g_LastCountdown;
new bool:g_VoteDarkened[MAX_PLAYERS + 1], bool:g_SendingVoteFade;
new g_Mode, g_SelectedMode, g_FlagGoal, g_PointsGoal, g_TeamGoal, g_PendingTeamGoal, g_MeatGoal, g_PendingMeatGoal, g_Ballot, g_Menu = -1, g_MenuCallback;
new g_Votes[MAX_PLAYERS + 1], g_Stages[MAX_PLAYERS + 1], g_Kills[MAX_PLAYERS + 1];
new g_ArmsPeak[MAX_PLAYERS + 1];
new bool:g_Granting[MAX_PLAYERS + 1], WeaponIdType:g_WeaponIds[sizeof ARMS_WEAPONS];
new g_ModeChoices[MAX_BALLOT_CHOICES], g_ModeChoiceCount;
new bool:g_HasLayout;
new bool:g_DeMap, bool:g_CsMap, bool:g_DmMap, bool:g_BlockedMap, bool:g_HasSpawns, bool:g_ArmsFfa;
new bool:g_AwpMap, bool:g_PistolAimMap;
new g_SpawnCount, g_FriendlyFire, g_PreviousFriendlyFire, g_FreeForAll, g_PreviousFreeForAll;
new bool:g_FriendlyFireChanged, bool:g_FreeForAllChanged, bool:g_SemiclipOff, bool:g_ModeVoteDone;
new bool:g_FfaEnabledRespawn, bool:g_RevotePending;
new bool:g_DeMeatSetup;
new g_SemiclipDefault;
new bool:g_HeadsOnly, bool:g_PendingHeads, bool:g_ExplosiveAmmo = true, bool:g_PendingExplosive = true;
new bool:g_AmmoMap, bool:g_AwaitingRestart, bool:g_MatchWon;
new Float:g_FragsBefore[MAX_PLAYERS + 1];
new Float:g_ReadyAt, Float:g_PrepareUntil, Float:g_Deadline, Float:g_NextMenu, Float:g_NextHud;
new Float:g_NextAvailability;
const RESULT_LIMIT = 5;
new g_Objectives[MAX_PLAYERS + 1], g_ContributedPoints[MAX_PLAYERS + 1];
enum _:MatchPlayer
{
    MATCH_NAME[MAX_NAME_LENGTH],
    MATCH_AUTH[35],
    MATCH_SLOT,
    MATCH_TEAM,
    MATCH_STAGE,
    MATCH_STAGE_KILLS,
    MATCH_PEAK,
    MATCH_KILLS,
    MATCH_DEATHS,
    MATCH_DAMAGE,
    MATCH_MINE_KILLS,
    MATCH_OBJECTIVES,
    MATCH_POINTS,
    MATCH_ARCHIVED
};
new Trie:g_MatchArchiveIndex;
new Array:g_MatchArchive;
new g_MatchAuth[MAX_PLAYERS + 1][35];
new bool:g_MatchAuthReady[MAX_PLAYERS + 1];
new g_LastMatchTeam[MAX_PLAYERS + 1];
new g_ObjectiveScore[3];
// Per-match scoreboard feeding the winner MOTD: kills, deaths and damage.
new g_TeamKills[3], g_WinTeam, g_MeatTotalKills;
new g_MatchKills[MAX_PLAYERS + 1], g_MatchDeaths[MAX_PLAYERS + 1], g_MatchDamage[MAX_PLAYERS + 1];
new g_MatchMineKills[MAX_PLAYERS + 1];
new const GIFT_MINE_CLASS[] = "incom_newyear_gift";
// Winner MOTD grows past the stock 1536 constant on full teams: keep room
// for every row, AMXX show_motd chunks long pages on its own.
new g_WinnerMotd[4096], g_NextMap[32];
new bool:g_MapIntermission;
new Float:g_ResultUntil;
new bool:g_PreserveMapClock;
new Float:g_ExtendedMapStart, Float:g_ExtendedMapDeadline;
// Match announcer (docs/announcer.md): one clip per mode combination.
new Float:g_AnnouncerUntil;
new bool:g_HudFlip;

#include <incom_teamdm_stats>
#include <incom_teamdm_bombardment>
#include <incom_teamdm_last_bullet>

public plugin_natives()
{
    register_library("incom_teamdm_shooting");
    register_native("incom_teamdm_shooting_vote_active", "NativeVoteActive");
    register_native("incom_teamdm_match_mode", "NativeMatchMode");
    register_native("incom_teamdm_ffa_mode", "NativeFfaMode");
    register_native("incom_teamdm_explosive_ammo", "NativeExplosiveAmmo");
    register_native("incom_announcer_busy", "NativeAnnouncerBusy");
    register_native("incom_teamdm_flag_goal", "NativeFlagGoal");
    register_native("incom_teamdm_record_objective", "NativeRecordObjective");
    register_native("incom_teamdm_record_points", "NativeRecordPoints");
    register_native("incom_teamdm_record_mine_blast", "NativeRecordMineBlast");
    register_native("incom_teamdm_flag_win", "NativeFlagWin");
    register_native("incom_teamdm_points_goal", "NativePointsGoal");
    register_native("incom_teamdm_points_win", "NativePointsWin");
    register_native("incom_teamdm_objective_score", "NativeObjectiveScore");
    register_native("incom_teamdm_de_meat_available", "NativeDeMeatAvailable");
    register_native("incom_teamdm_de_meat_start_vote", "NativeDeMeatStartVote");
    register_native("incom_teamdm_de_meat_busy", "NativeDeMeatBusy");
}

public plugin_precache()
{
    new map[32];
    get_mapname(map, charsmax(map));
    g_DeMap = equali(map, "de_", 3) != 0;
    g_CsMap = equali(map, "cs_", 3) != 0;
    g_DmMap = equali(map, "dm_", 3) != 0;
    g_PistolAimMap = equali(map, "aim_deagle") || equali(map, "aim_usp");
    g_AwpMap = !g_DmMap && containi(map, "awp") >= 0;
    // awp/35hp maps vote for ammo instead of hitbox rules and skip the arms race.
    g_AmmoMap = !g_DmMap && (g_AwpMap || containi(map, "35hp") >= 0);
    // Announcer recordings are optional: missing combinations are simply
    // skipped. The mp3 channel never collides with gameplay sounds, unlike
    // the engine sound channel that weapon fire kept cutting mid-sentence.
    if (!g_CsMap)
    {
        PrecacheAnnouncerClips();
        PrecacheBombardmentModels();
    }
    if (!g_DeMap && !g_CsMap)
        PrecacheModeVoteUi();
}

public plugin_init()
{
    register_plugin("INCOM TeamDM Match", "2.6", "Tonitaga");
    g_VoteTime = register_cvar("amx_incom_teamdm_vote_time", "10");
    g_MinPlayers = register_cvar("amx_incom_teamdm_vote_min_players", "4");
    g_VoteDelay = register_cvar("amx_incom_teamdm_vote_first_delay", "30");
    g_MeatMinSpawns = register_cvar("amx_incom_teamdm_meat_min_spawns", "8");
    g_Hud = CreateHudSyncObj();
    for (new i; i < sizeof g_ScoreHud; i++)
        g_ScoreHud[i] = CreateHudSyncObj();
    g_ScreenFade = get_user_msgid("ScreenFade");
    register_message(g_ScreenFade, "KeepVoteScreenDark");
    g_ResultForward = CreateMultiForward("incom_teamdm_match_won", ET_IGNORE);
    g_MatchResetForward = CreateMultiForward("incom_teamdm_match_reset", ET_IGNORE);
    g_MatchArchiveIndex = TrieCreate();
    g_MatchArchive = ArrayCreate(MatchPlayer);
    InitTeamDmStats();
    InitBombardment();
    g_MenuCallback = menu_makecallback("AllowVoteItem");
    register_event("DeathMsg", "OnDeathMessage", "a");
    register_forward(FM_CmdStart, "OnPlayerCommand");
    RegisterHookChain(RG_CSGameRules_RestartRound, "OnRoundRestart");
    RegisterHookChain(RG_CSGameRules_RestartRound, "RestoreModeRestartClock", true);
    RegisterHookChain(RG_CBasePlayer_Spawn, "OnPlayerSpawn", true);
    RegisterHookChain(RG_CBasePlayer_TraceAttack, "OnPlayerTraceAttack");
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "OnPlayerTakeDamage");
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "OnMatchTakeDamage");
    RegisterHookChain(RG_CBasePlayer_Killed, "OnMeatKilledPre");
    RegisterHookChain(RG_CBasePlayer_Killed, "OnMeatKilled", true);
    RegisterHookChain(RG_CSGameRules_CanHavePlayerItem, "OnAcquireItem");
    RegisterHookChain(RG_CBasePlayer_AddPlayerItem, "OnAcquireItem");
    RegisterHookChain(RG_CBasePlayer_GiveShield, "OnGiveShield");
    RegisterHookChain(RG_CBasePlayer_GiveAmmo, "OnGiveAmmo");
    RegisterHookChain(RG_BuyWeaponByWeaponID, "OnBuyWeapon");
    RegisterHookChain(RG_BuyItem, "OnBuyEquipment");
    RegisterHookChain(RG_CBasePlayer_DropPlayerItem, "OnDropItem");
    RegisterHookChain(RG_CSGameRules_GiveC4, "OnGiveC4");
    register_clcmd("drop", "OnDropCommand");
}

public plugin_cfg()
{
    g_TeamDm = get_cvar_pointer("amx_incom_respawn_enable");
    g_FriendlyFire = get_cvar_pointer("mp_friendlyfire");
    g_FreeForAll = get_cvar_pointer("mp_freeforall");
    register_srvcmd("amx_incom_teamdm_vote_block_map", "BlockVoteMap");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_teamdm_shooting.cfg^"");
    server_exec();

    for (new i; i < sizeof ARMS_WEAPONS; i++)
        g_WeaponIds[i] = WeaponIdType:get_weaponid(ARMS_WEAPONS[i]);

    RefreshAvailability();
    set_task(0.2, "UpdateMatch", .flags = "b");
}

// Admins can add spawn or capture points mid-map; refresh their availability
// before the next vote so the new points show up without a map change.
RefreshAvailability()
{
    g_SpawnCount = LibraryExists("incom_spawn_points", LibType_Library) ? incom_spawn_count() : 0;
    g_HasSpawns = g_SpawnCount >= clamp(get_pcvar_num(g_MeatMinSpawns), 1, 64);
    // Points mode requires at least two configured capture points.
    new Float:capture[TEAMDM_POINT_COUNT][3], captureCount;
    g_HasLayout = LoadTeamDmCapturePoints(capture, captureCount) && captureCount >= 2
        || LoadTeamDmLayout(capture);
}

public plugin_end()
{
    DestroyForward(g_MatchResetForward);
    CloseTeamDmStats();
    TrieDestroy(g_MatchArchiveIndex);
    ArrayDestroy(g_MatchArchive);
    // If the plugin unloads mid-series, incom_music must not stay paused.
    AnnouncerNotifyMusic("OnAnnouncerFinished");
    // Both cvars survive changelevel, so restore whatever the map started with.
    if (g_FreeForAllChanged && g_FreeForAll)
        set_pcvar_num(g_FreeForAll, g_PreviousFreeForAll);
    if (g_FriendlyFireChanged && g_FriendlyFire)
        set_pcvar_num(g_FriendlyFire, g_PreviousFriendlyFire);
}

public BlockVoteMap()
{
    new part[64], map[32];
    read_argv(1, part, charsmax(part));
    trim(part);
    get_mapname(map, charsmax(map));
    if (part[0] && containi(map, part) >= 0)
        g_BlockedMap = true;
}

public NativeVoteActive()
{
    return IsVoteActive();
}

public NativeMatchMode()
{
    if (!TeamDmEnabled() || g_MatchWon)
        return TEAMDM_MODE_PENDING;
    return g_Mode;
}

public NativeFfaMode()
{
    return FfaMode();
}

bool:DeMeatAvailable()
{
    return g_DeMap && !g_BlockedMap && !g_MapIntermission && g_MeatMinSpawns
        && LibraryExists("incom_spawn_points", LibType_Library)
        && incom_spawn_count() >= clamp(get_pcvar_num(g_MeatMinSpawns), 8, 64);
}

public NativeDeMeatAvailable()
{
    return DeMeatAvailable();
}

public NativeDeMeatStartVote()
{
    new mode = get_param(1);
    if (!DeMeatAvailable() || g_DeMeatSetup || g_AwaitingRestart || g_MatchWon
        || !SoloFragsMode(mode) || g_Mode != TEAMDM_MODE_PENDING || is_vote_started() || is_vote_finished())
        return false;
    g_DeMeatSetup = true;
    g_SelectedMode = mode;
    StartBallot(mode == TEAMDM_MODE_MEAT ? BALLOT_MEATGOAL : BALLOT_SPECIAL_SOLO_GOAL);
    return true;
}

public NativeDeMeatBusy()
{
    return g_DeMap && (g_DeMeatSetup || SoloFragsMode(g_Mode));
}

// False once the ammo vote picks «Обычные» on awp maps: AWP shots stop exploding.
public NativeExplosiveAmmo()
{
    return !g_DmMap && g_ExplosiveAmmo;
}

// True while the announcer series is playing; sounds should wait for it.
public NativeAnnouncerBusy()
{
    return g_AnnouncerUntil > get_gametime();
}

public NativeFlagGoal()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_FLAG ? g_FlagGoal : 0;
}

public NativeRecordObjective()
{
    new id = get_param(1);
    if (!IsVoter(id) || g_MatchWon || (g_Mode != TEAMDM_MODE_FLAG && g_Mode != TEAMDM_MODE_POINTS))
        return 0;
    return ++g_Objectives[id];
}

public NativeRecordPoints()
{
    new id = get_param(1), units = get_param(2);
    if (!IsVoter(id) || g_MatchWon || g_Mode != TEAMDM_MODE_POINTS || units <= 0)
        return 0;
    g_ContributedPoints[id] += units;
    return 1;
}

public NativeFlagWin()
{
    if (!TeamDmEnabled() || g_Mode != TEAMDM_MODE_FLAG || g_MatchWon)
        return 0;

    new team = get_param(1), terrorists = get_param(2), counterTerrorists = get_param(3);
    new details[128];
    formatex(details, charsmax(details), "Захват флага<br>Террористы %d : %d Спецназ",
        terrorists, counterTerrorists);
    FinishMatch(team == 1 ? "Террористы" : "Спецназ", details, .winningTeam = team);
    return 1;
}

public NativePointsGoal()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_POINTS ? g_PointsGoal : 0;
}

public NativeObjectiveScore()
{
    if (!g_MatchWon && (g_Mode == TEAMDM_MODE_FLAG || g_Mode == TEAMDM_MODE_POINTS))
    {
        g_ObjectiveScore[1] = get_param(1);
        g_ObjectiveScore[2] = get_param(2);
    }
}

public NativePointsWin()
{
    if (!TeamDmEnabled() || g_Mode != TEAMDM_MODE_POINTS || g_MatchWon)
        return 0;

    new team = get_param(1), terrorists = get_param(2), counterTerrorists = get_param(3);
    new details[128];
    formatex(details, charsmax(details), "Захват точек<br>Террористы %d : %d Спецназ",
        terrorists, counterTerrorists);
    FinishMatch(team == 1 ? "Террористы" : "Спецназ", details, .winningTeam = team);
    return 1;
}

bool:TeamDmEnabled()
{
    return g_TeamDm != 0 && get_pcvar_num(g_TeamDm) != 0;
}

bool:FfaMode()
{
    if (!TeamDmEnabled() || g_MatchWon)
        return false;
    if (SoloFragsMode(g_Mode))
        return true;
    return g_Mode == TEAMDM_MODE_ARMS && g_ArmsFfa;
}

bool:VoteAllowed()
{
    if (g_BlockedMap || g_ModeVoteDone || g_CsMap)
        return false;
    if (g_DeMap)
        return g_DeMeatSetup && DeMeatAvailable();
    return TeamDmEnabled();
}

bool:IsHuman(id)
{
    return 1 <= id <= MaxClients && is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id);
}

bool:IsVoter(id)
{
    if (!IsHuman(id) || get_member(id, m_iJoiningState) != JOINED)
        return false;
    new TeamName:team = get_member(id, m_iTeam);
    return team == TEAM_TERRORIST || team == TEAM_CT;
}

bool:ArmsActive()
{
    return TeamDmEnabled() && g_Mode == TEAMDM_MODE_ARMS && !g_MatchWon;
}

GetModeName(mode, name[], length)
{
    copy(name, length, MODE_NAMES[mode - TEAMDM_MODE_PLAIN]);
}

public UpdateMatch()
{
    // The respawn cvar can be toggled while a voted FFA mode is paused.
    if (g_SemiclipOff && !TeamDmEnabled())
        RestoreFfaSettings();
    else if (!g_SemiclipOff && FfaMode())
        ActivateFfa();

    new Float:now = get_gametime();
    new bool:plain = PlainMatchActive();
    new bool:meat = MeatMatchActive();
    if ((ArmsActive() || plain || meat) && now >= g_NextHud)
    {
        g_NextHud = now + 0.8;
        // Bottom center: two lines on two sync objects. The four regular HUD
        // channels are reserved for the four permanent blocks (match lines,
        // gift effects HUD, AES informer); every transient notice server-wide
        // goes through the director HUD stack instead, so nothing ever steals
        // a channel here. Both lines are sent in the same frame and redrawn
        // faster than their holdtime: they appear at once, never flicker.
        new Float:lineY[2];
        lineY[0] = INCOM_MODE_HUD_Y;
        lineY[1] = INCOM_MODE_HUD_Y + 0.03;

        for (new id = 1; id <= MaxClients; id++)
        {
            new team = 0, enemy = 0;

            if (!IsVoter(id))
                continue;
            team = _:get_member(id, m_iTeam);
            enemy = 3 - team;

            new line1[96], line2[96];
            new r1, g1, b1, r2, g2, b2;

            if (plain)
            {
                new lead = g_TeamKills[team] - g_TeamKills[enemy];
                formatex(line1, charsmax(line1), "Командный бой: ваша команда %d/%d", g_TeamKills[team], g_TeamGoal);
                if (lead > 0)
                    format(line1, charsmax(line1), "%s (+%d)", line1, lead);
                else if (lead < 0)
                    format(line1, charsmax(line1), "%s (-%d)", line1, -lead);
                formatex(line2, charsmax(line2), "Соперники %d/%d", g_TeamKills[enemy], g_TeamGoal);

                r1 = TEAM_HUD_COLORS[team][0];
                g1 = TEAM_HUD_COLORS[team][1];
                b1 = TEAM_HUD_COLORS[team][2];
                r2 = TEAM_HUD_COLORS[enemy][0];
                g2 = TEAM_HUD_COLORS[enemy][1];
                b2 = TEAM_HUD_COLORS[enemy][2];
                // Finish stretch: both lines blink in the project gold,
                // in sync with each other.
                if (g_TeamGoal - g_TeamKills[team] <= MATCH_BLINK_KILLS && g_HudFlip)
                {
                    r1 = 240;
                    g1 = 216;
                    b1 = 118;
                }
                if (g_TeamGoal - g_TeamKills[enemy] <= MATCH_BLINK_KILLS && g_HudFlip)
                {
                    r2 = 240;
                    g2 = 216;
                    b2 = 118;
                }
            }
            else if (meat)
            {
                new top = 0;
                for (new i = 1; i <= MaxClients; i++)
                    if (IsVoter(i) && g_MatchKills[i] > top)
                        top = g_MatchKills[i];
                formatex(line1, charsmax(line1), "%s: %d/%d",
                    MODE_NAMES[g_Mode - TEAMDM_MODE_PLAIN], g_MeatTotalKills, g_MeatGoal);
                formatex(line2, charsmax(line2), "Ты: %d • Лидер: %d", g_MatchKills[id], top);
                if (g_Mode == TEAMDM_MODE_BOMBARDMENT)
                    format(line2, charsmax(line2), "%s • Нож и гранаты", line2);
                else if (g_Mode == TEAMDM_MODE_LAST_BULLET)
                    format(line2, charsmax(line2), "%s • Deagle и нож", line2);

                // Progress ladder: white, gold from halfway, red from 85%,
                // pulsing gold/red over the last 25 kills.
                r1 = 220;
                g1 = 220;
                b1 = 220;
                if (g_MeatTotalKills * 2 >= g_MeatGoal)
                {
                    r1 = 240;
                    g1 = 216;
                    b1 = 118;
                }
                if (g_MeatTotalKills * 20 >= g_MeatGoal * 17)
                {
                    r1 = 255;
                    g1 = 65;
                    b1 = 65;
                }
                if (g_MeatGoal - g_MeatTotalKills <= MEAT_BLINK_KILLS && g_HudFlip)
                {
                    r1 = 240;
                    g1 = 216;
                    b1 = 118;
                }
                r2 = 220;
                g2 = 220;
                b2 = 220;
            }
            else
            {
                new stage = g_Stages[id];
                new leaderStage = 0;
                for (new i = 1; i <= MaxClients; i++)
                    if (IsVoter(i) && g_Stages[i] > leaderStage)
                        leaderStage = g_Stages[i];
                if (stage == KNIFE_STAGE)
                    formatex(line1, charsmax(line1), "Гонка вооружений: финал — нож");
                else
                    formatex(line1, charsmax(line1), "Гонка вооружений: этап %d/%d • %s",
                        stage + 1, sizeof ARMS_WEAPONS, ARMS_LABELS[stage]);
                if (stage == KNIFE_STAGE)
                    formatex(line2, charsmax(line2), "Финал: убийство ножом • Лидер: этап %d", leaderStage + 1);
                else
                    formatex(line2, charsmax(line2), "До следующего: %d/%d • Лидер: этап %d",
                        g_Kills[id], KILLS_PER_WEAPON, leaderStage + 1);

                r1 = 240;
                g1 = 216;
                b1 = 118;
                // One kill away from promotion: the next-kill line turns gold.
                if (stage != KNIFE_STAGE && g_Kills[id] >= KILLS_PER_WEAPON - 1)
                {
                    r2 = 240;
                    g2 = 216;
                    b2 = 118;
                }
                else
                {
                    r2 = 220;
                    g2 = 220;
                    b2 = 220;
                }
            }

            set_hudmessage(r1, g1, b1, -1.0, lineY[0], 0, 0.0, 1.05, 0.0, 0.0, -1);
            ShowSyncHudMsg(id, g_ScoreHud[0], line1);
            set_hudmessage(r2, g2, b2, -1.0, lineY[1], 0, 0.0, 1.05, 0.0, 0.0, -1);
            ShowSyncHudMsg(id, g_ScoreHud[1], line2);
        }

        // One flip per drawn frame: the pulse alternates between draws.
        g_HudFlip = !g_HudFlip;
    }

    if (g_Mode != TEAMDM_MODE_PENDING || g_AwaitingRestart || g_MatchWon || g_MapIntermission)
        return;
    if (g_Ballot == BALLOT_NONE && now >= g_NextAvailability)
    {
        g_NextAvailability = now + 3.0;
        RefreshAvailability();
    }
    if (!VoteAllowed() || is_vote_started() || is_vote_finished())
    {
        AbortBallot();
        return;
    }

    new players, total, votes[MAX_BALLOT_CHOICES];
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsVoter(id))
        {
            g_Votes[id] = -1;
            continue;
        }
        players++;
        if (g_Ballot != BALLOT_NONE && g_Votes[id] >= 0)
        {
            votes[g_Votes[id]]++;
            total++;
        }
    }

    new minimum = clamp(get_pcvar_num(g_MinPlayers), 1, MaxClients);
    if (g_Ballot == BALLOT_NONE)
    {
        if (players < minimum)
        {
            AbortBallot();
            return;
        }
        if (g_ReadyAt == 0.0)
            g_ReadyAt = now + (g_RevotePending ? 0.0 : float(clamp(get_pcvar_num(g_VoteDelay), 0, 300)));
        if (now >= g_ReadyAt)
            UpdateVotePreparation(now);
        return;
    }

    new bool:choosingMode = g_Ballot == BALLOT_MODE || g_Ballot == BALLOT_MODE_RUNOFF;
    if (!players || ((g_DeMap || choosingMode) && players < minimum))
    {
        AbortBallot();
        return;
    }

    if (now >= g_Deadline || total == players)
        FinishBallot(votes);
    else if (now >= g_NextMenu)
        RefreshBallot(votes, total);
}

UpdateVotePreparation(Float:now)
{
    if (g_PrepareUntil == 0.0)
    {
        g_PrepareUntil = now + float(sizeof MODE_VOTE_COUNTDOWN);
        g_LastCountdown = 0;
    }
    if (now >= g_PrepareUntil)
    {
        g_PrepareUntil = 0.0;
        StartBallot(BALLOT_MODE);
        return;
    }

    new remaining = clamp(floatround(g_PrepareUntil - now, floatround_ceil), 1, sizeof MODE_VOTE_COUNTDOWN);
    new bool:announce = remaining != g_LastCountdown;
    g_LastCountdown = remaining;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsHuman(id))
            continue;

        new bool:justJoined = !g_VoteDarkened[id];
        if (justJoined)
            SetVoteScreen(id, true);
        if (announce || justJoined)
            ShowModeVoteClock(id, g_Hud, remaining, true);
    }
}

StartBallot(ballot)
{
    g_Ballot = ballot;
    g_Deadline = get_gametime() + float(clamp(get_pcvar_num(g_VoteTime), 1, 60));
    arrayset(g_Votes, -1, sizeof g_Votes);

    new title[96];
    switch (ballot)
    {
        case BALLOT_MODE:
        {
            g_ArmsFfa = false;
            g_ModeChoiceCount = 0;
            if (!g_DmMap)
            {
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_PLAIN;
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_FLAG;
                if (!g_AmmoMap && !g_PistolAimMap)
                    g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_ARMS;
                if (g_HasLayout)
                    g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_POINTS;
            }
            if (g_DmMap || g_HasSpawns)
            {
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_MEAT;
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_BOMBARDMENT;
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_LAST_BULLET;
            }
            copy(title, charsmax(title), MODE_VOTE_TITLE);
        }
        case BALLOT_MODE_RUNOFF: copy(title, charsmax(title), MODE_VOTE_RUNOFF_TITLE);
        case BALLOT_FLAGS: copy(title, charsmax(title), "Сколько флагов нужно для победы?");
        case BALLOT_POINTS: copy(title, charsmax(title), "Сколько очков нужно для победы?");
        case BALLOT_ARMS: copy(title, charsmax(title), "Гонка вооружений: как играем?");
        case BALLOT_TEAMGOAL: copy(title, charsmax(title), "Командный бой: сколько убийств до победы?");
        case BALLOT_MEATGOAL: copy(title, charsmax(title), "Мясорубка: сколько убийств до победы?");
        case BALLOT_SPECIAL_SOLO_GOAL:
        {
            new modeName[48];
            GetModeName(g_SelectedMode, modeName, charsmax(modeName));
            formatex(title, charsmax(title), "%s: сколько убийств до победы?", modeName);
        }
        case BALLOT_SHOOTING: copy(title, charsmax(title), g_AwpMap ? "Вид патронов" : "Как стреляем?");
    }
    g_Menu = CreateModeVoteMenu(title, "SubmitVote", g_MenuCallback, ChoiceCount());

    new votes[MAX_BALLOT_CHOICES];
    RefreshBallot(votes, 0);
}

ChoiceCount()
{
    switch (g_Ballot)
    {
        case BALLOT_MODE, BALLOT_MODE_RUNOFF: return g_ModeChoiceCount;
        case BALLOT_FLAGS: return sizeof FLAG_GOALS;
        case BALLOT_POINTS: return sizeof POINT_GOALS;
        case BALLOT_ARMS: return sizeof ARMS_MODE_NAMES;
        case BALLOT_TEAMGOAL: return sizeof TEAM_GOALS;
        case BALLOT_MEATGOAL: return sizeof MEAT_GOALS;
        case BALLOT_SPECIAL_SOLO_GOAL: return sizeof SPECIAL_SOLO_GOALS;
    }
    return sizeof SHOOTING_NAMES;
}

RefreshBallot(const votes[MAX_BALLOT_CHOICES], total)
{
    new Float:now = get_gametime();
    new remaining = max(1, floatround(g_Deadline - now, floatround_ceil));
    g_NextMenu = g_Deadline - float(remaining - 1);
    new choice[80];
    for (new i; i < ChoiceCount(); i++)
    {
        switch (g_Ballot)
        {
            case BALLOT_MODE, BALLOT_MODE_RUNOFF: GetModeName(g_ModeChoices[i], choice, charsmax(choice));
            case BALLOT_FLAGS: formatex(choice, charsmax(choice), "%d флагов", FLAG_GOALS[i]);
            case BALLOT_POINTS: formatex(choice, charsmax(choice), "%d очков", POINT_GOALS[i]);
            case BALLOT_ARMS: copy(choice, charsmax(choice), ARMS_MODE_NAMES[i]);
            case BALLOT_TEAMGOAL: formatex(choice, charsmax(choice), "%d убийств", TEAM_GOALS[i]);
            case BALLOT_MEATGOAL: formatex(choice, charsmax(choice), "%d убийств", MEAT_GOALS[i]);
            case BALLOT_SPECIAL_SOLO_GOAL: formatex(choice, charsmax(choice), "%d убийств", SPECIAL_SOLO_GOALS[i]);
            case BALLOT_SHOOTING:
            {
                if (g_AwpMap)
                    copy(choice, charsmax(choice), AMMO_NAMES[i]);
                else
                    copy(choice, charsmax(choice), SHOOTING_NAMES[i]);
            }
        }
        SetModeVoteChoice(g_Menu, i, choice, votes[i], total);
    }

    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsHuman(id))
            continue;

        if (!g_VoteDarkened[id])
            SetVoteScreen(id, true);
        if (IsVoter(id))
        {
            menu_display(id, g_Menu);
            ShowModeVoteClock(id, g_Hud, remaining);
        }
    }
}

public AllowVoteItem(id, menu, item)
{
    return menu == g_Menu && g_Votes[id] < 0 ? ITEM_ENABLED : ITEM_DISABLED;
}

public SubmitVote(id, menu, item)
{
    if (menu == g_Menu && 0 <= item < ChoiceCount() && IsVoter(id) && g_Votes[id] < 0
        && get_gametime() < g_Deadline)
    {
        g_Votes[id] = item;
        // Refresh after the client has finished closing the selected menu.
        g_NextMenu = 0.0;
    }
    return PLUGIN_HANDLED;
}

FinishBallot(const votes[MAX_BALLOT_CHOICES])
{
    new leaders[MAX_BALLOT_CHOICES], count = GetModeVoteLeaders(votes, ChoiceCount(), leaders);
    new ballot = g_Ballot;
    if ((count || ballot != BALLOT_MODE) && !BallotModesAvailable())
    {
        AbortUnavailableModeVote();
        return;
    }
    CloseBallot();

    if (ballot == BALLOT_MODE && count > 1)
    {
        for (new i; i < count; i++)
            g_ModeChoices[i] = g_ModeChoices[leaders[i]];
        g_ModeChoiceCount = count;
        StartBallot(BALLOT_MODE_RUNOFF);
        return;
    }

    new winner;
    if (count)
        winner = leaders[random_num(0, count - 1)];
    else if (ballot == BALLOT_MODE_RUNOFF)
        winner = random_num(0, g_ModeChoiceCount - 1);
    switch (ballot)
    {
        case BALLOT_MODE, BALLOT_MODE_RUNOFF:
        {
            g_SelectedMode = g_ModeChoices[winner];
            if (ballot == BALLOT_MODE && !count && !g_DmMap)
            {
                // The map keeps its usual rules: no restart, no further ballots.
                ClearVoteScreens();
                g_ModeVoteDone = true;
                g_ReadyAt = 0.0;
                client_print_color(0, print_team_default, "^4[Режим]^1 Карта продолжится в обычном режиме.");
                return;
            }
            switch (g_SelectedMode)
            {
                case TEAMDM_MODE_FLAG: StartBallot(BALLOT_FLAGS);
                case TEAMDM_MODE_POINTS: StartBallot(BALLOT_POINTS);
                case TEAMDM_MODE_ARMS:
                {
                    // The arms race second vote needs the custom spawn points.
                    if (g_HasSpawns)
                        StartBallot(BALLOT_ARMS);
                    else
                        StartShootingOrApply();
                }
                case TEAMDM_MODE_PLAIN: StartBallot(BALLOT_TEAMGOAL);
                case TEAMDM_MODE_MEAT: StartBallot(BALLOT_MEATGOAL);
                case TEAMDM_MODE_BOMBARDMENT, TEAMDM_MODE_LAST_BULLET: StartBallot(BALLOT_SPECIAL_SOLO_GOAL);
                default: StartShootingOrApply();
            }
        }
        case BALLOT_TEAMGOAL:
        {
            g_PendingTeamGoal = TEAM_GOALS[winner];
            StartShootingOrApply();
        }
        case BALLOT_MEATGOAL:
        {
            g_PendingMeatGoal = MEAT_GOALS[winner];
            StartShootingOrApply();
        }
        case BALLOT_SPECIAL_SOLO_GOAL:
        {
            g_PendingMeatGoal = SPECIAL_SOLO_GOALS[winner];
            ApplyVoteResult(0);
        }
        case BALLOT_FLAGS:
        {
            g_FlagGoal = FLAG_GOALS[winner];
            StartShootingOrApply();
        }
        case BALLOT_POINTS:
        {
            g_PointsGoal = POINT_GOALS[winner];
            StartShootingOrApply();
        }
        case BALLOT_ARMS:
        {
            // Without votes the arms race stays a team game.
            g_ArmsFfa = winner == 1;
            StartShootingOrApply();
        }
        case BALLOT_SHOOTING: ApplyVoteResult(winner);
    }
}

bool:BallotModesAvailable()
{
    RefreshAvailability();
    if (g_Ballot == BALLOT_MODE || g_Ballot == BALLOT_MODE_RUNOFF)
    {
        for (new i; i < g_ModeChoiceCount; i++)
            if (!SelectedModeAvailable(g_ModeChoices[i]))
                return false;
        return true;
    }
    return SelectedModeAvailable(g_SelectedMode) && (g_Ballot != BALLOT_ARMS || g_HasSpawns);
}

bool:SelectedModeAvailable(mode)
{
    switch (mode)
    {
        case TEAMDM_MODE_POINTS: return g_HasLayout;
        case TEAMDM_MODE_MEAT, TEAMDM_MODE_BOMBARDMENT, TEAMDM_MODE_LAST_BULLET: return g_DmMap || g_HasSpawns;
        case TEAMDM_MODE_ARMS: return !g_ArmsFfa || g_HasSpawns;
    }
    return true;
}

AbortUnavailableModeVote()
{
    AbortBallot();
    client_print_color(0, print_team_default, "^4[Режим]^1 Точки на карте изменились. Выбор режима начнётся заново.");
}

StartShootingOrApply()
{
    // 35hp maps have no AWP, so there is nothing to vote about at all.
    if (g_AmmoMap && !g_AwpMap)
        ApplyVoteResult(0);
    else
        StartBallot(BALLOT_SHOOTING);
}

ApplyVoteResult(shooting)
{
    ClearVoteScreens();
    if (g_AmmoMap)
    {
        // The ammo ballot replaces the hitbox one on awp maps; on 35hp maps
        // there is no final ballot and the default stays explosive.
        g_PendingExplosive = shooting == 0;
        g_PendingHeads = false;
    }
    else
        g_PendingHeads = shooting == 1;
    g_AwaitingRestart = true;
    new title[48];
    GetModeName(g_SelectedMode, title, charsmax(title));
    if (g_SelectedMode == TEAMDM_MODE_BOMBARDMENT)
        client_print_color(0, print_team_default, "^4[Режим]^1 %s. Нож и гранаты.", title);
    else if (g_SelectedMode == TEAMDM_MODE_LAST_BULLET)
        client_print_color(0, print_team_default, "^4[Режим]^1 %s. Одно попадание из Deagle убивает.", title);
    else if (g_AwpMap)
        client_print_color(0, print_team_default, "^4[Режим]^1 %s. Патроны: %s.", title, AMMO_NAMES[shooting]);
    else if (!g_AmmoMap)
        client_print_color(0, print_team_default, "^4[Режим]^1 %s. %s.", title, SHOOTING_NAMES[shooting]);
    else
        client_print_color(0, print_team_default, "^4[Режим]^1 %s.", title);
    if (g_SelectedMode == TEAMDM_MODE_ARMS && g_ArmsFfa)
        client_print_color(0, print_team_default, "^4[Режим]^1 Гонка вооружений: каждый сам за себя.");
    if (g_RevotePending)
        set_task(1.0, "RestartExtendedMode", TASK_EXTENDED_MODE_RESTART);
    else
        server_cmd("sv_restart 1");
}

public RestartExtendedMode()
{
    if (!g_AwaitingRestart || !g_RevotePending || g_MapIntermission)
        return;

    // Avoid the restart announcement resetting AMX Mod X's independent map clock.
    set_member_game(m_bCompleteReset, true);
    rg_restart_round();
}

// FFA owns these settings until the next match or map change.
ActivateFfa()
{
    g_FfaEnabledRespawn = !TeamDmEnabled();
    if (callfunc_begin("OnTeamDmFfaRulesChanged", "incom_respawn.amxx") == 1)
        callfunc_end();
    if (g_FriendlyFire && !g_FriendlyFireChanged)
    {
        g_PreviousFriendlyFire = get_pcvar_num(g_FriendlyFire);
        set_pcvar_num(g_FriendlyFire, 1);
        g_FriendlyFireChanged = true;
    }
    // mp_freeforall makes ReGameDLL treat every player as an enemy: teammates
    // take full weapon and grenade damage (no ff_damage_reduction_* cuts), no
    // "killed a teammate" message, no frag loss and no team-kill autokick.
    if (g_FreeForAll)
    {
        if (!g_FreeForAllChanged)
        {
            g_PreviousFreeForAll = get_pcvar_num(g_FreeForAll);
            set_pcvar_num(g_FreeForAll, 1);
            g_FreeForAllChanged = true;
        }
    }
    else
        server_print("[INCOM TeamDM] mp_freeforall cvar not found, teammate damage stays reduced");
    // Semiclip would let players walk through and fade out allies, which makes
    // no sense when everyone is an enemy.
    if (!g_SemiclipOff)
    {
        g_SemiclipDefault = GetMapSemiclipSetting();
        g_SemiclipOff = true;
        server_cmd("semiclip_option semiclip 0");
        server_exec();
    }
}

GetMapSemiclipSetting()
{
    new map[32], prefix[32], path[96], value = 1;
    get_mapname(map, charsmax(map));
    ReadSemiclipSetting("addons/resemiclip/config.ini", value);
    new split = contain(map, "_");
    if (split > 0)
    {
        copy(prefix, split, map);
        formatex(path, charsmax(path), "addons/resemiclip/maps/prefix_%s.ini", prefix);
        ReadSemiclipSetting(path, value);
    }
    formatex(path, charsmax(path), "addons/resemiclip/maps/%s.ini", map);
    ReadSemiclipSetting(path, value);
    return value;
}

ReadSemiclipSetting(const path[], &value)
{
    new file = fopen(path, "rt");
    if (!file)
        return;
    new line[96], key[24], setting[24];
    while (fgets(file, line, charsmax(line)))
    {
        strtok2(line, key, charsmax(key), setting, charsmax(setting), '=', TRIM_FULL);
        if (equali(key, "semiclip"))
            value = clamp(str_to_num(setting), 0, 1);
    }
    fclose(file);
}

RestoreFfaSettings()
{
    if (!g_SemiclipOff)
        return;
    if (g_FreeForAllChanged && get_pcvar_num(g_FreeForAll) == 1)
        set_pcvar_num(g_FreeForAll, g_PreviousFreeForAll);
    if (g_FriendlyFireChanged)
        set_pcvar_num(g_FriendlyFire, g_PreviousFriendlyFire);
    if (g_SemiclipOff)
    {
        server_cmd("semiclip_option semiclip %d", g_SemiclipDefault);
        server_exec();
    }
    if (g_FfaEnabledRespawn && TeamDmEnabled())
        set_pcvar_num(g_TeamDm, 0);
    else if (callfunc_begin("OnTeamDmModeReset", "incom_respawn.amxx") == 1)
        callfunc_end();

    g_FfaEnabledRespawn = false;
    g_FriendlyFireChanged = g_FreeForAllChanged = g_SemiclipOff = false;
}

CloseBallot()
{
    if (g_Menu == -1)
        return;

    new menu = g_Menu;
    g_Menu = -1;
    g_Ballot = BALLOT_NONE;
    CloseModeVoteMenu(menu);
}

AbortBallot()
{
    CloseBallot();
    g_DeMeatSetup = false;
    g_PrepareUntil = 0.0;
    ClearVoteScreens();
    g_ReadyAt = 0.0;
}

SetVoteScreen(id, bool:dark)
{
    g_VoteDarkened[id] = dark;
    g_SendingVoteFade = true;
    SendModeVoteFade(id, g_ScreenFade, dark);
    g_SendingVoteFade = false;
}

ClearVoteScreens()
{
    for (new id = 1; id <= MaxClients; id++)
        if (g_VoteDarkened[id] && is_user_connected(id))
        {
            ClearSyncHud(id, g_Hud);
            SetVoteScreen(id, false);
        }
}

public KeepVoteScreenDark(message, destination, id)
{
    // Do not turn unrelated broadcasts into a persistent fade for untracked clients.
    if (IsVoteActive() && !g_SendingVoteFade && (!id || g_VoteDarkened[id]))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

bool:IsVoteActive()
{
    return g_PrepareUntil > 0.0 || g_Menu != -1;
}

bool:IsGameplayLocked()
{
    return IsVoteActive() || g_MatchWon;
}

public OnRoundRestart()
{
    if (!g_AwaitingRestart)
        return;
    g_AwaitingRestart = false;
    new bool:canStart = g_DeMap
        ? (g_DeMeatSetup && SoloFragsMode(g_SelectedMode) && DeMeatAvailable() && g_TeamDm != 0)
        : TeamDmEnabled();
    g_DeMeatSetup = false;
    if (!canStart || is_vote_started() || is_vote_finished())
    {
        g_ReadyAt = 0.0;
        return;
    }
    RefreshAvailability();
    if (!SelectedModeAvailable(g_SelectedMode))
    {
        AbortUnavailableModeVote();
        return;
    }
    g_Mode = g_SelectedMode;
    if (g_RevotePending)
        SaveModeRestartClock();
    g_RevotePending = false;
    if (SoloFragsMode(g_Mode) || (g_Mode == TEAMDM_MODE_ARMS && g_ArmsFfa))
        ActivateFfa();
    g_HeadsOnly = g_PendingHeads;
    g_ExplosiveAmmo = g_PendingExplosive;
    g_TeamGoal = g_PendingTeamGoal;
    g_MeatGoal = g_PendingMeatGoal;
    ResetMatchStats();
    StartMatchAnnouncer();
}

SaveModeRestartClock()
{
    g_PreserveMapClock = true;
    g_ExtendedMapStart = get_member_game(m_flGameStartTime);
    g_ExtendedMapDeadline = get_member_game(m_flTimeLimit);
}

public RestoreModeRestartClock()
{
    if (!g_PreserveMapClock)
        return;
    g_PreserveMapClock = false;
    set_member_game(m_flGameStartTime, g_ExtendedMapStart);
    set_member_game(m_flTimeLimit, g_ExtendedMapDeadline);
}

// The scoreboard starts empty on the restart that applies the voted mode.
ResetMatchStats()
{
    g_StatsMatchStarted = get_gametime();
    TrieClear(g_MatchArchiveIndex);
    ArrayClear(g_MatchArchive);
    arrayset(g_ObjectiveScore, 0, sizeof g_ObjectiveScore);
    arrayset(g_Stages, 0, sizeof g_Stages);
    arrayset(g_Kills, 0, sizeof g_Kills);
    arrayset(g_ArmsPeak, 0, sizeof g_ArmsPeak);
    arrayset(g_Objectives, 0, sizeof g_Objectives);
    arrayset(g_ContributedPoints, 0, sizeof g_ContributedPoints);
    g_TeamKills[1] = 0;
    g_TeamKills[2] = 0;
    g_WinTeam = 0;
    g_MeatTotalKills = 0;
    arrayset(g_MatchKills, 0, sizeof g_MatchKills);
    arrayset(g_MatchDeaths, 0, sizeof g_MatchDeaths);
    arrayset(g_MatchDamage, 0, sizeof g_MatchDamage);
    arrayset(g_MatchMineKills, 0, sizeof g_MatchMineKills);
}

bool:PlainMatchActive()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_PLAIN && g_TeamGoal > 0;
}

bool:MeatMatchActive()
{
    return TeamDmEnabled() && !g_MatchWon && SoloFragsMode(g_Mode) && g_MeatGoal > 0;
}

bool:SoloFragsMode(mode)
{
    return mode == TEAMDM_MODE_MEAT || mode == TEAMDM_MODE_BOMBARDMENT || mode == TEAMDM_MODE_LAST_BULLET;
}

// One clip per mode combination (docs/announcer.md): the filename is built
// from the applied mode, goal and final rule. The clip owns the moment:
// music is stopped for its duration, plugins that check
// incom_announcer_busy() hold their sounds until it is over.
StartMatchAnnouncer()
{
    new file[64];
    if (BuildAnnouncerFile(file, charsmax(file)))
        PlayAnnouncerFile(file);
}

public incom_retake_match_started(goal)
{
    new file[64], rounds[12];
    num_to_str(goal, rounds, charsmax(rounds));
    AnnouncerFileName(file, charsmax(file), "retake", rounds, "");
    PlayAnnouncerFile(file);
}

PlayAnnouncerFile(const file[])
{
    if (!file_exists(file))
        return;

    remove_task(TASK_ANNOUNCER);
    new Float:duration = floatclamp(float(file_size(file)) * 8.0 / 48000.0, 1.0, ANNOUNCER_MAX_SECONDS);

    // incom_music holds its sounds synchronously before the clip plays.
    AnnouncerNotifyMusic("OnAnnouncerStarted", duration);
    client_cmd(0, "mp3 stop");
    client_cmd(0, "mp3 play %s", file);
    g_AnnouncerUntil = get_gametime() + duration + ANNOUNCER_PAD;
    set_task(duration + ANNOUNCER_PAD, "AnnouncerSeriesEnded", TASK_ANNOUNCER);
}

public AnnouncerSeriesEnded()
{
    g_AnnouncerUntil = 0.0;
    AnnouncerNotifyMusic("OnAnnouncerFinished");
}

// Calls an optional handler in incom_music (pause/resume of its sounds); the
// plugin is optional, so a missing handler is not an error.
AnnouncerNotifyMusic(const handler[], Float:total = 0.0)
{
    if (!LibraryExists("incom_music", LibType_Library)
        || callfunc_begin(handler, "incom_music.amxx") != 1)
        return;
    if (total > 0.0)
        callfunc_push_float(total);
    callfunc_end();
}

// Composes the clip name for the applied mode: kind, goal and the final
// rule suffix. Returns false for modes without a clip.
bool:BuildAnnouncerFile(out[], len)
{
    new kind[16], goal[12], rule[12];

    switch (g_Mode)
    {
        case TEAMDM_MODE_PLAIN:
        {
            copy(kind, charsmax(kind), "team");
            num_to_str(g_TeamGoal, goal, charsmax(goal));
        }
        case TEAMDM_MODE_MEAT:
        {
            copy(kind, charsmax(kind), "meat");
            num_to_str(g_MeatGoal, goal, charsmax(goal));
        }
        case TEAMDM_MODE_BOMBARDMENT:
        {
            num_to_str(g_MeatGoal, goal, charsmax(goal));
            AnnouncerFileName(out, len, "bombardment", goal, "");
            return true;
        }
        case TEAMDM_MODE_LAST_BULLET:
        {
            num_to_str(g_MeatGoal, goal, charsmax(goal));
            AnnouncerFileName(out, len, "last_bullet", goal, "");
            return true;
        }
        case TEAMDM_MODE_FLAG:
        {
            copy(kind, charsmax(kind), "flag");
            num_to_str(g_FlagGoal, goal, charsmax(goal));
        }
        case TEAMDM_MODE_POINTS:
        {
            copy(kind, charsmax(kind), "points");
            num_to_str(g_PointsGoal, goal, charsmax(goal));
        }
        case TEAMDM_MODE_ARMS:
        {
            copy(kind, charsmax(kind), "arms");
            copy(goal, charsmax(goal), g_ArmsFfa ? "ffa" : "team");
        }
        default:
            return false;
    }

    // The final ballot decides the rule suffix; 35hp maps have none at all.
    if (g_AmmoMap && !g_AwpMap)
        rule[0] = 0;
    else if (g_AwpMap)
        copy(rule, charsmax(rule), g_ExplosiveAmmo ? "explosive" : "regular");
    else
        copy(rule, charsmax(rule), g_HeadsOnly ? "heads" : "none");

    AnnouncerFileName(out, len, kind, goal, rule);
    return true;
}

// Assembles "<dir>/<kind>_<goal>[_<rule>].mp3".
AnnouncerFileName(out[], len, const kind[], const goal[], const rule[])
{
    if (rule[0])
        formatex(out, len, "%s/%s_%s_%s.mp3", ANNOUNCER_DIR, kind, goal, rule);
    else
        formatex(out, len, "%s/%s_%s.mp3", ANNOUNCER_DIR, kind, goal);
}

// Precaches every combination this map class can request; missing files are
// simply skipped, the announcer mutes those lines.
PrecacheAnnouncerClips()
{
    static const RULES_GAME[2][8] = { "heads", "none" };
    static const RULES_AWP[2][12] = { "explosive", "regular" };
    static const GOALS_TEAM[3][4] = { "100", "150", "200" };
    static const GOALS_MEAT[3][4] = { "200", "250", "300" };
    static const GOALS_FLAG[4][4] = { "10", "15", "20", "30" };
    static const GOALS_POINTS[3][4] = { "300", "400", "500" };
    static const ARMS_FORMATS[2][6] = { "team", "ffa" };
    new soloGoal[12];
    for (new i; i < sizeof SPECIAL_SOLO_GOALS; i++)
    {
        num_to_str(SPECIAL_SOLO_GOALS[i], soloGoal, charsmax(soloGoal));
        PrecacheAnnouncerClip("bombardment", soloGoal, "");
        PrecacheAnnouncerClip("last_bullet", soloGoal, "");
    }

    if (g_DeMap)
    {
        new rounds[12];
        for (new i; i < sizeof RETAKE_ROUND_GOALS; i++)
        {
            num_to_str(RETAKE_ROUND_GOALS[i], rounds, charsmax(rounds));
            PrecacheAnnouncerClip("retake", rounds, "");
        }
    }

    // 35hp maps: no final rule suffix at all.
    if (g_AmmoMap && !g_AwpMap)
    {
        for (new i; i < sizeof GOALS_TEAM; i++)
            PrecacheAnnouncerClip("team", GOALS_TEAM[i], "");
        for (new i; i < sizeof GOALS_MEAT; i++)
            PrecacheAnnouncerClip("meat", GOALS_MEAT[i], "");
        for (new i; i < sizeof GOALS_FLAG; i++)
            PrecacheAnnouncerClip("flag", GOALS_FLAG[i], "");
        for (new i; i < sizeof GOALS_POINTS; i++)
            PrecacheAnnouncerClip("points", GOALS_POINTS[i], "");
        return;
    }

    // awp maps: explosive and regular ammo instead of hitbox rules.
    if (g_AwpMap)
    {
        for (new r; r < sizeof RULES_AWP; r++)
        {
            for (new i; i < sizeof GOALS_TEAM; i++)
                PrecacheAnnouncerClip("team", GOALS_TEAM[i], RULES_AWP[r]);
            for (new i; i < sizeof GOALS_MEAT; i++)
                PrecacheAnnouncerClip("meat", GOALS_MEAT[i], RULES_AWP[r]);
            for (new i; i < sizeof GOALS_FLAG; i++)
                PrecacheAnnouncerClip("flag", GOALS_FLAG[i], RULES_AWP[r]);
            for (new i; i < sizeof GOALS_POINTS; i++)
                PrecacheAnnouncerClip("points", GOALS_POINTS[i], RULES_AWP[r]);
        }
        return;
    }

    // Regular maps: hitbox rules for every mode plus the arms race formats.
    for (new r; r < sizeof RULES_GAME; r++)
    {
        for (new i; i < sizeof GOALS_TEAM; i++)
            PrecacheAnnouncerClip("team", GOALS_TEAM[i], RULES_GAME[r]);
        for (new i; i < sizeof GOALS_MEAT; i++)
            PrecacheAnnouncerClip("meat", GOALS_MEAT[i], RULES_GAME[r]);
        for (new i; i < sizeof GOALS_FLAG; i++)
            PrecacheAnnouncerClip("flag", GOALS_FLAG[i], RULES_GAME[r]);
        for (new i; i < sizeof GOALS_POINTS; i++)
            PrecacheAnnouncerClip("points", GOALS_POINTS[i], RULES_GAME[r]);
        for (new f; f < sizeof ARMS_FORMATS; f++)
            PrecacheAnnouncerClip("arms", ARMS_FORMATS[f], RULES_GAME[r]);
    }
}

PrecacheAnnouncerClip(const kind[], const goal[], const rule[])
{
    new file[64];
    AnnouncerFileName(file, charsmax(file), kind, goal, rule);
    if (file_exists(file))
        precache_generic(file);
}

public mapm_prepare_votelist(type)
{
    AbortMatchSetup();
}

AbortMatchSetup()
{
    if (g_AwaitingRestart)
    {
        g_AwaitingRestart = false;
        if (g_RevotePending)
            remove_task(TASK_EXTENDED_MODE_RESTART);
        else
            set_cvar_num("sv_restart", 0);
    }
    AbortBallot();
}

public client_disconnected(id)
{
    g_BombardmentNext[id] = 0.0;
    g_BombardmentSuper[id] = false;
    if (g_MatchAuth[id][0] && g_Mode != TEAMDM_MODE_PENDING && !g_MatchWon)
        ArchiveMatchPlayer(id);
    g_MatchAuth[id][0] = 0;
    g_MatchAuthReady[id] = false;
    g_LastMatchTeam[id] = 0;
    g_VoteDarkened[id] = false;
    g_Votes[id] = -1;
    g_Stages[id] = g_Kills[id] = g_Objectives[id] = g_ContributedPoints[id] = 0;
    g_ArmsPeak[id] = 0;
    g_MatchKills[id] = g_MatchDeaths[id] = g_MatchDamage[id] = 0;
    g_MatchMineKills[id] = 0;
    g_Granting[id] = false;
}

public client_authorized(id, const authId[])
{
    g_MatchAuthReady[id] = true;
    if (is_user_bot(id) || is_user_hltv(id) || contain(authId, ":") < 0
        || !(equali(authId, "STEAM_", 6) || equali(authId, "VALVE_", 6)))
        return;

    copy(g_MatchAuth[id], charsmax(g_MatchAuth[]), authId);
    new index, row[MatchPlayer];
    if (!TrieGetCell(g_MatchArchiveIndex, authId, index))
        return;

    ArrayGetArray(g_MatchArchive, index, row);
    if (!row[MATCH_ARCHIVED])
        return;
    row[MATCH_ARCHIVED] = false;
    ArraySetArray(g_MatchArchive, index, row);
    g_Stages[id] = row[MATCH_STAGE];
    g_Kills[id] = row[MATCH_STAGE_KILLS];
    g_ArmsPeak[id] = row[MATCH_PEAK];
    g_MatchKills[id] += row[MATCH_KILLS];
    g_MatchDeaths[id] += row[MATCH_DEATHS];
    g_MatchDamage[id] += row[MATCH_DAMAGE];
    g_MatchMineKills[id] += row[MATCH_MINE_KILLS];
    g_Objectives[id] += row[MATCH_OBJECTIVES];
    g_ContributedPoints[id] += row[MATCH_POINTS];
    if (!g_LastMatchTeam[id])
        g_LastMatchTeam[id] = row[MATCH_TEAM];
    if (ArmsActive() && is_user_alive(id))
        GiveArmsWeapon(id, true);
}

ReadMatchPlayer(id, row[MatchPlayer])
{
    get_user_name(id, row[MATCH_NAME], MAX_NAME_LENGTH - 1);
    copy(row[MATCH_AUTH], sizeof g_MatchAuth[] - 1, g_MatchAuth[id]);
    row[MATCH_SLOT] = id;
    row[MATCH_TEAM] = _:get_member(id, m_iTeam);
    if (row[MATCH_TEAM] != _:TEAM_TERRORIST && row[MATCH_TEAM] != _:TEAM_CT)
        row[MATCH_TEAM] = g_LastMatchTeam[id];
    row[MATCH_STAGE] = g_Stages[id];
    row[MATCH_STAGE_KILLS] = g_Kills[id];
    row[MATCH_PEAK] = g_ArmsPeak[id];
    row[MATCH_KILLS] = g_MatchKills[id];
    row[MATCH_DEATHS] = g_MatchDeaths[id];
    row[MATCH_DAMAGE] = g_MatchDamage[id];
    row[MATCH_MINE_KILLS] = g_MatchMineKills[id];
    row[MATCH_OBJECTIVES] = g_Objectives[id];
    row[MATCH_POINTS] = g_ContributedPoints[id];
}

bool:HasMatchProgress(id)
{
    return g_ArmsPeak[id] || g_MatchKills[id] || g_MatchDeaths[id]
        || g_MatchDamage[id] || g_MatchMineKills[id] || g_Objectives[id] || g_ContributedPoints[id];
}

ArchiveMatchPlayer(id)
{
    new index, row[MatchPlayer];
    if (!IsVoter(id) && !HasMatchProgress(id))
        return;

    ReadMatchPlayer(id, row);
    row[MATCH_SLOT] = 0;
    row[MATCH_ARCHIVED] = true;
    if (TrieGetCell(g_MatchArchiveIndex, g_MatchAuth[id], index))
        ArraySetArray(g_MatchArchive, index, row);
    else
    {
        index = ArrayPushArray(g_MatchArchive, row);
        TrieSetCell(g_MatchArchiveIndex, g_MatchAuth[id], index);
    }
}

public client_putinserver(id)
{
    if (g_MatchWon && IsHuman(id))
        show_motd(id, g_WinnerMotd, "Итоги TeamDM");
}

public OnPlayerSpawn(id)
{
    if (IsVoter(id))
        g_LastMatchTeam[id] = _:get_member(id, m_iTeam);
    if (IsVoteActive() && IsHuman(id))
        SetVoteScreen(id, true);
    if (ArmsActive() && is_user_alive(id))
        GiveArmsWeapon(id, true);
    else if (BombardmentActive() && is_user_alive(id))
        EquipBombardmentPlayer(id);
    else if (LastBulletActive() && is_user_alive(id))
        EquipLastBulletPlayer(id);
}

GiveArmsWeapon(id, bool:onSpawn)
{
    new stage = g_Stages[id];
    rg_remove_all_items(id, false);
    g_Granting[id] = true;
    rg_give_item(id, ARMS_WEAPONS[KNIFE_STAGE]);
    if (stage != KNIFE_STAGE)
    {
        rg_give_item(id, ARMS_WEAPONS[stage]);
        rg_set_user_bpammo(id, g_WeaponIds[stage], 210);
    }
    else if (onSpawn)
        rg_give_item(id, "weapon_flashbang");
    g_Granting[id] = false;
    engclient_cmd(id, ARMS_WEAPONS[stage]);
}

bool:WeaponLoadoutLocked()
{
    return ArmsActive() || BombardmentActive() || LastBulletActive();
}

public OnAcquireItem(id, item)
{
    if (!WeaponLoadoutLocked() || g_Granting[id])
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnGiveAmmo(id, amount, const name[], maxAmmo)
{
    if (!WeaponLoadoutLocked() || g_Granting[id])
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, -1);
    return HC_SUPERCEDE;
}

public OnBuyWeapon(id, WeaponIdType:weapon)
{
    if (!WeaponLoadoutLocked() && !IsGameplayLocked())
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnBuyEquipment(id, slot)
{
    return WeaponLoadoutLocked() || IsGameplayLocked() ? HC_SUPERCEDE : HC_CONTINUE;
}

public OnGiveShield(id, bool:deploy)
{
    return WeaponLoadoutLocked() && !g_Granting[id] ? HC_SUPERCEDE : HC_CONTINUE;
}

public OnDropItem(id, const name[])
{
    if (!WeaponLoadoutLocked() && !IsGameplayLocked())
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnDropCommand(id)
{
    return WeaponLoadoutLocked() || IsGameplayLocked() ? PLUGIN_HANDLED : PLUGIN_CONTINUE;
}

// The meat mode hands out no bomb at all.
public OnGiveC4()
{
    if (!FfaMode())
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, NULLENT);
    return HC_SUPERCEDE;
}

public OnDeathMessage()
{
    new attacker = read_data(1), victim = read_data(2), name[24];
    read_data(4, name, charsmax(name));
    if (TeamDmEnabled() && g_Mode != TEAMDM_MODE_PENDING && !g_MatchWon && attacker != victim
        && equal(name, GIFT_MINE_CLASS) && IsVoter(attacker) && IsVoter(victim))
        g_MatchMineKills[attacker]++;

    if (!ArmsActive())
    {
        if (PlainMatchActive() || MeatMatchActive())
            TrackTeamDeath(attacker, victim);
        return;
    }

    if (attacker == victim || !IsVoter(attacker) || !IsVoter(victim))
        return;
    // A reconnect may join before authorization identifies its original stage.
    if (!g_MatchAuthReady[attacker] || !g_MatchAuthReady[victim])
        return;
    if (!g_ArmsFfa && get_member(attacker, m_iTeam) == get_member(victim, m_iTeam))
        return;

    new stage = g_Stages[attacker], classname[32];
    formatex(classname, charsmax(classname), "weapon_%s", name);
    new WeaponIdType:weapon = WeaponIdType:get_weaponid(classname);
    if (weapon == WEAPON_KNIFE)
    {
        RollBackArmsStage(victim);

        if (stage == KNIFE_STAGE)
        {
            new winner[MAX_NAME_LENGTH];
            get_user_name(attacker, winner, charsmax(winner));
            FinishMatch(winner, "Гонка вооружений<br>Финальное убийство ножом", attacker);
            return;
        }

        AdvanceArmsStage(attacker);
    }
    else if (stage < KNIFE_STAGE && weapon == g_WeaponIds[stage])
    {
        if (++g_Kills[attacker] == KILLS_PER_WEAPON)
            AdvanceArmsStage(attacker);
        else
            g_ArmsPeak[attacker] = max(g_ArmsPeak[attacker], stage * KILLS_PER_WEAPON + g_Kills[attacker]);
    }
    else
        return;

    g_NextHud = 0.0;
}

public NativeRecordMineBlast()
{
    if (!ArmsActive())
        return;

    new owner = get_param(1), victims = get_param(2);
    new bool:canPromote = IsVoter(owner) && g_MatchAuthReady[owner] && is_user_alive(owner)
        && !(victims & (1 << (owner - 1)));
    new TeamName:ownerTeam = canPromote ? get_member(owner, m_iTeam) : TEAM_UNASSIGNED;
    new promotions;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!(victims & (1 << (id - 1))) || !IsVoter(id) || !g_MatchAuthReady[id])
            continue;

        RollBackArmsStage(id);
        if (canPromote && (g_ArmsFfa || get_member(id, m_iTeam) != ownerTeam))
            promotions++;
    }

    // Reaching the final stage is allowed, but only a knife kill wins.
    if (promotions && g_Stages[owner] < KNIFE_STAGE)
        AdvanceArmsStage(owner, promotions);
    g_NextHud = 0.0;
}

RollBackArmsStage(id)
{
    if (g_Stages[id] > 0)
    {
        g_Stages[id]--;
        g_Kills[id] = 0;
    }
}

AdvanceArmsStage(id, stages = 1)
{
    g_Kills[id] = 0;
    g_Stages[id] = min(KNIFE_STAGE, g_Stages[id] + stages);
    g_ArmsPeak[id] = max(g_ArmsPeak[id], g_Stages[id] * KILLS_PER_WEAPON);
    RequestFrame("EquipAfterKill", get_user_userid(id));
}

public EquipAfterKill(userId)
{
    new id = find_player("k", userId);
    if (ArmsActive() && id && is_user_alive(id))
        GiveArmsWeapon(id, false);
}

// Deaths always count, world kills included; only player frags push the teams.
TrackTeamDeath(attacker, victim)
{
    if (!IsVoter(victim))
        return;
    if (1 <= attacker <= MaxClients && !IsHuman(attacker))
        return;
    g_MatchDeaths[victim]++;
    if (!IsVoter(attacker) || (attacker == victim && !BombardmentActive()))
        return;

    // Nominal teams live on in the FFA meat match, so only the team match
    // counts cross-team frags toward its goal.
    new attackerTeam = _:get_member(attacker, m_iTeam);
    if (PlainMatchActive()
        && attackerTeam != _:get_member(victim, m_iTeam) && (attackerTeam == 1 || attackerTeam == 2))
    {
        g_MatchKills[attacker]++;
        g_TeamKills[attackerTeam]++;
        CheckTeamGoal(attackerTeam);
    }
    // Solo frag modes have a shared match target.
    if (MeatMatchActive())
    {
        if (LastBulletActive())
            GrantLastBullet(attacker);
        g_MatchKills[attacker]++;
        CheckMeatGoal(++g_MeatTotalKills);
    }
}

CheckMeatGoal(total)
{
    if (total < g_MeatGoal)
        return;

    new Array:players = BuildResultPlayers();
    if (!ArraySize(players))
    {
        ArrayDestroy(players);
        return;
    }

    new details[128], top[MatchPlayer];
    ArrayGetArray(players, 0, top);
    formatex(details, charsmax(details), "%s<br>Норма %d суммарных убийств выполнена",
        MODE_NAMES[g_Mode - TEAMDM_MODE_PLAIN], g_MeatGoal);
    ShowMatchResult(top[MATCH_NAME], details, players, false);
    ArrayDestroy(players);
    set_task(float(RESULT_SECONDS), "AdvanceAfterResult", TASK_NEXT_MAP);
}

CheckTeamGoal(scoringTeam)
{
    if (g_TeamGoal <= 0 || (g_TeamKills[1] < g_TeamGoal && g_TeamKills[2] < g_TeamGoal))
        return;

    // Both teams past the goal can only happen on one kill: the scorer wins.
    if (g_TeamKills[1] >= g_TeamGoal && g_TeamKills[2] >= g_TeamGoal)
        g_WinTeam = scoringTeam;
    else
        g_WinTeam = g_TeamKills[1] >= g_TeamGoal ? 1 : 2;

    new details[128];
    formatex(details, charsmax(details), "Командный бой<br>Террористы %d : %d Спецназ",
        g_TeamKills[1], g_TeamKills[2]);
    FinishMatch(g_WinTeam == 1 ? "Террористы" : "Спецназ", details, .winningTeam = g_WinTeam);
}

// Damage sums feed the winner MOTD; pre-armor numbers are close enough.
public OnMatchTakeDamage(victim, inflictor, attacker, Float:damage, damageBits)
{
    if (!PlainMatchActive() && !MeatMatchActive())
        return HC_CONTINUE;
    new Float:adjusted = BombardmentPlayerDamage(inflictor, damage);
    new bool:lethal = IsLastBulletHit(victim, inflictor, attacker, damageBits);
    if (lethal)
        adjusted = LastBulletLethalDamage(victim, damage);
    if (adjusted != damage)
        SetHookChainArg(4, ATYPE_FLOAT, adjusted);
    if (attacker == victim || !IsVoter(attacker) || !IsVoter(victim))
        return HC_CONTINUE;
    if ((damageBits & DMG_GRENADE) && inflictor > MaxClients && pev_valid(inflictor))
    {
        new classname[24];
        get_entvar(inflictor, var_classname, classname, charsmax(classname));
        if (equal(classname, GIFT_MINE_CLASS))
            return HC_CONTINUE;
    }
    // Friendly fire is off in the team match: hits on teammates deal no
    // damage and must not inflate the MOTD numbers.
    if (g_Mode == TEAMDM_MODE_PLAIN && get_member(attacker, m_iTeam) == get_member(victim, m_iTeam))
        return HC_CONTINUE;
    new Float:creditedDamage = lethal ? (Float:get_entvar(victim, var_health)) : adjusted;
    g_MatchDamage[attacker] += floatround(creditedDamage);
    return HC_CONTINUE;
}

// CS takes a frag away for team kills; every FFA mode counts each kill.
public OnMeatKilledPre(victim, attacker, gib)
{
    if (!FfaMode() || attacker < 1 || attacker > MaxClients || !is_user_connected(attacker))
        return;
    g_FragsBefore[attacker] = get_entvar(attacker, var_frags);
}

public OnMeatKilled(victim, attacker, gib)
{
    if (!FfaMode() || attacker < 1 || attacker > MaxClients || attacker == victim
        || !is_user_connected(attacker) || !is_user_connected(victim))
        return;
    if (get_member(attacker, m_iTeam) != get_member(victim, m_iTeam))
        return;
    set_entvar(attacker, var_frags, g_FragsBefore[attacker] + 1.0);
}

FinishMatch(const winner[], const details[], winnerId = 0, winningTeam = 0)
{
    new Array:players = BuildResultPlayers(winnerId);
    ShowMatchResult(winner, details, players, false, winningTeam);
    ArrayDestroy(players);
    set_task(float(RESULT_SECONDS), "AdvanceAfterResult", TASK_NEXT_MAP);
}

public mapm_intermission_delay()
{
    g_MapIntermission = true;
    AbortMatchSetup();
    remove_task(TASK_NEXT_MAP);
    remove_task(TASK_EXTENSION_RESET);
    if (g_MatchWon)
        return max(0, floatround(g_ResultUntil - get_gametime(), floatround_ceil));
    if (!TeamDmEnabled() || g_Mode == TEAMDM_MODE_PENDING
        || (g_Mode == TEAMDM_MODE_PLAIN && !PlainMatchActive()))
        return 0;

    new Array:players = BuildResultPlayers();
    new leader[MAX_NAME_LENGTH], details[160], mode[40];
    GetModeName(g_Mode, mode, charsmax(mode));
    copy(leader, charsmax(leader), "Ничья");
    if (g_Mode == TEAMDM_MODE_ARMS || SoloFragsMode(g_Mode))
    {
        new first[MatchPlayer], second[MatchPlayer], count = ArraySize(players);
        if (count)
        {
            ArrayGetArray(players, 0, first);
            if (count > 1)
                ArrayGetArray(players, 1, second);
            if (ResultScore(first) > 0 && (count == 1 || ResultScore(first) > ResultScore(second)))
                copy(leader, charsmax(leader), first[MATCH_NAME]);
        }
        if (g_Mode == TEAMDM_MODE_ARMS)
            formatex(details, charsmax(details), "%s<br>Карта завершена до финального убийства ножом", mode);
        else
            formatex(details, charsmax(details), "%s<br>Суммарные убийства %d / %d · Личный результат лидера: %d",
                mode, g_MeatTotalKills, g_MeatGoal, first[MATCH_KILLS]);
    }
    else
    {
        new terrorists = g_Mode == TEAMDM_MODE_PLAIN ? g_TeamKills[1] : g_ObjectiveScore[1];
        new counterTerrorists = g_Mode == TEAMDM_MODE_PLAIN ? g_TeamKills[2] : g_ObjectiveScore[2];
        if (terrorists != counterTerrorists)
            copy(leader, charsmax(leader), terrorists > counterTerrorists ? "Террористы" : "Спецназ");
        formatex(details, charsmax(details), "%s<br>Террористы %d : %d Спецназ", mode, terrorists, counterTerrorists);
    }

    ShowMatchResult(leader, details, players, true);
    ArrayDestroy(players);
    return RESULT_SECONDS;
}

ShowMatchResult(const winner[], const details[], Array:players, bool:mapEnded, winningTeam = 0)
{
    g_MatchWon = true;
    if (!mapEnded)
        g_NextMap[0] = 0;
    g_ResultUntil = get_gametime() + float(RESULT_SECONDS);
    SaveTeamDmMatch(players, mapEnded, winningTeam);
    new ignored;
    ExecuteForward(g_ResultForward, ignored);
    BuildWinnerMotd(winner, details, players, mapEnded);
    for (new id = 1; id <= MaxClients; id++)
        if (IsHuman(id))
        {
            ClearSyncHud(id, g_Hud);
            ClearSyncHud(id, g_ScoreHud[0]);
            ClearSyncHud(id, g_ScoreHud[1]);
            show_motd(id, g_WinnerMotd, "Итоги TeamDM");
        }
}

BuildWinnerMotd(const winner[], const details[], Array:players, bool:mapEnded)
{
    new bool:arms = g_Mode == TEAMDM_MODE_ARMS, bool:points = g_Mode == TEAMDM_MODE_POINTS;
    new bool:stats = g_Mode == TEAMDM_MODE_PLAIN || SoloFragsMode(g_Mode);
    new row[MatchPlayer], name[75], metric[128], pointsCell[48], header[80];
    EscapeMotdName(winner, name, charsmax(name));
    if (stats)
        copy(header, charsmax(header), "<th>Убийств</th><th>Смертей</th><th>У/С</th><th>Урон</th>");
    else
        formatex(header, charsmax(header), "<th>%s</th>%s",
            arms ? "Этап" : (points ? "Захваты" : "Доставки"), points ? "<th>Очки</th>" : "");
    new len = formatex(g_WinnerMotd, charsmax(g_WinnerMotd),
        "<meta charset=utf-8><style>body{background:#10182b;color:#e8f2ff;font:14px Segoe UI,Verdana,sans-serif;text-align:center}h1{color:#ffd55d;font-size:34px;margin:6px 0}table{margin:auto;width:90%%;border-collapse:collapse;background:#1a2945;font:14px Segoe UI,Verdana,sans-serif}td,th{padding:5px;border-bottom:1px solid #375071}.first{background:#694815;color:#fff4bb;font-size:19px;font-weight:bold}</style><b>%s</b><h1%s>%s</h1><p>%s</p><table><tr><th>Место</th><th>Игрок</th>%s<th>Убито подарками</th></tr>",
        mapEnded ? "КАРТА ЗАВЕРШЕНА" : "ПОБЕДА", arms ? " style=font-size:44px" : "", name, details, header);

    new limit = RESULT_LIMIT;
    if (stats)
        limit = SoloFragsMode(g_Mode) ? MEAT_STATS_ROWS : TEAM_STATS_ROWS;
    for (new index, place = 1; index < ArraySize(players) && place <= limit; index++)
    {
        ArrayGetArray(players, index, row);
        if (g_Mode == TEAMDM_MODE_PLAIN && g_WinTeam && row[MATCH_TEAM] != g_WinTeam)
            continue;

        EscapeMotdName(row[MATCH_NAME], name, charsmax(name));
        if (stats)
        {
            // Integer ratio math: kills*100/deaths keeps the two decimals.
            new ratio = row[MATCH_KILLS] * 100 / max(row[MATCH_DEATHS], 1);
            formatex(metric, charsmax(metric), "<td>%d</td><td>%d</td><td>%d.%02d</td><td>%d</td>",
                row[MATCH_KILLS], row[MATCH_DEATHS], ratio / 100, ratio % 100, row[MATCH_DAMAGE]);
            len += formatex(g_WinnerMotd[len], charsmax(g_WinnerMotd) - len,
                "<tr%s><td>%d</td><td>%s</td>%s<td>%d</td></tr>",
                place == 1 ? " class=first" : "", place, name, metric, row[MATCH_MINE_KILLS]);
            place++;
            continue;
        }
        if (arms)
        {
            new stage = row[MATCH_STAGE];
            if (stage == KNIFE_STAGE)
                formatex(metric, charsmax(metric), "%d/%d · %s", stage + 1, sizeof ARMS_WEAPONS, ARMS_LABELS[stage]);
            else
                formatex(metric, charsmax(metric), "%d/%d · %s (%d/%d)",
                    stage + 1, sizeof ARMS_WEAPONS, ARMS_LABELS[stage], row[MATCH_STAGE_KILLS], KILLS_PER_WEAPON);
        }
        else
            num_to_str(row[MATCH_OBJECTIVES], metric, charsmax(metric));

        if (points)
        {
            new units = row[MATCH_POINTS], fraction = units % TEAMDM_POINT_PRECISION;
            if (fraction)
                formatex(pointsCell, charsmax(pointsCell), "<td>%d,%02d</td>", units / TEAMDM_POINT_PRECISION, fraction);
            else
                formatex(pointsCell, charsmax(pointsCell), "<td>%d</td>", units / TEAMDM_POINT_PRECISION);
        }

        len += formatex(g_WinnerMotd[len], charsmax(g_WinnerMotd) - len, "<tr%s><td>%d</td><td>%s</td><td>%s</td>%s<td>%d</td></tr>",
            place == 1 ? " class=first" : "", place, name, metric, pointsCell, row[MATCH_MINE_KILLS]);
        place++;
    }
    add(g_WinnerMotd, charsmax(g_WinnerMotd), "</table>");
}

Array:BuildResultPlayers(winnerId = 0)
{
    new Array:players = ArrayCreate(MatchPlayer);
    new row[MatchPlayer];
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsHuman(id) || (!IsVoter(id) && !HasMatchProgress(id)))
            continue;
        ReadMatchPlayer(id, row);
        ArrayPushArray(players, row);
    }
    for (new index; index < ArraySize(g_MatchArchive); index++)
    {
        ArrayGetArray(g_MatchArchive, index, row);
        if (row[MATCH_ARCHIVED])
            ArrayPushArray(players, row);
    }
    new preferred[1];
    preferred[0] = winnerId;
    ArraySortEx(players, "CompareResultPlayers", preferred, sizeof preferred);
    return players;
}

ResultScore(const row[MatchPlayer])
{
    switch (g_Mode)
    {
        case TEAMDM_MODE_ARMS: return row[MATCH_STAGE] * KILLS_PER_WEAPON + row[MATCH_STAGE_KILLS];
        case TEAMDM_MODE_POINTS: return row[MATCH_POINTS];
        case TEAMDM_MODE_FLAG: return row[MATCH_OBJECTIVES];
    }
    return row[MATCH_KILLS];
}

public CompareResultPlayers(Array:players, const left[MatchPlayer], const right[MatchPlayer], const preferred[], size)
{
    if (preferred[0] && (left[MATCH_SLOT] == preferred[0]) != (right[MATCH_SLOT] == preferred[0]))
        return left[MATCH_SLOT] == preferred[0] ? -1 : 1;

    new leftScore = ResultScore(left), rightScore = ResultScore(right);
    if (leftScore != rightScore)
        return leftScore > rightScore ? -1 : 1;
    if (g_Mode == TEAMDM_MODE_PLAIN || SoloFragsMode(g_Mode))
    {
        if (left[MATCH_DEATHS] != right[MATCH_DEATHS])
            return left[MATCH_DEATHS] < right[MATCH_DEATHS] ? -1 : 1;
        if (left[MATCH_DAMAGE] != right[MATCH_DAMAGE])
            return left[MATCH_DAMAGE] > right[MATCH_DAMAGE] ? -1 : 1;
    }
    if (g_Mode == TEAMDM_MODE_POINTS && left[MATCH_OBJECTIVES] != right[MATCH_OBJECTIVES])
        return left[MATCH_OBJECTIVES] > right[MATCH_OBJECTIVES] ? -1 : 1;
    return strcmp(left[MATCH_NAME], right[MATCH_NAME], true);
}

EscapeMotdName(const source[], target[], maxlength)
{
    new i, len;
    for (; source[i] && len <= maxlength - 5; i++)
    {
        switch (source[i])
        {
            case '&': len += copy(target[len], maxlength - len, "&amp;");
            case '<': len += copy(target[len], maxlength - len, "&lt;");
            case '>': len += copy(target[len], maxlength - len, "&gt;");
            default: target[len++] = source[i];
        }
    }

    // Drop an incomplete UTF-8 character at the byte limit.
    while (i > 0 && (source[i] & 0xC0) == 0x80)
    {
        i--;
        len--;
    }
    target[len] = 0;
}

public AdvanceAfterResult()
{
    if (g_MapIntermission || task_exists(TASK_EXTENSION_RESET))
        return;
    if (g_NextMap[0] && is_map_valid(g_NextMap))
    {
        server_cmd("changelevel ^"%s^"", g_NextMap);
        return;
    }
    if (!is_vote_started())
        mapm_start_vote(VOTE_BY_CMD);
}

public mapm_map_extended()
{
    if (!g_MatchWon || g_MapIntermission || task_exists(TASK_EXTENSION_RESET))
        return;
    remove_task(TASK_NEXT_MAP);
    set_task(floatmax(0.1, g_ResultUntil - get_gametime()), "ResetMatchAfterExtension", TASK_EXTENSION_RESET);
}

public ResetMatchAfterExtension()
{
    if (!g_MatchWon || g_MapIntermission)
        return;

    g_Mode = g_SelectedMode = TEAMDM_MODE_PENDING;
    g_MatchWon = g_ModeVoteDone = g_HeadsOnly = g_PendingHeads = g_ArmsFfa = false;
    g_ExplosiveAmmo = g_PendingExplosive = true;
    g_FlagGoal = g_PointsGoal = g_TeamGoal = g_PendingTeamGoal = g_MeatGoal = g_PendingMeatGoal = 0;
    g_NextMap[0] = 0;
    g_RevotePending = true;
    AbortMatchSetup();
    ResetMatchStats();
    RestoreFfaSettings();
    new ignored;
    ExecuteForward(g_MatchResetForward, ignored);

    // Reset frags, deaths and equipment even if the next vote is waiting for players.
    SaveModeRestartClock();
    set_member_game(m_bCompleteReset, true);
    rg_restart_round();
    RestoreModeRestartClock();
}

public mapm_vote_canceled(type)
{
    if (!g_MatchWon || g_MapIntermission || task_exists(TASK_NEXT_MAP) || task_exists(TASK_EXTENSION_RESET))
        return;

    new current[32], fallback[32];
    get_mapname(current, charsmax(current));
    get_cvar_string("amx_nextmap", fallback, charsmax(fallback));
    if (is_map_valid(fallback) && !equali(current, fallback))
        copy(g_NextMap, charsmax(g_NextMap), fallback);
    set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
}

public mapm_vote_finished(const map[], type, totalVotes)
{
    if (g_MapIntermission || task_exists(TASK_EXTENSION_RESET))
        return;
    new current[32];
    get_mapname(current, charsmax(current));
    if (!is_vote_finished() || equali(current, map))
    {
        g_NextMap[0] = 0;
        return;
    }
    if (!is_map_valid(map))
    {
        g_NextMap[0] = 0;
        if (g_MatchWon && !task_exists(TASK_NEXT_MAP))
            set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
        return;
    }
    copy(g_NextMap, charsmax(g_NextMap), map);
    if (g_MatchWon && !task_exists(TASK_NEXT_MAP))
        set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
}

public OnPlayerCommand(id, command, seed)
{
    if (!IsGameplayLocked() || !is_user_alive(id))
        return FMRES_IGNORED;

    set_uc(command, UC_ForwardMove, 0.0);
    set_uc(command, UC_SideMove, 0.0);
    set_uc(command, UC_UpMove, 0.0);
    set_uc(command, UC_Buttons, 0);
    set_uc(command, UC_Impulse, 0);
    new Float:velocity[3];
    set_entvar(id, var_velocity, velocity);
    return FMRES_HANDLED;
}

public OnPlayerTakeDamage()
{
    if (!IsGameplayLocked())
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnPlayerTraceAttack(victim, attacker, Float:damage, Float:direction[3], trace, damageType)
{
    if (!g_HeadsOnly || !TeamDmEnabled() || !(damageType & DMG_BULLET)
        || attacker < 1 || attacker > MaxClients || !is_user_connected(attacker)
        || get_tr2(trace, TR_iHitgroup) == HIT_HEAD)
        return HC_CONTINUE;

    new item = get_member(attacker, m_pActiveItem);
    if (item <= 0)
        return HC_CONTINUE;
    // Explosive AWP rounds kill from any hitbox, even in heads-only rounds.
    if (g_AwpMap && WeaponIdType:get_member(item, m_iId) == WEAPON_AWP)
        return HC_CONTINUE;
    new InventorySlotType:slot = rg_get_weapon_info(WeaponIdType:get_member(item, m_iId), WI_SLOT);
    return slot == PRIMARY_WEAPON_SLOT || slot == PISTOL_SLOT ? HC_SUPERCEDE : HC_CONTINUE;
}
