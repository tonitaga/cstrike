#include <amxmodx>
#include <incom_teamdm_shooting>
#include <nvault>
#include <reapi>

native bool:is_vote_started();

const FADE_STAY_OUT = 4;
const FLASH_DURATION = 1024;
const FLASH_HOLD = 256;
const COLORS_PER_PAGE = 6;

new const COLOR_NAMES[][] =
{
    "Синий", "Небесный", "Красный", "Изумрудный", "Лавандовый", "Бирюзовый",
    "Мятный", "Сливовый", "Коралловый", "Розовый", "Золотистый", "Персиковый"
};
new const COLOR_RGB[][3] =
{
    {78, 139, 244}, {119, 194, 245}, {230, 80, 100}, {54, 202, 141}, {176, 143, 238}, {55, 208, 212},
    {128, 223, 171}, {163, 100, 191}, {248, 120, 110}, {232, 133, 184}, {243, 195, 92}, {248, 161, 109}
};
new const BRIGHTNESS_NAMES[][] = {"Слабая", "Средняя", "Яркая"};
new const BRIGHTNESS_ALPHA[] = {42, 72, 108};

new g_Vault = INVALID_HANDLE, g_ScreenFade;
new bool:g_Enabled[MAX_PLAYERS + 1];
new g_Color[MAX_PLAYERS + 1], g_Brightness[MAX_PLAYERS + 1];
new Float:g_FadeUntil[MAX_PLAYERS + 1], bool:g_PersistentFade[MAX_PLAYERS + 1];
new bool:g_SendingFlash;

public plugin_natives()
{
    register_library("incom_kill_flash");
    set_native_filter("FilterOptionalVoteNatives");
}

public FilterOptionalVoteNatives(const name[], index, trap)
{
    if (!trap && (equal(name, "is_vote_started") || equal(name, "incom_teamdm_shooting_vote_active")))
        return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public plugin_init()
{
    register_plugin("INCOM Kill Flash", "1.0", "Tonitaga");
    register_clcmd("say /killflash", "ShowKillFlash");
    register_clcmd("say_team /killflash", "ShowKillFlash");
    register_event("DeathMsg", "OnDeath", "a", "1>0");
    g_ScreenFade = get_user_msgid("ScreenFade");
    register_message(g_ScreenFade, "OnScreenFade");
    g_Vault = nvault_open("incom_kill_flash");
    if (g_Vault == INVALID_HANDLE)
        log_amx("Unable to open the kill flash settings vault");
}

public plugin_end()
{
    if (g_Vault != INVALID_HANDLE)
        nvault_close(g_Vault);
}

public client_connect(id)
{
    g_Enabled[id] = false;
    g_Color[id] = 0;
    g_Brightness[id] = 1;
    g_FadeUntil[id] = 0.0;
    g_PersistentFade[id] = false;
}

public client_authorized(id, const authId[])
{
    if (g_Vault == INVALID_HANDLE || is_user_bot(id) || is_user_hltv(id) || !IsPlayerAuthId(authId))
        return;

    new record[32], enabled[4], color[8], brightness[8];
    if (!nvault_get(g_Vault, authId, record, charsmax(record))
        || parse(record, enabled, charsmax(enabled), color, charsmax(color), brightness, charsmax(brightness)) != 3)
        return;

    g_Enabled[id] = str_to_num(enabled) != 0;
    g_Color[id] = clamp(str_to_num(color), 0, sizeof COLOR_NAMES - 1);
    g_Brightness[id] = clamp(str_to_num(brightness), 0, sizeof BRIGHTNESS_NAMES - 1);
}

bool:IsPlayerAuthId(const authId[])
{
    return (equali(authId, "STEAM_", 6) || equali(authId, "VALVE_", 6)) && contain(authId, ":") >= 0;
}

SavePreferences(id)
{
    if (g_Vault == INVALID_HANDLE)
        return;
    new authId[40], record[32];
    get_user_authid(id, authId, charsmax(authId));
    if (!IsPlayerAuthId(authId))
        return;
    formatex(record, charsmax(record), "%d %d %d", g_Enabled[id], g_Color[id], g_Brightness[id]);
    nvault_set(g_Vault, authId, record);
}

public ShowKillFlash(id)
{
    if (!IsHuman(id))
        return PLUGIN_HANDLED;
    new menu = menu_create("\yВспышка за убийство", "SelectKillFlash");
    new label[96];
    formatex(label, charsmax(label), "Эффект \y[%s]", g_Enabled[id] ? "Вкл" : "Выкл");
    menu_additem(menu, label);
    formatex(label, charsmax(label), "Цвет \y[%s]", COLOR_NAMES[g_Color[id]]);
    menu_additem(menu, label);
    formatex(label, charsmax(label), "Яркость \y[%s]", BRIGHTNESS_NAMES[g_Brightness[id]]);
    menu_additem(menu, label);
    menu_additem(menu, "\wПоказать вспышку");
    menu_additem(menu, "\dНазад");
    DisplayKillFlashMenu(id, menu);
    return PLUGIN_HANDLED;
}

public SelectKillFlash(id, menu, item)
{
    menu_destroy(menu);
    switch (item)
    {
        case 0:
        {
            g_Enabled[id] = !g_Enabled[id];
            SavePreferences(id);
            if (g_Enabled[id])
                ShowFlash(id);
            return ShowKillFlash(id);
        }
        case 1: ShowFlashColors(id, 0);
        case 2: ShowFlashBrightness(id);
        case 3:
        {
            ShowFlash(id);
            return ShowKillFlash(id);
        }
        case 4: client_cmd(id, "say /menu-more");
    }
    return PLUGIN_HANDLED;
}

ShowFlashColors(id, page)
{
    new title[64], label[80], info[8];
    formatex(title, charsmax(title), "\yЦвет вспышки \w%d/2", page + 1);
    new menu = menu_create(title, "SelectFlashColor");
    new start = page * COLORS_PER_PAGE;
    for (new i = start; i < start + COLORS_PER_PAGE; i++)
    {
        formatex(label, charsmax(label), "%s%s", COLOR_NAMES[i], i == g_Color[id] ? " \y[выбрано]" : "");
        num_to_str(i, info, charsmax(info));
        menu_additem(menu, label, info);
    }
    menu_additem(menu, page ? "\wПред. цвета" : "\wСлед. цвета", page ? "prev" : "next");
    menu_additem(menu, "\dНазад", "back");
    DisplayKillFlashMenu(id, menu);
}

public SelectFlashColor(id, menu, item)
{
    new access, info[8];
    new bool:valid = item >= 0 && menu_item_getinfo(menu, item, access, info, charsmax(info));
    menu_destroy(menu);
    if (!valid)
        return PLUGIN_HANDLED;
    if (equal(info, "back"))
        return ShowKillFlash(id);
    if (equal(info, "next") || equal(info, "prev"))
        ShowFlashColors(id, equal(info, "next") ? 1 : 0);
    else
    {
        new color = str_to_num(info);
        g_Color[id] = color;
        SavePreferences(id);
        ShowFlash(id);
        ShowFlashColors(id, color / COLORS_PER_PAGE);
    }
    return PLUGIN_HANDLED;
}

ShowFlashBrightness(id)
{
    new menu = menu_create("\yЯркость вспышки", "SelectFlashBrightness");
    new label[80];
    for (new i; i < sizeof BRIGHTNESS_NAMES; i++)
    {
        formatex(label, charsmax(label), "%s%s", BRIGHTNESS_NAMES[i],
            i == g_Brightness[id] ? " \y[выбрано]" : "");
        menu_additem(menu, label);
    }
    menu_additem(menu, "\dНазад");
    DisplayKillFlashMenu(id, menu);
}

public SelectFlashBrightness(id, menu, item)
{
    menu_destroy(menu);
    if (item == sizeof BRIGHTNESS_NAMES)
        return ShowKillFlash(id);
    if (item >= 0 && item < sizeof BRIGHTNESS_NAMES)
    {
        g_Brightness[id] = item;
        SavePreferences(id);
        ShowFlash(id);
        ShowFlashBrightness(id);
    }
    return PLUGIN_HANDLED;
}

DisplayKillFlashMenu(id, menu)
{
    menu_setprop(menu, MPROP_PERPAGE, 0);
    menu_setprop(menu, MPROP_EXIT, MEXIT_FORCE);
    menu_setprop(menu, MPROP_EXITNAME, "Закрыть");
    menu_display(id, menu);
}

public OnDeath()
{
    new killer = read_data(1), victim = read_data(2);
    if (killer == victim || !IsHuman(killer) || !g_Enabled[killer] || !is_user_connected(victim))
        return;

    new TeamName:killerTeam = get_member(killer, m_iTeam);
    if ((killerTeam == TEAM_TERRORIST && get_member(victim, m_iTeam) == TEAM_CT)
        || (killerTeam == TEAM_CT && get_member(victim, m_iTeam) == TEAM_TERRORIST))
        ShowFlash(killer);
}

bool:IsHuman(id)
{
    return id >= 1 && id <= MaxClients && is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id);
}

