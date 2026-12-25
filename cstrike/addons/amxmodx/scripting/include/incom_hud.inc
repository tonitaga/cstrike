#if defined _incom_hud_included
    #endinput
#endif
#define _incom_hud_included

// ShowSyncHudMsg ignores explicit channels. Keep persistent blocks on show_hudmessage.
const HUD_MODE = 1;
const HUD_WALLET = 2;
const HUD_AES = 3;
const HUD_MUSIC = 4; // Map Manager owns this channel during map votes.

stock ClearIncomHud(id, channel)
{
    set_hudmessage(0, 0, 0, .holdtime = 0.01, .fadeintime = 0.0, .fadeouttime = 0.0, .channel = channel);
    show_hudmessage(id, " ");
}
