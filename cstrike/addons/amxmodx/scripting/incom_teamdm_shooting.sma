#include <amxmodx>
#include <fakemeta>
#include <map_manager>
#include <reapi>

new const COUNTDOWN_SOUNDS[][] =
{
    "sound/fvox/one.wav", "sound/fvox/two.wav", "sound/fvox/three.wav",
    "sound/fvox/four.wav", "sound/fvox/five.wav"
};

const NO_VOTE = -1;
const TASK_SHOOTING_VOTE = 14931;
const FADE_STAY_OUT = 4;
const Float:FIRST_VOTE_JOIN_GRACE = 10.0;

enum _:VoteChoice
{
    VOTE_ANY,
    VOTE_HEAD,
    VOTE_CHOICE_COUNT
};

new g_TeamDm, g_VoteTime, g_MinPlayers, g_VoteInterval, g_ScreenFade;
new g_FirstVoteDelay, g_FirstVotePlayers;
new Float:g_FirstVoteSince, Float:g_FirstVoteJoinReadyAt;
new g_Menu = -1, g_LastCountdown, g_Percent[VOTE_CHOICE_COUNT];
new Float:g_PrepareUntil, Float:g_Deadline, Float:g_NextVote;
new g_Votes[MAX_PLAYERS + 1];
new bool:g_Presented[MAX_PLAYERS + 1], bool:g_Darkened[MAX_PLAYERS + 1];
new bool:g_HeadsOnly;
new g_MapName[64];
new bool:g_MapBlocked;

public plugin_natives()
{
    register_library("incom_teamdm_shooting");
    register_native("incom_teamdm_shooting_vote_active", "NativeShootingVoteActive");
}

public NativeShootingVoteActive(plugin, params)
{
    return IsShootingVoteActive();
}

public plugin_precache()
{
    for (new i; i < sizeof COUNTDOWN_SOUNDS; i++)
        precache_generic(COUNTDOWN_SOUNDS[i]);
}

public plugin_init()
{
    register_plugin("INCOM TeamDM Shooting Vote", "1.0", "Tonitaga");
    g_VoteTime = register_cvar("amx_incom_teamdm_vote_time", "10");
    g_MinPlayers = register_cvar("amx_incom_teamdm_vote_min_players", "2");
    g_FirstVoteDelay = register_cvar("amx_incom_teamdm_vote_first_delay", "30");
    g_VoteInterval = register_cvar("amx_incom_teamdm_vote_interval", "10");
    g_ScreenFade = get_user_msgid("ScreenFade");
    RegisterHookChain(RG_CBasePlayer_TraceAttack, "OnPlayerTraceAttack");
    RegisterHookChain(RG_CBasePlayer_Spawn, "OnPlayerSpawn", true);
    register_forward(FM_CmdStart, "OnPlayerCommand");
}

public plugin_cfg()
{
    get_mapname(g_MapName, charsmax(g_MapName));
    register_srvcmd("amx_incom_teamdm_vote_block_map", "BlockShootingVoteMap");
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_teamdm_shooting.cfg^"");
    server_exec();
}

public BlockShootingVoteMap()
{
    new part[64];
    read_argv(1, part, charsmax(part));
    trim(part);
    if (!part[0] || containi(g_MapName, part) < 0)
        return;

    g_MapBlocked = true;
    remove_task(TASK_SHOOTING_VOTE);
    CloseShootingVote();
}

public OnConfigsExecuted()
{
    if (g_MapBlocked)
        return;
    g_TeamDm = get_cvar_pointer("amx_incom_respawn_enable");
    if (!g_TeamDm)
        return;
    hook_cvar_change(g_TeamDm, "OnTeamDmChanged");
    if (get_pcvar_num(g_TeamDm))
        set_task(0.2, "CheckShootingVote", TASK_SHOOTING_VOTE, .flags = "b");
}

public OnTeamDmChanged(cvar, const oldValue[], const newValue[])
{
    if (g_MapBlocked)
        return;
    if (str_to_num(newValue))
    {
        if (!task_exists(TASK_SHOOTING_VOTE))
            set_task(0.2, "CheckShootingVote", TASK_SHOOTING_VOTE, .flags = "b");
        return;
    }
    remove_task(TASK_SHOOTING_VOTE);
    CloseShootingVote();
    g_NextVote = 0.0;
    ResetFirstVoteWait();
}

