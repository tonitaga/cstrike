#include <amxmodx>
#include <fakemeta>
#include <map_manager>
#include <reapi>
#include <incom_teamdm_shooting>
#include <incom_teamdm_layout>
#include <incom_spawn_points>

enum _:Ballot
{
    BALLOT_NONE,
    BALLOT_MODE,
    BALLOT_FLAGS,
    BALLOT_POINTS,
    BALLOT_ARMS,
    BALLOT_TEAMGOAL,
    BALLOT_MEATGOAL,
    BALLOT_SHOOTING
};

new const COUNTDOWN_SOUNDS[][] =
{
    "sound/fvox/one.wav", "sound/fvox/two.wav", "sound/fvox/three.wav",
    "sound/fvox/four.wav", "sound/fvox/five.wav"
};

new const MODE_NAMES[][] = {"Командный бой", "Захват флага", "Гонка вооружений", "Захват точек", "Мясорубка"};
// Same team palette the capture zones and the flag use: gold neutral,
// red Terrorists, blue Counter-Terrorists.
new const TEAM_HUD_COLORS[3][3] = {{240, 216, 118}, {255, 65, 65}, {60, 170, 255}};
new const DE_PLAIN_NAME[] = "Обычный режим";
new const FLAG_GOALS[] = {10, 15, 20, 30};
new const POINT_GOALS[] = {300, 400, 500};
// Team match lasts until one team lands the voted number of kills.
new const TEAM_GOALS[] = {100, 150, 200};
// Meat match counts every player's kills together against one shared goal.
new const MEAT_GOALS[] = {200, 250, 300};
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
const RESULT_SECONDS = 7;
const TASK_NEXT_MAP = 28160;
const FADE_STAY_OUT = 4;
// One vote slot per possible menu choice across all ballots.
const MAX_BALLOT_CHOICES = 5;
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

new g_TeamDm, g_VoteTime, g_MinPlayers, g_VoteDelay, g_MeatMinSpawns, g_Hud, g_ResultForward;
new g_ScoreHud[3];
new g_ScreenFade, g_LastCountdown;
new bool:g_VoteDarkened[MAX_PLAYERS + 1], bool:g_SendingVoteFade;
new g_Mode, g_SelectedMode, g_FlagGoal, g_PointsGoal, g_TeamGoal, g_PendingTeamGoal, g_MeatGoal, g_PendingMeatGoal, g_Ballot, g_Menu = -1, g_MenuCallback;
new g_Votes[MAX_PLAYERS + 1], g_Stages[MAX_PLAYERS + 1], g_Kills[MAX_PLAYERS + 1];
new bool:g_Granting[MAX_PLAYERS + 1], WeaponIdType:g_WeaponIds[sizeof ARMS_WEAPONS];
new g_ModeChoices[sizeof MODE_NAMES], g_ModeChoiceCount;
new bool:g_HasLayout;
new bool:g_DeMap, bool:g_CsMap, bool:g_BlockedMap, bool:g_HasSpawns, bool:g_ArmsFfa;
new bool:g_AwpMap;
new g_SpawnCount, g_FriendlyFire, g_PreviousFriendlyFire, g_FreeForAll, g_PreviousFreeForAll;
new bool:g_FriendlyFireChanged, bool:g_FreeForAllChanged, bool:g_SemiclipOff, bool:g_DePlainDone;
new bool:g_HeadsOnly, bool:g_PendingHeads, bool:g_ExplosiveAmmo = true, bool:g_PendingExplosive = true;
new bool:g_AmmoMap, bool:g_AwaitingRestart, bool:g_MatchWon;
new Float:g_FragsBefore[MAX_PLAYERS + 1];
new Float:g_ReadyAt, Float:g_PrepareUntil, Float:g_Deadline, Float:g_NextMenu, Float:g_NextHud;
new Float:g_NextAvailability;
const RESULT_LIMIT = 5;
new g_Objectives[MAX_PLAYERS + 1], g_ContributedPoints[MAX_PLAYERS + 1];
// Per-match scoreboard feeding the winner MOTD: kills, deaths and damage.
new g_TeamKills[3], g_WinTeam, g_MeatTotalKills;
new g_MatchKills[MAX_PLAYERS + 1], g_MatchDeaths[MAX_PLAYERS + 1], g_MatchDamage[MAX_PLAYERS + 1];
// Winner MOTD grows past the stock 1536 constant on full teams: keep room
// for every row, AMXX show_motd chunks long pages on its own.
new g_WinnerMotd[4096], g_NextMap[32];
// Match announcer (docs/announcer.md): one clip per mode combination.
new Float:g_AnnouncerUntil;
new bool:g_HudFlip;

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
    register_native("incom_teamdm_flag_win", "NativeFlagWin");
    register_native("incom_teamdm_points_goal", "NativePointsGoal");
    register_native("incom_teamdm_points_win", "NativePointsWin");
}

