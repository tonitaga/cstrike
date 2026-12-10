#include <amxmodx>
#include <nvault>
#include <aes_v>

#define PLUGIN  "INCOM Currency Boost"
#define VERSION "1.1"
#define AUTHOR  "INCOMSYSTEM"

///> Boost strength: +25% => value * 5 / 4, integer math only
#define BOOST_NUMERATOR   5
#define BOOST_DENOMINATOR 4

///> Subscription durations
#define DURATION_ENDMAP -1
// 25 * 60 * 60 * 3 = 75 часов — трое суток с небольшим запасом
#define DURATION_TRIAL  (25 * 60 * 60 * 3)
#define DURATION_WEEK   (24 * 60 * 60 * 7)

#define ACCESS_COMMON 1
#define ACCESS_TRIAL  2

///> Menu purchase prices in AES bonus points (mirror the aes/bonus.ini items)
#define PRICE_MAP_END 200
#define PRICE_WEEK    1500

///> nvault: key = подтверждённый SteamID, value = "<expires_in> <used_trial>"
///> expires_in = 0 — специальный маркер «до конца карты» (не персистится осмысленно)
new g_Vault = INVALID_HANDLE;

new bool:g_PlayerHasBoost[33];
new g_PlayerBoostExpires[33];
new bool:g_PlayerUsedTrial[33];

new amx_incom_boost_enable;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	register_clcmd("say /boost",      "OnBoostStatusCommand");
	register_clcmd("say_team /boost", "OnBoostStatusCommand");
	register_clcmd("say /boostinfo",  "OnBoostInfoCommand");
	register_clcmd("say_team /boostinfo", "OnBoostInfoCommand");

	// Покупка из меню (/menu-subs) и напрямую из чата.
	register_clcmd("say /boosttrial", "public_IncomBoostTrial");
	register_clcmd("say_team /boosttrial", "public_IncomBoostTrial");
	register_clcmd("say /boostmap",   "OnBoostPurchaseMapEnd");
	register_clcmd("say_team /boostmap", "OnBoostPurchaseMapEnd");
	register_clcmd("say /boostweek",  "OnBoostPurchaseWeek");
	register_clcmd("say_team /boostweek", "OnBoostPurchaseWeek");

	bind_pcvar_num(
		create_cvar("amx_incom_boost_enable", "1",
			.has_min = true, .min_val = 0.0,
			.has_max = true, .max_val = 1.0,
			.description = "Статус плагина^n\
							0 - Отключен^n\
							1 - Включен"
		),
		amx_incom_boost_enable
	);

	g_Vault = nvault_open("incom_boost");
	if (g_Vault == INVALID_HANDLE)
	{
		set_fail_state("Unable to open the boost vault");
	}
}

public plugin_cfg()
{
	server_cmd("exec ^"addons/amxmodx/configs/incom_boost.cfg^"");
	server_exec();
	set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
	if (g_Vault != INVALID_HANDLE)
	{
		nvault_close(g_Vault);
	}
}

// Компакция nvault: close сбрасывает буферизованный журнал на диск в .vault,
// чтобы резкое закрытие консоли (крестик / Ctrl+C) не теряло свежие подписки.
public VaultSync()
{
	if (g_Vault != INVALID_HANDLE)
	{
		nvault_close(g_Vault);
		g_Vault = nvault_open("incom_boost");
	}
}

public plugin_natives()
{
	register_library("incom_boost");
	register_native("incom_boost_active", "NativeBoostActive");
	register_native("incom_boost_increase_reward", "NativeIncreaseReward");
}

public client_putinserver(playerId)
{
	if (!is_user_connected(playerId) || is_user_bot(playerId))
	{
		return;
	}

	LoadBoostStatus(playerId);
}

// Whether the player owns an active +25% currency boost.
public NativeBoostActive(pluginId, params)
{
	new playerId = get_param(1);
	if (playerId < 1 || playerId > MaxClients || !is_user_connected(playerId))
	{
		return false;
	}

	return amx_incom_boost_enable && g_PlayerHasBoost[playerId];
}

// Returns the reward with the boost already applied (or unchanged without it).
// The boost percentage stays private to this plugin — callers never do the math.
public NativeIncreaseReward(pluginId, params)
{
	new playerId = get_param(1);
	new amount = get_param(2);

	if (amount <= 0 || !amx_incom_boost_enable || playerId < 1 || playerId > MaxClients
		|| !is_user_connected(playerId) || !g_PlayerHasBoost[playerId])
	{
		return amount;
	}

	return amount * BOOST_NUMERATOR / BOOST_DENOMINATOR;
}

public OnBoostStatusCommand(playerId)
{
	if (!amx_incom_boost_enable)
	{
		return;
	}

	new data[3];
	data[0] = playerId;
	// -1 — «до конца карты» (expires не задан), иначе остаток в секундах
	data[1] = g_PlayerBoostExpires[playerId] > 0
		? g_PlayerBoostExpires[playerId] - get_systime()
		: -1;

	set_task(0.1, "NotifyAboutBoost", playerId, data, sizeof(data));
}

public OnBoostInfoCommand(playerId)
{
	if (!amx_incom_boost_enable)
	{
		return;
	}

	client_print_color(playerId, print_team_default,
		"^4[Усилитель]^1 +25%% ко всей валюте^1 от убийств, подарков, ^3ёлки^1 и серий убийств.^1");
	client_print_color(playerId, print_team_default,
		"^4[Усилитель]^1 Не действует на продажу скинов, дубликаты кейсов и апгрейд.");
}