public mapm_prepare_votelist(type)
{
    CloseShootingVote();
}

public CheckShootingVote()
{
    if (!get_pcvar_num(g_TeamDm) || is_vote_started())
    {
        CloseShootingVote();
        return;
    }

    new Float:now = get_gametime();
    new minPlayers = clamp(get_pcvar_num(g_MinPlayers), 1, MAX_PLAYERS);
    if (!IsShootingVoteActive())
    {
        if (now < g_NextVote)
            return;

        new eligiblePlayers;
        if (CountEligiblePlayers(eligiblePlayers) < minPlayers)
        {
            ResetFirstVoteWait();
            return;
        }
        if (g_NextVote == 0.0 && !FirstVoteReady(now, eligiblePlayers))
            return;
        g_PrepareUntil = now + 1.0 + float(sizeof COUNTDOWN_SOUNDS);
        g_LastCountdown = 0;
    }

    if (g_PrepareUntil > 0.0)
    {
        new eligiblePlayers;
        if (CountEligiblePlayers(eligiblePlayers) < minPlayers)
        {
            ResetFirstVoteWait();
            CloseShootingVote();
            return;
        }
        if (now < g_PrepareUntil)
        {
            ShowPreparation(now);
            return;
        }
        g_PrepareUntil = 0.0;
        StartShootingVote(now);
    }

    if (FinishVoteIfReady(now))
        return;
    new remaining = floatround(g_Deadline - now, floatround_ceil);
    if (remaining != g_LastCountdown)
    {
        g_LastCountdown = remaining;
        set_hudmessage(50, 255, 50, -1.0, 0.3, 0, 0.0, 1.1, 0.0, 0.0, 4);
        for (new id = 1; id <= MaxClients; id++)
        {
            if (IsEligiblePlayer(id) && g_Darkened[id])
            {
                if (g_Votes[id] != NO_VOTE)
                    show_hudmessage(id, "Голосование TeamDM: %d сек.^nТолько в голову: %d%%^nБез ограничений: %d%%",
                        remaining, g_Percent[VOTE_HEAD], g_Percent[VOTE_ANY]);
                else
                    show_hudmessage(id, "Голосование TeamDM: %d сек.", remaining);
            }
        }
    }
}

bool:FirstVoteReady(Float:now, eligiblePlayers)
{
    new Float:delay = float(clamp(get_pcvar_num(g_FirstVoteDelay), 0, 300));
    if (delay == 0.0)
        return true;

    if (g_FirstVoteSince == 0.0)
        g_FirstVoteSince = now;
    else if (eligiblePlayers & ~g_FirstVotePlayers)
        g_FirstVoteJoinReadyAt = now + FIRST_VOTE_JOIN_GRACE;
    g_FirstVotePlayers = eligiblePlayers;

    // Limit extensions so a steady flow of players cannot prevent the first vote.
    new Float:readyAt = floatmax(g_FirstVoteSince + delay, g_FirstVoteJoinReadyAt);
    return now >= floatmin(readyAt, g_FirstVoteSince + delay + FIRST_VOTE_JOIN_GRACE);
}

ResetFirstVoteWait()
{
    g_FirstVotePlayers = 0;
    g_FirstVoteSince = 0.0;
    g_FirstVoteJoinReadyAt = 0.0;
}

ShowPreparation(Float:now)
{
    new remaining = floatround(g_PrepareUntil - now, floatround_ceil);
    new bool:announce = remaining <= sizeof COUNTDOWN_SOUNDS && remaining != g_LastCountdown;
    if (announce)
    {
        g_LastCountdown = remaining;
        set_hudmessage(50, 255, 50, -1.0, 0.3, 0, 0.0, 1.1, 0.0, 0.0, 4);
    }

    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsEligiblePlayer(id))
        {
            if (g_Darkened[id])
                ResetVoter(id);
            continue;
        }
        ApplyVoteScreen(id);
        if (announce)
        {
            show_hudmessage(id, "Голосование TeamDM через %d сек.", remaining);
            rg_send_audio(id, COUNTDOWN_SOUNDS[remaining - 1]);
        }
    }
}