public plugin_precache()
{
    new map[32];
    get_mapname(map, charsmax(map));
    g_DeMap = equali(map, "de_", 3) != 0;
    g_CsMap = equali(map, "cs_", 3) != 0;
    g_AwpMap = containi(map, "awp") >= 0;
    // awp/35hp maps vote for ammo instead of hitbox rules and skip the arms race.
    g_AmmoMap = g_AwpMap || containi(map, "35hp") >= 0;
    // Announcer recordings are optional: missing combinations are simply
    // skipped. The mp3 channel never collides with gameplay sounds, unlike
    // the engine sound channel that weapon fire kept cutting mid-sentence.
    // cs_* maps never vote, so no announcer clips are precached there.
    if (!g_CsMap)
        PrecacheAnnouncerClips();
    // Mode voting runs on TeamDM maps and, for the meat mode only, on de_* maps.
    if (!g_CsMap)
        for (new i; i < sizeof COUNTDOWN_SOUNDS; i++)
            precache_generic(COUNTDOWN_SOUNDS[i]);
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
    g_MenuCallback = menu_makecallback("AllowVoteItem");
    register_event("DeathMsg", "OnDeathMessage", "a");
    register_forward(FM_CmdStart, "OnPlayerCommand");
    RegisterHookChain(RG_CSGameRules_RestartRound, "OnRoundRestart");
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

// False once the ammo vote picks «Обычные» on awp maps: AWP shots stop exploding.
public NativeExplosiveAmmo()
{
    return g_ExplosiveAmmo;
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
    FinishMatch(team == 1 ? "Террористы" : "Спецназ", details);
    return 1;
}

public NativePointsGoal()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_POINTS ? g_PointsGoal : 0;
}

public NativePointsWin()
{
    if (!TeamDmEnabled() || g_Mode != TEAMDM_MODE_POINTS || g_MatchWon)
        return 0;

    new team = get_param(1), terrorists = get_param(2), counterTerrorists = get_param(3);
    new details[128];
    formatex(details, charsmax(details), "Захват точек<br>Террористы %d : %d Спецназ",
        terrorists, counterTerrorists);
    FinishMatch(team == 1 ? "Террористы" : "Спецназ", details);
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
    if (g_Mode == TEAMDM_MODE_MEAT)
        return true;
    return g_Mode == TEAMDM_MODE_ARMS && g_ArmsFfa;
}

// Voting happens on TeamDM maps and on de_* maps with enough meat spawn points.
bool:VoteAllowed()
{
    if (g_BlockedMap || g_DePlainDone || g_CsMap)
        return false;
    if (g_DeMap)
        return g_HasSpawns;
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
    if (g_DeMap && mode == TEAMDM_MODE_PLAIN)
        copy(name, length, DE_PLAIN_NAME);
    else
        copy(name, length, MODE_NAMES[mode - TEAMDM_MODE_PLAIN]);
}

