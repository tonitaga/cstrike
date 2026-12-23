#if defined _incom_mode_vote_ui_included
    #endinput
#endif
#define _incom_mode_vote_ui_included

new const MODE_VOTE_COUNTDOWN[][] =
{
    "sound/fvox/one.wav", "sound/fvox/two.wav", "sound/fvox/three.wav",
    "sound/fvox/four.wav", "sound/fvox/five.wav"
};
new const MODE_VOTE_TITLE[] = "Выберите режим";
new const MODE_VOTE_RUNOFF_TITLE[] = "Второй тур — выберите режим";

stock GetModeVoteLeaders(const votes[], choices, leaders[])
{
    new highest, count;
    for (new i; i < choices; i++)
    {
        if (votes[i] > highest)
        {
            highest = votes[i];
            count = 0;
        }
        if (highest && votes[i] == highest)
            leaders[count++] = i;
    }
    return count;
}

stock PrecacheModeVoteUi()
{
    for (new i; i < sizeof MODE_VOTE_COUNTDOWN; i++)
        precache_generic(MODE_VOTE_COUNTDOWN[i]);
}

stock CreateModeVoteMenu(const title[], const handler[], callback, choices)
{
    new menu = menu_create(title, handler);
    // The exit key keeps the menu visible with all vote choices disabled.
    menu_setprop(menu, MPROP_EXIT, MEXIT_FORCE);
    menu_setprop(menu, MPROP_EXITNAME, "Закрыть");
    for (new i; i < choices; i++)
        menu_additem(menu, "-", "", 0, callback);
    return menu;
}

stock SetModeVoteChoice(menu, item, const choice[], votes, total)
{
    new label[112];
    formatex(label, charsmax(label), "%s (%d%%)", choice, total ? (votes * 100 + total / 2) / total : 0);
    menu_item_setname(menu, item, label);
}

stock CloseModeVoteForPlayer(id, menu)
{
    new oldMenu, currentMenu;
    if (is_user_connected(id) && player_menu_info(id, oldMenu, currentMenu) && currentMenu == menu)
    {
        menu_cancel(id);
        show_menu(id, 0, "^n", 1);
    }
}

stock CloseModeVoteMenu(menu)
{
    for (new id = 1; id <= MaxClients; id++)
        CloseModeVoteForPlayer(id, menu);
    menu_destroy(menu);
}

stock ShowModeVoteClock(id, hud, remaining, bool:preparing = false)
{
    set_hudmessage(90, 245, 100, -1.0, 0.30, 0, 0.0, preparing ? 1.05 : 1.25, 0.0, 0.0, -1);
    if (preparing)
    {
        ShowSyncHudMsg(id, hud, "Голосование за режим через %d", remaining);
        rg_send_audio(id, MODE_VOTE_COUNTDOWN[remaining - 1]);
    }
    else
        ShowSyncHudMsg(id, hud, "До конца голосования: %d с", remaining);
}

stock SendModeVoteFade(id, message, bool:dark)
{
    message_begin(MSG_ONE, message, .player = id);
    write_short(1);
    write_short(1);
    write_short(dark ? 4 : 0); // FFADE_STAYOUT holds black until explicitly cleared.
    write_byte(0);
    write_byte(0);
    write_byte(0);
    write_byte(dark ? 255 : 0);
    message_end();
}