ApplyVoteScreen(id)
{
    if (g_Darkened[id])
        return;
    g_Darkened[id] = true;
    SetVoteFade(id, true);
}

StartShootingVote(Float:now)
{
    g_Deadline = now + float(clamp(get_pcvar_num(g_VoteTime), 1, 60));
    g_LastCountdown = 0;
    arrayset(g_Votes, NO_VOTE, sizeof g_Votes);
    arrayset(g_Percent, 0, sizeof g_Percent);
    g_Menu = menu_create("\yГолосование TeamDM^n\wКак стреляем?", "SelectShootingVote");
    menu_additem(g_Menu, "Только в голову \d[\r0%\d]", "1");
    menu_additem(g_Menu, "Без ограничений \d[\r0%\d]", "0");
    menu_setprop(g_Menu, MPROP_EXIT, MEXIT_NEVER);
}

bool:FinishVoteIfReady(Float:now)
{
    new count, votes[VOTE_CHOICE_COUNT];
    for (new id = 1; id <= MaxClients; id++)
    {
        if (!IsEligiblePlayer(id))
        {
            if (g_Presented[id] || g_Darkened[id])
                ResetVoter(id);
            continue;
        }
        count++;
        if (g_Votes[id] != NO_VOTE)
            votes[g_Votes[id]]++;
        else if (!g_Presented[id] && now < g_Deadline)
        {
            g_Presented[id] = true;
            ApplyVoteScreen(id);
            menu_display(id, g_Menu);
        }
    }

    UpdateVotePercentages(votes);
    if (now < g_Deadline && (!count || votes[VOTE_ANY] + votes[VOTE_HEAD] < count))
        return false;

    if (votes[VOTE_HEAD] != votes[VOTE_ANY])
        g_HeadsOnly = votes[VOTE_HEAD] > votes[VOTE_ANY];
    new minutes = max(1, get_pcvar_num(g_VoteInterval));
    g_NextVote = now + float(minutes) * 60.0;
    CloseShootingVote();
    client_print_color(0, print_team_default, "^4[TeamDM]^1 ^3%s^1",
        g_HeadsOnly ? "Только в голову" : "Без ограничений");
    return true;
}

UpdateVotePercentages(const votes[VOTE_CHOICE_COUNT])
{
    new total = votes[VOTE_ANY] + votes[VOTE_HEAD];
    new head = total ? floatround(votes[VOTE_HEAD] * 100.0 / total) : 0;
    new any = total ? 100 - head : 0;
    if (head == g_Percent[VOTE_HEAD] && any == g_Percent[VOTE_ANY])
        return;

    g_Percent[VOTE_HEAD] = head;
    g_Percent[VOTE_ANY] = any;
    new label[80];
    formatex(label, charsmax(label), "Только в голову \d[\r%d%%\d]", head);
    menu_item_setname(g_Menu, 0, label);
    formatex(label, charsmax(label), "Без ограничений \d[\r%d%%\d]", any);
    menu_item_setname(g_Menu, 1, label);

    new oldMenu, menu;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (g_Presented[id] && g_Votes[id] == NO_VOTE && is_user_connected(id)
            && player_menu_info(id, oldMenu, menu) && menu == g_Menu)
            menu_display(id, g_Menu);
    }
}

public SelectShootingVote(id, menu, item)
{
    if (menu != g_Menu || !g_Presented[id])
        return PLUGIN_HANDLED;

    new Float:now = get_gametime();
    if (item < 0 || !IsEligiblePlayer(id) || g_Votes[id] != NO_VOTE || now >= g_Deadline)
        return PLUGIN_HANDLED;

    new access, info[4];
    if (menu_item_getinfo(menu, item, access, info, charsmax(info)))
    {
        g_Votes[id] = str_to_num(info);
        FinishVoteIfReady(now);
    }
    return PLUGIN_HANDLED;
}