public UpdateMatch()
{
    new Float:now = get_gametime();
    new bool:plain = PlainMatchActive();
    new bool:meat = MeatMatchActive();
    if ((ArmsActive() || plain || meat) && now >= g_NextHud)
    {
        g_NextHud = now + 0.8;
        // Bottom center, exactly where the removed AES bonus hint lived:
        // redrawn faster than its holdtime, so the lines never flicker.
        // Three stacked messages, one per line, to color them separately.
        new Float:lineY[3];
        lineY[0] = 0.87;
        lineY[1] = 0.90;
        lineY[2] = 0.93;

        for (new id = 1; id <= MaxClients; id++)
        {
            new team = 0, enemy = 0;

            if (!IsVoter(id))
                continue;
            team = _:get_member(id, m_iTeam);
            enemy = 3 - team;

            new header[96], line2[64], line3[64];

            if (plain)
            {
                new lead = g_TeamKills[team] - g_TeamKills[enemy];
                if (lead > 0)
                    formatex(header, charsmax(header), "КОМАНДНЫЙ БОЙ • цель %d • Вы ведёте +%d", g_TeamGoal, lead);
                else if (lead < 0)
                    formatex(header, charsmax(header), "КОМАНДНЫЙ БОЙ • цель %d • Вы отстаёте %d", g_TeamGoal, -lead);
                else
                    formatex(header, charsmax(header), "КОМАНДНЫЙ БОЙ • цель %d • Равный счёт", g_TeamGoal);

                formatex(line2, charsmax(line2), "Ваша команда %d/%d", g_TeamKills[team], g_TeamGoal);
                formatex(line3, charsmax(line3), "Соперники %d/%d", g_TeamKills[enemy], g_TeamGoal);
            }
            else if (meat)
            {
                formatex(header, charsmax(header), "МЯСОРУБКА • норма %d", g_MeatGoal);
                formatex(line2, charsmax(line2), "Сделано: %d/%d", g_MeatTotalKills, g_MeatGoal);

                new top = 0;
                for (new i = 1; i <= MaxClients; i++)
                    if (IsVoter(i) && g_MatchKills[i] > top)
                        top = g_MatchKills[i];
                formatex(line3, charsmax(line3), "Ты: %d • Лидер: %d", g_MatchKills[id], top);
            }
            else
            {
                new stage = g_Stages[id];
                new leaderStage = 0;
                for (new i = 1; i <= MaxClients; i++)
                    if (IsVoter(i) && g_Stages[i] > leaderStage)
                        leaderStage = g_Stages[i];
                formatex(header, charsmax(header), "ГОНКА%s • этап %d/%d • %s",
                    g_ArmsFfa ? " (Мясорубка)" : "", stage + 1, sizeof ARMS_WEAPONS, ARMS_LABELS[stage]);
                if (stage == KNIFE_STAGE)
                    formatex(line2, charsmax(line2), "Финал: убийство ножом");
                else
                    formatex(line2, charsmax(line2), "До следующего оружия: %d/%d", g_Kills[id], KILLS_PER_WEAPON);
                formatex(line3, charsmax(line3), "Лидер: этап %d", leaderStage + 1);
            }

            // Line colors: header gold when leading, soft red when behind;
            // score lines in team colors; meat/arms progress lines shift to
            // gold and then red as the goal approaches, pulsing on the finish
            // stretch so the endgame catches the eye.
            new hr = 240, hg = 216, hb = 118;
            new r2 = 220, g2 = 220, b2 = 220;
            new r3 = 220, g3 = 220, b3 = 220;

            if (plain)
            {
                new lead = g_TeamKills[team] - g_TeamKills[enemy];
                if (lead < 0)
                {
                    hr = 255; hg = 120; hb = 120;
                }
                else if (lead == 0)
                {
                    hr = 220; hg = 220; hb = 220;
                }

                // Team lines in team colors, pulsing gold on the finish stretch.
                r2 = TEAM_HUD_COLORS[team][0]; g2 = TEAM_HUD_COLORS[team][1]; b2 = TEAM_HUD_COLORS[team][2];
                r3 = TEAM_HUD_COLORS[enemy][0]; g3 = TEAM_HUD_COLORS[enemy][1]; b3 = TEAM_HUD_COLORS[enemy][2];

                if (g_TeamGoal - g_TeamKills[team] <= 10 && g_HudFlip)
                {
                    r2 = 240; g2 = 216; b2 = 118;
                }
                if (g_TeamGoal - g_TeamKills[enemy] <= 10 && g_HudFlip)
                {
                    r3 = 240; g3 = 216; b3 = 118;
                }
            }
            else if (meat)
            {
                new progress = g_MeatTotalKills * 100 / g_MeatGoal;

                if (g_MeatGoal - g_MeatTotalKills <= 25)
                {
                    // Finish stretch: pulse red <-> gold.
                    if (g_HudFlip)
                    {
                        r2 = 255; g2 = 80; b2 = 80;
                    }
                    else
                    {
                        r2 = 240; g2 = 216; b2 = 118;
                    }
                }
                else if (progress >= 85)
                {
                    r2 = 255; g2 = 80; b2 = 80;
                }
                else if (progress >= 50)
                {
                    r2 = 240; g2 = 216; b2 = 118;
                }
            }
            else if (g_Kills[id] > 0)
            {
                r2 = 240; g2 = 216; b2 = 118;
            }

            set_hudmessage(hr, hg, hb, -1.0, lineY[0], 0, 0.0, 1.0, 0.0, 0.0, -1);
            ShowSyncHudMsg(id, g_ScoreHud[0], header);
            set_hudmessage(r2, g2, b2, -1.0, lineY[1], 0, 0.0, 1.0, 0.0, 0.0, -1);
            ShowSyncHudMsg(id, g_ScoreHud[1], line2);
            set_hudmessage(r3, g3, b3, -1.0, lineY[2], 0, 0.0, 1.0, 0.0, 0.0, -1);
            ShowSyncHudMsg(id, g_ScoreHud[2], line3);
        }

        // One flip per drawn frame: the pulse alternates between draws.
        g_HudFlip = !g_HudFlip;
    }

    if (g_Mode != TEAMDM_MODE_PENDING || g_AwaitingRestart || g_MatchWon)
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

    if (g_Ballot == BALLOT_NONE)
    {
        if (players < clamp(get_pcvar_num(g_MinPlayers), 1, MaxClients))
        {
            AbortBallot();
            return;
        }
        if (g_ReadyAt == 0.0)
            g_ReadyAt = now + float(clamp(get_pcvar_num(g_VoteDelay), 0, 300));
        if (now >= g_ReadyAt)
            UpdateVotePreparation(now);
        return;
    }

    if (!players)
    {
        AbortBallot();
        return;
    }

    if (now >= g_Deadline || total == players)
        FinishBallot(votes, total);
    else if (now >= g_NextMenu)
        RefreshBallot(votes, total);
}