public OnScreenFade(message, destination, id)
{
    if (g_SendingFlash || get_msg_args() != 7)
        return;

    new bool:visible = get_msg_arg_int(7) > 0;
    new bool:persistent = visible && (get_msg_arg_int(3) & FADE_STAY_OUT) != 0;
    new Float:until = get_gametime();
    if (visible)
        until += float((get_msg_arg_int(1) & 0xffff) + (get_msg_arg_int(2) & 0xffff)) / 4096.0;

    if (id >= 1 && id <= MaxClients)
    {
        g_FadeUntil[id] = until;
        g_PersistentFade[id] = persistent;
    }
    else if (destination == MSG_ALL || destination == MSG_BROADCAST)
    {
        for (new player = 1; player <= MaxClients; player++)
        {
            g_FadeUntil[player] = until;
            g_PersistentFade[player] = persistent;
        }
    }
}

ShowFlash(id)
{
    // Preserve gameplay fades, including flashbangs and blackout during votes.
    if (g_PersistentFade[id] || g_FadeUntil[id] > get_gametime()
        || (LibraryExists("map_manager_core", LibType_Library) && is_vote_started())
        || (LibraryExists("incom_teamdm_shooting", LibType_Library) && incom_teamdm_shooting_vote_active()))
        return;

    new color = g_Color[id];
    g_SendingFlash = true;
    message_begin(MSG_ONE, g_ScreenFade, .player = id);
    write_short(FLASH_DURATION);
    write_short(FLASH_HOLD);
    write_short(0);
    write_byte(COLOR_RGB[color][0]);
    write_byte(COLOR_RGB[color][1]);
    write_byte(COLOR_RGB[color][2]);
    write_byte(BRIGHTNESS_ALPHA[g_Brightness[id]]);
    message_end();
    g_SendingFlash = false;
}