CloseShootingVote()
{
    if (!IsShootingVoteActive())
        return;

    g_PrepareUntil = 0.0;
    for (new id = 1; id <= MaxClients; id++)
        if (g_Presented[id] || g_Darkened[id])
            ResetVoter(id);
    if (g_Menu != -1)
        menu_destroy(g_Menu);
    g_Menu = -1;
}

ResetVoter(id)
{
    g_Presented[id] = false;
    g_Votes[id] = NO_VOTE;
    new bool:wasDarkened = g_Darkened[id];
    g_Darkened[id] = false;
    if (!is_user_connected(id))
        return;
    if (wasDarkened)
        SetVoteFade(id, false);

    new oldMenu, menu;
    player_menu_info(id, oldMenu, menu);
    if (g_Menu != -1 && menu == g_Menu)
        menu_cancel(id);
}

public client_disconnected(id)
{
    g_FirstVotePlayers &= ~(1 << (id - 1));
    g_Presented[id] = false;
    g_Darkened[id] = false;
    g_Votes[id] = NO_VOTE;
}

public OnPlayerSpawn(id)
{
    if (IsShootingVoteActive() && g_Darkened[id])
        SetVoteFade(id, true);
}

bool:IsShootingVoteActive()
{
    return g_PrepareUntil > 0.0 || g_Menu != -1;
}

public OnPlayerCommand(id, command, seed)
{
    if (!IsShootingVoteActive() || !is_user_alive(id) || !IsPlayingTeam(id))
        return FMRES_IGNORED;

    // Suppress gameplay input without taking ownership of another plugin's freeze flags.
    set_uc(command, UC_ForwardMove, 0.0);
    set_uc(command, UC_SideMove, 0.0);
    set_uc(command, UC_UpMove, 0.0);
    set_uc(command, UC_Buttons, 0);
    set_uc(command, UC_Impulse, 0);

    new Float:velocity[3];
    get_entvar(id, var_velocity, velocity);
    velocity[0] = 0.0;
    velocity[1] = 0.0;
    set_entvar(id, var_velocity, velocity);
    return FMRES_HANDLED;
}

bool:IsEligiblePlayer(id)
{
    return is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id)
        && get_member(id, m_iJoiningState) == JOINED && IsPlayingTeam(id);
}

bool:IsPlayingTeam(id)
{
    new TeamName:team = get_member(id, m_iTeam);
    return team == TEAM_TERRORIST || team == TEAM_CT;
}

CountEligiblePlayers(&eligiblePlayers)
{
    new count;
    eligiblePlayers = 0;
    for (new id = 1; id <= MaxClients; id++)
    {
        if (IsEligiblePlayer(id))
        {
            eligiblePlayers |= 1 << (id - 1);
            count++;
        }
    }
    return count;
}

SetVoteFade(id, bool:darken)
{
    message_begin(MSG_ONE, g_ScreenFade, .player = id);
    // Match Map Manager's persistent fade until the vote explicitly clears it.
    write_short(1);
    write_short(1);
    write_short(darken ? FADE_STAY_OUT : 0);
    write_byte(0);
    write_byte(0);
    write_byte(0);
    write_byte(darken ? 255 : 0);
    message_end();
}

public OnPlayerTraceAttack(victim, attacker, Float:damage, Float:direction[3], trace, damageType)
{
    if (g_MapBlocked || !g_HeadsOnly || !g_TeamDm || !get_pcvar_num(g_TeamDm) || !(damageType & DMG_BULLET)
        || attacker < 1 || attacker > MaxClients || !is_user_connected(attacker)
        || get_tr2(trace, TR_iHitgroup) == HIT_HEAD)
        return HC_CONTINUE;

    new item = get_member(attacker, m_pActiveItem);
    if (item <= 0)
        return HC_CONTINUE;
    new InventorySlotType:slot = rg_get_weapon_info(WeaponIdType:get_member(item, m_iId), WI_SLOT);
    return slot == PRIMARY_WEAPON_SLOT || slot == PISTOL_SLOT ? HC_SUPERCEDE : HC_CONTINUE;
}