UpdateVotePreparation(Float:now)
{
    if (g_PrepareUntil == 0.0)
    {
        g_PrepareUntil = now + float(sizeof COUNTDOWN_SOUNDS);
        g_LastCountdown = 0;
    }
    if (now >= g_PrepareUntil)
    {
        g_PrepareUntil = 0.0;
        StartBallot(BALLOT_MODE);
        return;
    }

    new remaining = clamp(floatround(g_PrepareUntil - now, floatround_ceil), 1, sizeof COUNTDOWN_SOUNDS);
    new bool:announce = remaining != g_LastCountdown;
    g_LastCountdown = remaining;
    set_hudmessage(90, 245, 100, -1.0, 0.30, 0, 0.0, 1.05, 0.0, 0.0, -1);
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsHuman(id))
            continue;

        new bool:justJoined = !g_VoteDarkened[id];
        if (justJoined)
            SetVoteScreen(id, true);
        if (announce || justJoined)
        {
            ShowSyncHudMsg(id, g_Hud, "Голосование за режим через %d", remaining);
            rg_send_audio(id, COUNTDOWN_SOUNDS[remaining - 1]);
        }
    }
}

StartBallot(ballot)
{
    g_Ballot = ballot;
    g_Deadline = get_gametime() + float(clamp(get_pcvar_num(g_VoteTime), 1, 60));
    arrayset(g_Votes, -1, sizeof g_Votes);

    switch (ballot)
    {
        case BALLOT_MODE:
        {
            g_ModeChoiceCount = 0;
            if (g_DeMap)
            {
                // de_* maps only choose between their normal rules and the meat mode.
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_PLAIN;
                if (g_HasSpawns)
                    g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_MEAT;
            }
            else
            {
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_PLAIN;
                g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_FLAG;
                // AWP hitboxes mean nothing on awp/35hp maps: every AWP shot is
                // explosive and 35hp rounds are knife fights, so no arms race.
                if (!g_AmmoMap)
                    g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_ARMS;
                if (g_HasLayout)
                    g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_POINTS;
                if (g_HasSpawns)
                    g_ModeChoices[g_ModeChoiceCount++] = TEAMDM_MODE_MEAT;
            }
            g_Menu = menu_create(g_DeMap ? "Выберите режим карты" : "TeamDM: выберите режим", "SubmitVote");
        }
        case BALLOT_FLAGS: g_Menu = menu_create("Сколько флагов нужно для победы?", "SubmitVote");
        case BALLOT_POINTS: g_Menu = menu_create("Сколько очков нужно для победы?", "SubmitVote");
        case BALLOT_ARMS: g_Menu = menu_create("Гонка вооружений: как играем?", "SubmitVote");
        case BALLOT_TEAMGOAL:
        {
            g_Menu = menu_create("Командный бой: сколько убийств до победы?", "SubmitVote");
        }
        case BALLOT_MEATGOAL:
        {
            g_Menu = menu_create("Мясорубка: сколько убийств сделаем?", "SubmitVote");
        }
        case BALLOT_SHOOTING: g_Menu = menu_create(g_AwpMap ? "Вид патронов" : "Как стреляем?", "SubmitVote");
    }
    // A nonzero key mask keeps the menu visible after all vote choices are disabled.
    menu_setprop(g_Menu, MPROP_EXIT, MEXIT_FORCE);
    menu_setprop(g_Menu, MPROP_EXITNAME, "Закрыть");
    for (new i; i < ChoiceCount(); i++)
        menu_additem(g_Menu, "-", "", 0, g_MenuCallback);

    new votes[MAX_BALLOT_CHOICES];
    RefreshBallot(votes, 0);
}

ChoiceCount()
{
    switch (g_Ballot)
    {
        case BALLOT_MODE: return g_ModeChoiceCount;
        case BALLOT_FLAGS: return sizeof FLAG_GOALS;
        case BALLOT_POINTS: return sizeof POINT_GOALS;
        case BALLOT_ARMS: return sizeof ARMS_MODE_NAMES;
        case BALLOT_TEAMGOAL: return sizeof TEAM_GOALS;
        case BALLOT_MEATGOAL: return sizeof MEAT_GOALS;
    }
    return sizeof SHOOTING_NAMES;
}