// Menu purchase path: until map end for AES points.
public OnBoostPurchaseMapEnd(playerId)
{
	BoostPurchase(playerId, DURATION_ENDMAP, PRICE_MAP_END);
}

// Menu purchase path: one week for AES points.
public OnBoostPurchaseWeek(playerId)
{
	BoostPurchase(playerId, DURATION_WEEK, PRICE_WEEK);
}

// Deducts AES points only after a successful activation (same contract as aes/bonus.ini).
stock bool:BoostPurchase(playerId, duration, price)
{
	if (!amx_incom_boost_enable)
		return false;

	new points = aes_get_player_bonus(playerId);
	if (points < price)
	{
		client_print_color(playerId, print_team_default,
			"^4[Усилитель]^1 Не хватает AES очков: нужно ^4%d^1, у тебя ^3%d^1.", price, points);
		return false;
	}

	if (!IncreaseBoost(playerId, duration, ACCESS_COMMON))
		return false;

	aes_set_player_bonus(playerId, points - price);
	return true;
}

// AES bonus hooks (configs/aes/bonus.ini <call> entries).
public public_IncomBoostUntilMapEnd(playerId, count, maximum)
{
	return IncreaseBoost(playerId, DURATION_ENDMAP, ACCESS_COMMON);
}

public public_IncomBoostOneWeek(playerId, count, maximum)
{
	return IncreaseBoost(playerId, DURATION_WEEK, ACCESS_COMMON);
}

public public_IncomBoostTrial(playerId, count, maximum)
{
	if (g_PlayerUsedTrial[playerId])
	{
		client_print_color(playerId, print_team_default,
			"^4[Усилитель]^1 Пробный усилитель уже использован.");
		return false;
	}

	return IncreaseBoost(playerId, DURATION_TRIAL, ACCESS_TRIAL);
}

stock IncreaseBoost(playerId, duration, accessType)
{
	if (!amx_incom_boost_enable)
		return false;

	if (g_PlayerHasBoost[playerId])
	{
		client_print_color(playerId, print_team_default,
			"^4[Усилитель]^1 Усилитель уже активен.");
		return false;
	}

	new steamId[40];
	if (!GetBoostKey(playerId, steamId, charsmax(steamId)))
	{
		// Ключ кошелька ещё не подтверждён — на таком аккаунте подписку не выдаём.
		client_print_color(playerId, print_team_default,
			"^4[Усилитель]^1 Подписка недоступна: не подтверждён SteamID.");
		return false;
	}

	g_PlayerHasBoost[playerId] = true;

	// ENDMAP boost живёт только в кэше карты; expires = 0 — маркер «до конца карты».
	if (duration != DURATION_ENDMAP)
	{
		g_PlayerBoostExpires[playerId] = get_systime() + duration;
		EnableBoostStatus(steamId, g_PlayerBoostExpires[playerId], accessType);
	}

	new data[3];
	data[0] = playerId;
	data[1] = g_PlayerBoostExpires[playerId] > 0
		? g_PlayerBoostExpires[playerId] - get_systime()
		: -1;

	set_task(0.1, "NotifyAboutBoost", playerId, data, sizeof(data));

	return true;
}

stock EnableBoostStatus(const steamId[], expires, accessType)
{
	if (g_Vault == INVALID_HANDLE)
		return;

	new record[32];
	formatex(record, charsmax(record), "%d %d", expires, accessType == ACCESS_TRIAL ? 1 : 0);
	nvault_set(g_Vault, steamId, record);
}

stock LoadBoostStatus(playerId)
{
	new steamId[40];
	if (!GetBoostKey(playerId, steamId, charsmax(steamId)))
	{
		g_PlayerHasBoost[playerId] = false;
		g_PlayerUsedTrial[playerId] = false;
		g_PlayerBoostExpires[playerId] = 0;
		return;
	}

	new record[32];
	g_PlayerHasBoost[playerId] = false;
	g_PlayerUsedTrial[playerId] = false;
	g_PlayerBoostExpires[playerId] = 0;

	if (g_Vault != INVALID_HANDLE && nvault_get(g_Vault, steamId, record, charsmax(record)))
	{
		new expires, usedTrial;
		parse(record, expires, 15, usedTrial, 15);

		g_PlayerBoostExpires[playerId] = expires;
		g_PlayerUsedTrial[playerId]    = usedTrial != 0;
		g_PlayerHasBoost[playerId]     = expires > get_systime();
	}
}

stock bool:GetBoostKey(playerId, key[], length)
{
	if (!is_user_connected(playerId))
		return false;

	get_user_authid(playerId, key, length);
	if (!(equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6))
		|| equali(key, "STEAM_ID_PENDING") || contain(key, ":") < 0)
	{
		return false;
	}
	return true;
}

public NotifyAboutBoost(data[])
{
	new playerId = data[0];
	if (!amx_incom_boost_enable || !is_user_connected(playerId))
	{
		return;
	}

	if (!g_PlayerHasBoost[playerId])
	{
		client_print_color(playerId, print_team_default,
			"^4[Усилитель]^1 Усилитель больше не активен.");
		return;
	}

	if (data[1] <= 0)
	{
		client_print_color(playerId, print_team_default,
			"^4[Усилитель]^1 Активен до конца карты. +25%% ко всей валюте.");
		return;
	}

	new timeleft = data[1];
	new minutes = timeleft / 60;
	new hours = minutes / 60;

	client_print_color(playerId, print_team_default,
		"^4[Усилитель]^1 Активен ещё ^3%d ч %d мин^1. +25%% ко всей валюте.",
		hours, minutes % 60
	);
}