RefreshBallot(const votes[MAX_BALLOT_CHOICES], total)
{
    new Float:now = get_gametime();
    new remaining = max(1, floatround(g_Deadline - now, floatround_ceil));
    g_NextMenu = g_Deadline - float(remaining - 1);
    new choice[80], label[104];
    for (new i; i < ChoiceCount(); i++)
    {
        switch (g_Ballot)
        {
            case BALLOT_MODE: GetModeName(g_ModeChoices[i], choice, charsmax(choice));
            case BALLOT_FLAGS: formatex(choice, charsmax(choice), "%d флагов", FLAG_GOALS[i]);
            case BALLOT_POINTS: formatex(choice, charsmax(choice), "%d очков", POINT_GOALS[i]);
            case BALLOT_ARMS: copy(choice, charsmax(choice), ARMS_MODE_NAMES[i]);
            case BALLOT_TEAMGOAL: formatex(choice, charsmax(choice), "%d убийств", TEAM_GOALS[i]);
            case BALLOT_MEATGOAL: formatex(choice, charsmax(choice), "%d убийств", MEAT_GOALS[i]);
            case BALLOT_SHOOTING:
            {
                if (g_AwpMap)
                    copy(choice, charsmax(choice), AMMO_NAMES[i]);
                else
                    copy(choice, charsmax(choice), SHOOTING_NAMES[i]);
            }
        }
        formatex(label, charsmax(label), "%s (%d%%)", choice, total ? (votes[i] * 100 + total / 2) / total : 0);
        menu_item_setname(g_Menu, i, label);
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
            set_hudmessage(90, 245, 100, -1.0, 0.30, 0, 0.0, 1.25, 0.0, 0.0, -1);
            ShowSyncHudMsg(id, g_Hud, "До конца голосования: %d с", remaining);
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

FinishBallot(const votes[MAX_BALLOT_CHOICES], total)
{
    new winner, highest, tied;
    if (total)
    {
        for (new i; i < ChoiceCount(); i++)
        {
            if (votes[i] > highest)
            {
                highest = votes[i];
                winner = i;
                tied = 1;
            }
            else if (votes[i] == highest && highest && random_num(1, ++tied) == 1)
                winner = i;
        }
    }

    new ballot = g_Ballot;
    CloseBallot();
    switch (ballot)
    {
        case BALLOT_MODE:
        {
            g_SelectedMode = g_ModeChoices[winner];
            if (g_DeMap && g_SelectedMode == TEAMDM_MODE_PLAIN)
            {
                // The map keeps its usual rules: no restart, no further ballots.
                ClearVoteScreens();
                g_DePlainDone = true;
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
    new title[20];
    GetModeName(g_SelectedMode, title, charsmax(title));
    if (g_AwpMap)
        client_print_color(0, print_team_default, "^4[Режим]^1 %s. Патроны: %s.", title, AMMO_NAMES[shooting]);
    else if (!g_AmmoMap)
        client_print_color(0, print_team_default, "^4[Режим]^1 %s. %s.", title, SHOOTING_NAMES[shooting]);
    else
        client_print_color(0, print_team_default, "^4[Режим]^1 %s.", title);
    if (g_SelectedMode == TEAMDM_MODE_ARMS && g_ArmsFfa)
        client_print_color(0, print_team_default, "^4[Режим]^1 Гонка вооружений: каждый сам за себя.");
    // Both FFA formats (meat and arms race) need friendly fire to work.
    if (g_SelectedMode == TEAMDM_MODE_MEAT || (g_SelectedMode == TEAMDM_MODE_ARMS && g_ArmsFfa))
        ActivateFfa();
    server_cmd("sv_restart 1");
}

// The meat mode needs respawn, friendly fire and no bomb for the rest of the map.
ActivateFfa()
{
    if (g_TeamDm && !get_pcvar_num(g_TeamDm))
        set_pcvar_num(g_TeamDm, 1);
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
    // no sense when everyone is an enemy. ReSemiclip rereads its config on the
    // next map load, so nothing has to be turned back here.
    if (!g_SemiclipOff)
    {
        g_SemiclipOff = true;
        server_cmd("semiclip_option semiclip 0");
        server_exec();
    }
}

CloseBallot()
{
    if (g_Menu == -1)
        return;

    new menu = g_Menu, oldMenu, currentMenu;
    g_Menu = -1;
    g_Ballot = BALLOT_NONE;
    for (new id = 1; id <= MaxClients; id++)
        if (is_user_connected(id) && player_menu_info(id, oldMenu, currentMenu) && currentMenu == menu)
        {
            menu_cancel(id);
            show_menu(id, 0, "^n", 1);
        }
    menu_destroy(menu);
}

AbortBallot()
{
    CloseBallot();
    g_PrepareUntil = 0.0;
    ClearVoteScreens();
    g_ReadyAt = 0.0;
}

SetVoteScreen(id, bool:dark)
{
    g_VoteDarkened[id] = dark;
    g_SendingVoteFade = true;
    message_begin(MSG_ONE, g_ScreenFade, .player = id);
    write_short(1);
    write_short(1);
    write_short(dark ? FADE_STAY_OUT : 0);
    write_byte(0);
    write_byte(0);
    write_byte(0);
    write_byte(dark ? 255 : 0);
    message_end();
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
    if (!TeamDmEnabled() || is_vote_started() || is_vote_finished())
    {
        g_ReadyAt = 0.0;
        return;
    }
    g_Mode = g_SelectedMode;
    g_HeadsOnly = g_PendingHeads;
    g_ExplosiveAmmo = g_PendingExplosive;
    g_TeamGoal = g_PendingTeamGoal;
    g_MeatGoal = g_PendingMeatGoal;
    if (g_Mode == TEAMDM_MODE_PLAIN || g_Mode == TEAMDM_MODE_MEAT)
        ResetMatchStats();
    StartMatchAnnouncer();
    // The FFA flag changed with the mode: incom_respawn refreshes the round
    // end rules (meat must not end by the timer or by the bomb).
    if (callfunc_begin("OnTeamDmFfaRulesChanged", "incom_respawn.amxx") == 1)
        callfunc_end();
}

// The scoreboard starts empty on the restart that applies the voted mode.
ResetMatchStats()
{
    g_TeamKills[1] = 0;
    g_TeamKills[2] = 0;
    g_WinTeam = 0;
    g_MeatTotalKills = 0;
    arrayset(g_MatchKills, 0, sizeof g_MatchKills);
    arrayset(g_MatchDeaths, 0, sizeof g_MatchDeaths);
    arrayset(g_MatchDamage, 0, sizeof g_MatchDamage);
}

bool:PlainMatchActive()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_PLAIN && g_TeamGoal > 0;
}

bool:MeatMatchActive()
{
    return TeamDmEnabled() && !g_MatchWon && g_Mode == TEAMDM_MODE_MEAT && g_MeatGoal > 0;
}

// One clip per mode combination (docs/announcer.md): the filename is built
// from the applied mode, goal and final rule. The clip owns the moment:
// music is stopped for its duration, plugins that check
// incom_announcer_busy() hold their sounds until it is over.
StartMatchAnnouncer()
{
    remove_task(TASK_ANNOUNCER);
    g_AnnouncerUntil = 0.0;

    new file[64];
    if (!BuildAnnouncerFile(file, charsmax(file)) || !file_exists(file))
        return;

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
    new kind[8], goal[12], rule[12];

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
    if (g_AwaitingRestart)
    {
        g_AwaitingRestart = false;
        set_cvar_num("sv_restart", 0);
    }
    AbortBallot();
}

public client_disconnected(id)
{
    g_VoteDarkened[id] = false;
    g_Votes[id] = -1;
    g_Stages[id] = g_Kills[id] = g_Objectives[id] = g_ContributedPoints[id] = 0;
    g_MatchKills[id] = g_MatchDeaths[id] = g_MatchDamage[id] = 0;
    g_Granting[id] = false;
}

public client_putinserver(id)
{
    if (g_MatchWon && IsHuman(id))
        show_motd(id, g_WinnerMotd, "Итоги TeamDM");
}

public OnPlayerSpawn(id)
{
    if (IsVoteActive() && IsHuman(id))
        SetVoteScreen(id, true);
    if (ArmsActive() && is_user_alive(id))
        GiveArmsWeapon(id, true);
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

public OnAcquireItem(id, item)
{
    if (!ArmsActive() || g_Granting[id])
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnGiveAmmo(id, amount, const name[], maxAmmo)
{
    if (!ArmsActive() || g_Granting[id])
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, -1);
    return HC_SUPERCEDE;
}

public OnBuyWeapon(id, WeaponIdType:weapon)
{
    if (!ArmsActive() && !IsGameplayLocked())
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnBuyEquipment(id, slot)
{
    return ArmsActive() || IsGameplayLocked() ? HC_SUPERCEDE : HC_CONTINUE;
}

public OnGiveShield(id, bool:deploy)
{
    return ArmsActive() && !g_Granting[id] ? HC_SUPERCEDE : HC_CONTINUE;
}

public OnDropItem(id, const name[])
{
    if (!ArmsActive() && !IsGameplayLocked())
        return HC_CONTINUE;
    SetHookChainReturn(ATYPE_INTEGER, 0);
    return HC_SUPERCEDE;
}

public OnDropCommand(id)
{
    return ArmsActive() || IsGameplayLocked() ? PLUGIN_HANDLED : PLUGIN_CONTINUE;
}

// The meat mode hands out no bomb at all.
public OnGiveC4()
{
    return FfaMode() ? HC_SUPERCEDE : HC_CONTINUE;
}

public OnDeathMessage()
{
    if (!ArmsActive())
    {
        if (PlainMatchActive() || MeatMatchActive())
            TrackTeamDeath(read_data(1), read_data(2));
        return;
    }

    new attacker = read_data(1), victim = read_data(2);
    if (attacker == victim || !IsVoter(attacker) || !IsVoter(victim))
        return;
    if (!g_ArmsFfa && get_member(attacker, m_iTeam) == get_member(victim, m_iTeam))
        return;

    new stage = g_Stages[attacker], name[24], classname[32];
    read_data(4, name, charsmax(name));
    formatex(classname, charsmax(classname), "weapon_%s", name);
    new WeaponIdType:weapon = WeaponIdType:get_weaponid(classname);
    if (weapon == WEAPON_KNIFE)
    {
        if (g_Stages[victim] > 0)
        {
            g_Stages[victim]--;
            g_Kills[victim] = 0;
        }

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
    }
    else
        return;

    g_NextHud = 0.0;
}

AdvanceArmsStage(id)
{
    g_Kills[id] = 0;
    g_Stages[id]++;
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
    if (victim >= 1 && victim <= MaxClients && is_user_connected(victim))
        g_MatchDeaths[victim]++;
    if (attacker < 1 || attacker > MaxClients || attacker == victim || !is_user_connected(attacker)
        || victim < 1 || victim > MaxClients || !is_user_connected(victim))
        return;

    g_MatchKills[attacker]++;
    // Nominal teams live on in the FFA meat match, so only the team match
    // counts cross-team frags toward its goal.
    new attackerTeam = _:get_member(attacker, m_iTeam);
    if (PlainMatchActive()
        && attackerTeam != _:get_member(victim, m_iTeam) && (attackerTeam == 1 || attackerTeam == 2))
    {
        g_TeamKills[attackerTeam]++;
        CheckTeamGoal(attackerTeam);
    }
    // In the meat match every player kill moves one shared counter.
    if (MeatMatchActive())
        CheckMeatGoal(++g_MeatTotalKills);
}

CheckMeatGoal(total)
{
    if (total < g_MeatGoal)
        return;

    new topId = FindResultPlayer(0, 0);
    if (!topId)
        return;

    new details[128];
    formatex(details, charsmax(details), "Мясорубка<br>Норма %d суммарных убийств выполнена", g_MeatGoal);
    new winner[MAX_NAME_LENGTH];
    get_user_name(topId, winner, charsmax(winner));
    FinishMatch(winner, details, topId);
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
    FinishMatch(g_WinTeam == 1 ? "Террористы" : "Спецназ", details);
}

// Damage sums feed the winner MOTD; pre-armor numbers are close enough.
public OnMatchTakeDamage(victim, inflictor, attacker, Float:damage, damageBits)
{
    if (!PlainMatchActive() && !MeatMatchActive())
        return HC_CONTINUE;
    if (attacker < 1 || attacker > MaxClients || attacker == victim)
        return HC_CONTINUE;
    // Friendly fire is off in the team match: hits on teammates deal no
    // damage and must not inflate the MOTD numbers.
    if (g_Mode == TEAMDM_MODE_PLAIN && get_member(attacker, m_iTeam) == get_member(victim, m_iTeam))
        return HC_CONTINUE;
    g_MatchDamage[attacker] += floatround(damage);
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

FinishMatch(const winner[], const details[], winnerId = 0)
{
    g_MatchWon = true;
    new ignored;
    ExecuteForward(g_ResultForward, ignored);
    BuildWinnerMotd(winner, details, winnerId);
    for (new id = 1; id <= MaxClients; id++)
        if (IsHuman(id))
        {
            ClearSyncHud(id, g_Hud);
            show_motd(id, g_WinnerMotd, "Итоги TeamDM");
        }
    set_task(float(RESULT_SECONDS), "AdvanceAfterResult", TASK_NEXT_MAP);
}

BuildWinnerMotd(const winner[], const details[], winnerId)
{
    new bool:arms = g_Mode == TEAMDM_MODE_ARMS, bool:points = g_Mode == TEAMDM_MODE_POINTS;
    new bool:stats = g_Mode == TEAMDM_MODE_PLAIN || g_Mode == TEAMDM_MODE_MEAT;
    new displayed, rawName[MAX_NAME_LENGTH], name[75], metric[128], pointsCell[48], header[80];
    EscapeMotdName(winner, name, charsmax(name));
    if (stats)
        copy(header, charsmax(header), "<th>Убийств</th><th>Смертей</th><th>У/С</th><th>Урон</th>");
    else
        formatex(header, charsmax(header), "<th>%s</th>%s",
            arms ? "Этап" : (points ? "Захваты" : "Доставки"), points ? "<th>Очки</th>" : "");
    new len = formatex(g_WinnerMotd, charsmax(g_WinnerMotd),
        "<meta charset=utf-8><style>body{background:#10182b;color:#e8f2ff;font:14px Segoe UI,Verdana,sans-serif;text-align:center}h1{color:#ffd55d;font-size:34px;margin:6px 0}table{margin:auto;width:90%%;border-collapse:collapse;background:#1a2945;font:14px Segoe UI,Verdana,sans-serif}td,th{padding:5px;border-bottom:1px solid #375071}.first{background:#694815;color:#fff4bb;font-size:19px;font-weight:bold}</style><b>ПОБЕДА</b><h1%s>%s</h1><p>%s</p><table><tr><th>Место</th><th>Игрок</th>%s</tr>",
        arms ? " style=font-size:44px" : "", name, details, header);

    // The arms race highlights the champion above a short podium of three.
    new limit = arms ? 3 : RESULT_LIMIT;
    if (stats)
        limit = g_Mode == TEAMDM_MODE_MEAT ? MEAT_STATS_ROWS : TEAM_STATS_ROWS;
    for (new place = 1; place <= limit; place++)
    {
        new id = FindResultPlayer(displayed, winnerId);
        if (!id)
            break;

        displayed |= 1 << (id - 1);
        get_user_name(id, rawName, charsmax(rawName));
        EscapeMotdName(rawName, name, charsmax(name));
        if (stats)
        {
            // Integer ratio math: kills*100/deaths keeps the two decimals.
            new ratio = g_MatchKills[id] * 100 / max(g_MatchDeaths[id], 1);
            formatex(metric, charsmax(metric), "<td>%d</td><td>%d</td><td>%d.%02d</td><td>%d</td>",
                g_MatchKills[id], g_MatchDeaths[id], ratio / 100, ratio % 100, g_MatchDamage[id]);
            len += formatex(g_WinnerMotd[len], charsmax(g_WinnerMotd) - len,
                "<tr%s><td>%d</td><td>%s</td>%s</tr>", place == 1 ? " class=first" : "", place, name, metric);
            continue;
        }
        if (arms)
        {
            if (id == winnerId || g_Stages[id] == KNIFE_STAGE)
                formatex(metric, charsmax(metric), "%d/%d", g_Stages[id] + 1, sizeof ARMS_WEAPONS);
            else
                formatex(metric, charsmax(metric), "%d/%d (%d/2)", g_Stages[id] + 1, sizeof ARMS_WEAPONS, g_Kills[id]);
        }
        else
            num_to_str(g_Objectives[id], metric, charsmax(metric));

        if (points)
        {
            new units = g_ContributedPoints[id], fraction = units % TEAMDM_POINT_PRECISION;
            if (fraction)
                formatex(pointsCell, charsmax(pointsCell), "<td>%d,%02d</td>", units / TEAMDM_POINT_PRECISION, fraction);
            else
                formatex(pointsCell, charsmax(pointsCell), "<td>%d</td>", units / TEAMDM_POINT_PRECISION);
        }

        len += formatex(g_WinnerMotd[len], charsmax(g_WinnerMotd) - len, "<tr%s><td>%d</td><td>%s</td><td>%s</td>%s</tr>",
            place == 1 ? " class=first" : "", place, name, metric, pointsCell);
    }
    add(g_WinnerMotd, charsmax(g_WinnerMotd), "</table>");
}

FindResultPlayer(displayed, winnerId)
{
    if (winnerId && !(displayed & (1 << (winnerId - 1))))
        return winnerId;

    new bool:stats = g_Mode == TEAMDM_MODE_PLAIN || g_Mode == TEAMDM_MODE_MEAT;
    new best, bestValue = -1, bestDeaths, bestDamage;
    for (new id = 1; id <= MaxClients; id++)
    {
        if ((displayed & (1 << (id - 1))) || !IsVoter(id))
            continue;
        // Team tables list the winners only.
        if (g_Mode == TEAMDM_MODE_PLAIN && _:get_member(id, m_iTeam) != g_WinTeam)
            continue;

        new value = g_Mode == TEAMDM_MODE_ARMS ? g_Stages[id] * KILLS_PER_WEAPON + g_Kills[id] : g_Objectives[id];
        new deaths, damage;
        if (stats)
        {
            value = g_MatchKills[id];
            deaths = g_MatchDeaths[id];
            damage = g_MatchDamage[id];
        }
        else if (g_Mode == TEAMDM_MODE_POINTS)
            value = g_ContributedPoints[id];

        if (value > bestValue
            || (value == bestValue && stats && deaths < bestDeaths)
            || (value == bestValue && stats && deaths == bestDeaths && damage > bestDamage)
            || (g_Mode == TEAMDM_MODE_POINTS && value == bestValue && g_Objectives[id] > g_Objectives[best]))
        {
            best = id;
            bestValue = value;
            bestDeaths = deaths;
            bestDamage = damage;
        }
    }
    return best;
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
    if (g_NextMap[0] && is_map_valid(g_NextMap))
    {
        server_cmd("changelevel ^"%s^"", g_NextMap);
        return;
    }
    if (!is_vote_started())
        mapm_start_vote(VOTE_BY_CMD);
}

public mapm_can_be_extended(type)
{
    return g_MatchWon ? EXTEND_BLOCKED : EXTEND_ALLOWED;
}

public mapm_vote_canceled(type)
{
    if (!g_MatchWon || task_exists(TASK_NEXT_MAP))
        return;

    new current[32], fallback[32];
    get_mapname(current, charsmax(current));
    get_cvar_string("amx_nextmap", fallback, charsmax(fallback));
    if (is_map_valid(fallback) && !equali(current, fallback))
    {
        copy(g_NextMap, charsmax(g_NextMap), fallback);
        set_task(1.0, "AdvanceAfterResult", TASK_NEXT_MAP);
    }
}

public mapm_vote_finished(const map[], type, totalVotes)
{
    new current[32];
    get_mapname(current, charsmax(current));
    if (equali(current, map) || !is_map_valid(map))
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
