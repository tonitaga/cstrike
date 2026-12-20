#include <amxmodx>
#include <amxmisc>
#include <string>
#include <reapi>
#include <cstrike>
#include <file>
#include <sqlx>
#include <incom_tokens>
#include <incom_newyear_gifts>
#include <incom_boost>
#include <incom_weapon_glory>
#include <incom_music>
#include <incom_teamdm_shooting>

#define TASK_STREAK_ITEMS 15400
#define TASK_STREAK_SOUND 15500

new g_StreakSoundKills[MAX_PLAYERS + 1];

new const STREAK_SOUND_KILLS[] = {2, 5, 10};
new const STREAK_SOUNDS[][] = {
    "misc/female/f_multikill.wav",
    "misc/female/f_killingspree.wav",
    "misc/female/f_godlike.wav"
};

#define SUPPORT_MOLOTOV    1
#define SUPPORT_HEALTHNADE 1

#if SUPPORT_MOLOTOV == 1
	#include <molotov>
#endif // SUPPORT_MOLOTOV

#if SUPPORT_HEALTHNADE == 1
	#include <healthnade>
#endif // SUPPORT_HEALTHNADE

new const PLUGIN[]		= "Incomsystem Kill Streak Reward";
new const VERSION[]		= "3.2";
new const AUTHOR[]		= "Tonitaga";

///> Название конфигурационного файла
new const CONFIG_FILE[] = "incom_kill_streak_reward.ini";

///> Название MOTD файла
new const MOTD_FILE[] = "incom_kill_streak_reward.txt";

///> Содержимое файла incom_kill_streak_reward.txt
new g_PrecachedMotdContent[2048];

///> CVAR переменные
new       amx_incom_kill_streak_enable;
new       amx_incom_kill_streak_reward_enable;
new Float:amx_incom_kill_streak_reward_max_health;
new       amx_incom_kill_streak_reward_block_health_on_knife_maps;

///> Серия убийств игроков
new g_Kills[33] = { 0, ... };
new g_TeamDmEnabled;
new g_MaxKills[33] = { 0, ... };

enum _:StreakReward
{
	RewardKills,
	RewardItem[32],
	RewardHealth,
	RewardArmor,
	RewardTokens,
	RewardSnowflakes
};
new Array:g_Rewards;

new const MOLOTOV_GRENADE[] = "weapon_molotovgrenade"; ///< Фиктивное наименование для гранаты "Молотов"
new const HEALTH_GRENADE[]  = "weapon_healthgrenade";  ///< Фиктивное наименование для гранаты "Хилка"

new const minKillStreakForNotify = 2; ///< Минимальная серия для начала уведомления в чат

///> Handle на базу данных
new Handle:g_DbHandle = Empty_Handle;

///> Наименование базы данных и таблицы
new const KILL_STREAK_DB_NAME[]    = "incom_kill_streak"; 
new const KILL_STREAK_TABLE_NAME[] = "incom_kill_streak"; 

///> Текущее название карты
new g_CurrentMapName[128];

///> Текущая карта ножевая
new is_knife_map = false;

///> Команды, которые сервер обрабатывает от клиента
new const MAP_STREAK_COMMAND_SAY[]      = "say /mapstreak";
new const MAP_STREAK_COMMAND_SAY_TEAM[] = "say_team /mapstreak";

new const TOP_STREAK_COMMAND_SAY[]      = "say /topstreak";
new const TOP_STREAK_COMMAND_SAY_TEAM[] = "say_team /topstreak";

///> Идентификаторы типа выбранной команды клиентом
new const TOP_STREAK = 1;
new const MAP_STREAK = 2;

///> ID таски для уведомления клиентов

public plugin_natives()
{
	set_native_filter("FilterOptionalNatives");
}

public FilterOptionalNatives(const name[], index, trap)
{
	if (!trap && (equal(name, "incom_tokens_credit") || equal(name, "incom_newyear_snowflakes_credit")
		|| equal(name, "incom_glory_blocks_weapon") || equal(name, "incom_sound_enabled")))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	register_event("DeathMsg", "HandleDeathEvent", "a");
	RegisterHookChain(RG_CBasePlayer_AddAccount, "OnTeamDmAddAccount");
	RegisterHookChain(RG_CBasePlayer_Spawn, "OnTeamDmSpawn", true);
	RegisterHookChain(RG_CBasePlayer_Killed, "OnTeamDmKilled", true);

	register_clcmd(MAP_STREAK_COMMAND_SAY, "OnMapStreakCommand")
	register_clcmd(MAP_STREAK_COMMAND_SAY_TEAM, "OnMapStreakCommand")

	register_clcmd(TOP_STREAK_COMMAND_SAY, "OnTopStreakCommand")
	register_clcmd(TOP_STREAK_COMMAND_SAY_TEAM, "OnTopStreakCommand")

	///> Будет вызываться раз в 8 минут. Думаю не так часто... Пусть пока так

	register_dictionary("incom_kill_streak_reward.txt")
}

public plugin_cfg()
{
	bind_pcvar_num(
		create_cvar(
			"amx_incom_kill_streak_enable", "1",
			.has_min = true, .min_val = 0.0,
			.has_max = true, .max_val = 1.0,
			.description = "Статус плагина^n\
							0 - Отключен^n\
							1 - Включен"
		),
		amx_incom_kill_streak_enable
	);

	bind_pcvar_num(
		create_cvar(
			"amx_incom_kill_streak_reward_enable", "0",
			.has_min = true, .min_val = 0.0,
			.has_max = true, .max_val = 1.0,
			.description = "Включить награды за серию убийств^n\
							0 - Отключен^n\
							1 - Включен"
		),
		amx_incom_kill_streak_reward_enable
	);

	bind_pcvar_float(
		create_cvar(
			"amx_incom_kill_streak_reward_max_health", "100.0",
			.has_min = true, .min_val = 100.0,
			.has_max = true, .max_val = 150.0,
			.description = "Максимальное количество HP, которое может быть после выдачи награды"
		),
		amx_incom_kill_streak_reward_max_health
	);

	bind_pcvar_num(
		create_cvar(
			"amx_incom_kill_streak_reward_block_health_on_knife_maps", "1",
			.has_min = true, .min_val = 0.0,
			.has_max = true, .max_val = 1.0,
			.description = "Блокировать выдачу HP на ножевых картах^n\
							0 - Отключен^n\
							1 - Включен"
		),
		amx_incom_kill_streak_reward_block_health_on_knife_maps
	);

	AutoExecConfig();
}

public plugin_precache()
{
	for (new i; i < sizeof STREAK_SOUNDS; i++)
		precache_sound(STREAK_SOUNDS[i]);

	new configDir[256];
	get_configsdir(configDir, charsmax(configDir));

	g_Rewards = ArrayCreate(StreakReward);
	PrecacheKillStreakConfig(configDir);
	PrecacheKillStreakMotdFile(configDir);

	CreateKillStreakTable();
}

public plugin_end()
{
	if (g_DbHandle != Empty_Handle)
	{
		SQL_FreeHandle(g_DbHandle);
	}

	ArrayDestroy(g_Rewards);
}

public client_connect(playerId)
{
	ResetKillStreak(playerId);
	ResetMaxKillStreak(playerId);
}

public client_disconnected(playerId)
{
	remove_task(TASK_STREAK_ITEMS + playerId);
	remove_task(TASK_STREAK_SOUND + playerId);
	g_StreakSoundKills[playerId] = 0;
	if (!amx_incom_kill_streak_enable)
	{
		return;
	}

	SavePlayerKillStreak(playerId);
	ResetKillStreak(playerId);
	ResetMaxKillStreak(playerId);
}

public OnConfigsExecuted()
{
    g_TeamDmEnabled = get_cvar_pointer("amx_incom_respawn_enable");
    if (g_TeamDmEnabled)
    {
        hook_cvar_change(g_TeamDmEnabled, "OnTeamDmChanged");
        SyncTeamDmMoney();
    }
}

public OnTeamDmChanged(cvar, const oldValue[], const newValue[])
{
    SyncTeamDmMoney();
}

bool:IsTeamDm()
{
    return g_TeamDmEnabled != 0 && get_pcvar_num(g_TeamDmEnabled) != 0;
}

bool:IsHumanPlayer(id)
{
    return id >= 1 && id <= MaxClients && is_user_connected(id)
        && !is_user_bot(id) && !is_user_hltv(id);
}

SyncTeamDmMoney()
{
    if (!IsTeamDm())
        return;

    for (new id = 1; id <= MaxClients; id++)
        if (IsHumanPlayer(id))
            cs_set_user_money(id, g_Kills[id], 0);
}

public OnTeamDmAddAccount(id)
{
    return IsTeamDm() && IsHumanPlayer(id) ? HC_SUPERCEDE : HC_CONTINUE;
}

public OnTeamDmSpawn(id)
{
    if (IsTeamDm() && IsHumanPlayer(id))
        cs_set_user_money(id, g_Kills[id], 0);
}

public OnTeamDmKilled(id)
{
    if (!IsTeamDm() || !IsHumanPlayer(id))
        return;

    // Some engine deaths, such as the map C4 blast, do not emit DeathMsg.
    if (g_Kills[id] && amx_incom_kill_streak_enable)
        SavePlayerKillStreak(id);
    ResetKillStreak(id);
    cs_set_user_money(id, 0, 0);
}

public HandleDeathEvent()
{
	new victimId = read_data(2);
	remove_task(TASK_STREAK_ITEMS + victimId);
	if (!amx_incom_kill_streak_enable && !IsTeamDm())
	{
		ResetKillStreak(victimId);
		return;
	}

	new killerId = read_data(1);
	if (amx_incom_kill_streak_enable)
		SavePlayerKillStreak(victimId);
	ResetKillStreak(victimId);

	if (killerId < 1 || killerId > MaxClients || killerId == victimId || !is_user_alive(killerId)
		|| !IsHumanPlayer(killerId) || !IsHumanPlayer(victimId))
		return;

	new TeamName:killerTeam = get_member(killerId, m_iTeam);
	new TeamName:victimTeam = get_member(victimId, m_iTeam);
	if (!incom_teamdm_ffa_mode()
		&& !((killerTeam == TEAM_CT && victimTeam == TEAM_TERRORIST)
		|| (killerTeam == TEAM_TERRORIST && victimTeam == TEAM_CT)))
		return;

	IncreaseKillStreak(killerId);
	PlayPersonalStreakSound(killerId, GetKillStreak(killerId));
	if (IsTeamDm())
		cs_set_user_money(killerId, GetKillStreak(killerId));
	if (amx_incom_kill_streak_enable)
		RewardKillStreak(killerId, GetKillStreak(killerId));
}

PlayPersonalStreakSound(id, kills)
{
    if (!LibraryExists("incom_music", LibType_Library) || !incom_sound_enabled(id, INCOM_SOUND_STREAK))
        return;
    for (new i; i < sizeof STREAK_SOUND_KILLS; i++)
        if (kills == STREAK_SOUND_KILLS[i])
        {
            // The match announcer owns the vox channel: hold the sound till it ends.
            if (incom_announcer_busy())
            {
                g_StreakSoundKills[id] = kills;
                remove_task(TASK_STREAK_SOUND + id);
                set_task(0.5, "RetryStreakSound", TASK_STREAK_SOUND + id);
                return;
            }
            client_cmd(id, "spk %s", STREAK_SOUNDS[i]);
            return;
        }
}

public RetryStreakSound(taskId)
{
    new id = taskId - TASK_STREAK_SOUND;
    if (!is_user_connected(id))
        return;
    if (incom_announcer_busy())
    {
        set_task(0.5, "RetryStreakSound", taskId);
        return;
    }
    PlayPersonalStreakSound(id, g_StreakSoundKills[id]);
}

stock RewardKillStreak(playerId, kills)
{
	new reward[StreakReward], tokenAward, snowflakeAward;
	new size = ArraySize(g_Rewards);
	for (new i; i < size; i++)
	{
		ArrayGetArray(g_Rewards, i, reward);
		if (reward[RewardKills] != kills)
			continue;

		if (reward[RewardTokens] && LibraryExists("incom_tokens", LibType_Library))
		{
			tokenAward += incom_tokens_credit(playerId, incom_boost_increase_reward(playerId, reward[RewardTokens]));
		}
		if (reward[RewardSnowflakes] && LibraryExists("incom_newyear_gifts", LibType_Library))
		{
			snowflakeAward += incom_newyear_snowflakes_credit(playerId, incom_boost_increase_reward(playerId, reward[RewardSnowflakes]));
		}
		if (amx_incom_kill_streak_reward_enable && (reward[RewardItem][0] || reward[RewardHealth] || reward[RewardArmor]))
		{
			new row[1];
			row[0] = i;
			set_task(0.25, "GiveKillStreakItems", TASK_STREAK_ITEMS + playerId, row, sizeof(row));
		}
	}

	if (tokenAward && snowflakeAward)
	{
		client_print_color(playerId, print_team_default, "[%L] %L", playerId, "INCOM_KILLSTREAK",
			playerId, "KILLSTREAK_CURRENCIES", kills, tokenAward, snowflakeAward);
		return;
	}
	if (tokenAward)
		client_print_color(playerId, print_team_default, "[%L] %L", playerId, "INCOM_KILLSTREAK",
			playerId, "KILLSTREAK_TOKENS", kills, tokenAward);
	if (snowflakeAward)
		client_print_color(playerId, print_team_default, "[%L] %L", playerId, "INCOM_KILLSTREAK",
			playerId, "KILLSTREAK_SNOWFLAKES", kills, snowflakeAward);
}

public GiveKillStreakItems(const row[], taskId)
{
	new playerId = taskId - TASK_STREAK_ITEMS;
	if (!amx_incom_kill_streak_enable || !amx_incom_kill_streak_reward_enable || !is_user_alive(playerId))
		return;

	new reward[StreakReward];
	ArrayGetArray(g_Rewards, row[0], reward);
	if (reward[RewardItem][0])
		GiveRewardItem(playerId, reward[RewardItem]);
	if (reward[RewardHealth])
		GiveRewardHealth(playerId, reward[RewardHealth]);
	if (reward[RewardArmor])
		GiveRewardArmor(playerId, reward[RewardArmor]);
}

stock GiveRewardItem(playerId, const rewardItem[])
{
	if (!is_user_alive(playerId)
		|| (LibraryExists("incom_weapon_glory", LibType_Library) && incom_glory_blocks_weapon(rewardItem)))
	{
		return;
	}

	new GiveType:giveType = GT_REPLACE;
	if (IsGrenade(rewardItem))
	{
		giveType = GT_APPEND;
	}

#if SUPPORT_MOLOTOV == 1
	///> Если это "Молотов", то выдаем через API плагина <molotov>
	if (IsMolotovGrenade(rewardItem) && !IsUserHasMolotov(playerId))
	{
		GiveUserMolotov(playerId);
		return;
	}
#endif // SUPPORT_MOLOTOV

#if SUPPORT_HEALTHNADE == 1
	///> Если это "Хилка", то выдаем через API плагина <healthnade>
	if (IsHealthGrenade(rewardItem) && !HealthNade_HasNade(playerId))
	{
		HealthNade_GiveNade(playerId);
		return;
	}
#endif // SUPPORT_HEALTHNADE

	rg_give_item(playerId, rewardItem, giveType);
}

stock GiveRewardHealth(playerId, rewardHealth)
{
	// Выходим, так как текущая карта "Ножевая" и выдача HP заблокирована
	if (amx_incom_kill_streak_reward_block_health_on_knife_maps && is_knife_map)
	{
		return;
	}

	if (!is_user_alive(playerId))
	{
		return;
	}

	new Float:currentHealth;
	get_entvar(playerId, var_health, currentHealth);

	new Float:newHealth = currentHealth + float(rewardHealth);
	new Float:maxHealth = amx_incom_kill_streak_reward_max_health;
	if (newHealth > maxHealth)
	{
		newHealth = maxHealth;
	}

	set_entvar(playerId, var_health, newHealth);
}

stock GiveRewardArmor(playerId, rewardArmor)
{
	if (!is_user_alive(playerId))
	{
		return;
	}

	new currentArmor;
	currentArmor = rg_get_user_armor(playerId);

	new newArmor = currentArmor + rewardArmor;
	if (newArmor > 100)
	{
		newArmor = 100;
	}

	rg_set_user_armor(playerId, newArmor, ARMOR_VESTHELM);
}

stock PrecacheKillStreakConfig(configDir[])
{
	new configFile[256];
	format(configFile, charsmax(configFile), "%s/%s", configDir, CONFIG_FILE);

	if (!file_exists(configFile))
	{
		server_print("[IncomKillStreak] Configuration file doesn't exists: %s", configFile);
		return;
	}

	new file = fopen(configFile, "rt");
	if (!file)
	{
		server_print("[IncomKillStreak] Can't open configuration file: %s", configFile);
		return;
	}

	new line[256];
	new killstreak[16];
	new rewardItem[32];
	new rewardHealth[16];
	new rewardArmor[16];
	new tokens[16], snowflakes[16];

	new lineNumber = 0;
	while (!feof(file))
	{
		++lineNumber;
		fgets(file, line, charsmax(line));
		trim(line);

		if (!line[0] || line[0] == ';' || line[0] == '^n')
		{
			continue;
		}

		new fields = parse(line, killstreak, charsmax(killstreak), rewardItem, charsmax(rewardItem),
			rewardHealth, charsmax(rewardHealth), rewardArmor, charsmax(rewardArmor),
			tokens, charsmax(tokens), snowflakes, charsmax(snowflakes));
		new kills = fields ? str_to_num(killstreak) : 0;
		if (kills > 0)
		{
			new reward[StreakReward];
			reward[RewardKills] = kills;
			if (fields >= 2)
				copy(reward[RewardItem], charsmax(rewardItem), rewardItem);
			reward[RewardHealth] = fields >= 3 ? max(0, str_to_num(rewardHealth)) : 0;
			reward[RewardArmor] = fields >= 4 ? max(0, str_to_num(rewardArmor)) : 0;
			reward[RewardTokens] = fields >= 5 ? max(0, str_to_num(tokens)) : 0;
			reward[RewardSnowflakes] = fields >= 6 ? max(0, str_to_num(snowflakes)) : 0;
			ArrayPushArray(g_Rewards, reward);
		}
		else
		{
			server_print("[IncomKillStreak] Parsing line error %d: %s", lineNumber, line);
		}
	}

	fclose(file);
	server_print("[IncomKillStreak] Load %d rewards from configuration file", ArraySize(g_Rewards));
}

stock PrecacheKillStreakMotdFile(configDir[])
{
	new motdFile[256];
	format(motdFile, charsmax(motdFile), "%s/%s", configDir, MOTD_FILE);

	if (!file_exists(motdFile))
	{
		server_print("[IncomKillStreak] Motd file doesn't exists: %s", motdFile);
		return;
	}

	new file = fopen(motdFile, "rt");
	if (!file)
	{
		server_print("[IncomKillStreak] Can't open motd file: %s", motdFile);
		return;
	}

	new line[256];
	new len = 0;
	while (!feof(file))
	{
		fgets(file, line, charsmax(line));
		
		trim(line);

		len += format(g_PrecachedMotdContent[len], charsmax(g_PrecachedMotdContent) - len, "%s", line);

		if (len >= charsmax(g_PrecachedMotdContent) - 100)
		{
			server_print("[IncomKillStreak] MOTD content too long, truncating");
			break;
		}
	}

	fclose(file);
	
	server_print("[IncomKillStreak] MOTD file loaded successfully: %s", motdFile);
	server_print("[IncomKillStreak] Content length: %d characters", len);
}

stock GetKillStreak(playerId)
{
	return g_Kills[playerId];
}

stock IncreaseKillStreak(playerId)
{
	g_Kills[playerId]++;
}

stock ResetKillStreak(playerId)
{
	g_Kills[playerId] = 0;
}

stock GetMaxKillStreak(playerId)
{
	return g_MaxKills[playerId];
}

stock UpdateMaxKillStreak(playerId, killstreak)
{
	g_MaxKills[playerId] = killstreak;
	if (killstreak >= minKillStreakForNotify)
	{
		client_print_color(playerId, print_team_default, "[%L] %L", LANG_PLAYER, "INCOM_KILLSTREAK", LANG_PLAYER, "YOUR_BEST_STREAK", killstreak);
	}
}

stock ResetMaxKillStreak(playerId)
{
	g_MaxKills[playerId] = 0;
}

stock IsGrenade(const item[])
{
	return (
		equal(item, "weapon_hegrenade") ||
		equal(item, "weapon_flashbang") ||
		equal(item, "weapon_smokegrenade") ||
		equal(item, MOLOTOV_GRENADE) ||
		equal(item, HEALTH_GRENADE)
	);
}

stock IsMolotovGrenade(const item[])
{
	return equal(item, MOLOTOV_GRENADE);
}

stock IsHealthGrenade(const item[])
{
	return equal(item, HEALTH_GRENADE);
}

stock SavePlayerKillStreak(playerId)
{
	if(is_user_bot(playerId) || !is_user_connected(playerId))
	{
		return;
	}

	new killstreak = GetKillStreak(playerId);
	if (killstreak <= GetMaxKillStreak(playerId))
	{
		return;
	}

	UpdateMaxKillStreak(playerId, killstreak);
	
	new authid[32];
	get_user_authid(playerId, authid, charsmax(authid));
	
	if(equal(authid, "ID_PENDING"))
	{
		return;
	}

	new playerName[128];
	get_user_name(playerId, playerName, charsmax(playerName));

	new escapedName[128];
	SQL_QuoteString(Empty_Handle, escapedName, charsmax(escapedName), playerName);

	new query[512];
	formatex(query, charsmax(query),
		"INSERT INTO `%s` (`steam_id`, `player_name`, `mapname`, `killstreak`) VALUES ('%s', '%s', '%s', %d) \
		ON CONFLICT(`steam_id`, `mapname`) DO UPDATE SET \
			`player_name` = excluded.`player_name`, \
			`killstreak` = CASE WHEN excluded.`killstreak` > `killstreak` THEN excluded.`killstreak` ELSE `killstreak` END;",
		KILL_STREAK_TABLE_NAME,
		authid,
		escapedName,
		g_CurrentMapName,
		killstreak
	);

	SQL_ThreadQuery(g_DbHandle, "KillStreakIgnoreHandle", query);
}

public OnMapStreakCommand(playerId)
{
	if (!amx_incom_kill_streak_enable)
	{
		return;
	}

	new query[512];
	formatex(query, charsmax(query),
		"SELECT `player_name`, `killstreak`   \
		 FROM `%s`                            \
		 WHERE `mapname`='%s'                 \
		 ORDER BY `killstreak` DESC LIMIT 10;",
		KILL_STREAK_TABLE_NAME,
		g_CurrentMapName
	);

	new data[3];
	data[0] = playerId;
	data[1] = MAP_STREAK;
	data[2] = get_user_userid(playerId);

	SQL_ThreadQuery(g_DbHandle, "KillStreakTopHandle", query, data, sizeof(data));
}

public OnTopStreakCommand(playerId)
{
	if (!amx_incom_kill_streak_enable)
	{
		return;
	}

	new query[512];
	formatex(query, charsmax(query),
		"SELECT `player_name`, MAX(`killstreak`) as killstreak \
		 FROM `%s`                                             \
		 GROUP BY `steam_id`                                   \
		 ORDER BY killstreak DESC LIMIT 10;",
		KILL_STREAK_TABLE_NAME
	);

	new data[3];
	data[0] = playerId;
	data[1] = TOP_STREAK;
	data[2] = get_user_userid(playerId);

	SQL_ThreadQuery(g_DbHandle, "KillStreakTopHandle", query, data, sizeof(data));
}

public KillStreakTopHandle(failstate, Handle:query, error[], errcode, data[], size)
{
	new playerId = data[0], motd[1536], description[148], mapName[96];
	new tableContent[1024], playerNames[10][MAX_NAME_LENGTH], scores[10][16], escapedName[81], tableLen, rows, required;
	if(failstate != TQUERY_SUCCESS)
	{
		server_print("[IncomKillStreak] Failed to execute top query: %s", error);
		return;
	}

	if (!is_user_connected(playerId) || get_user_userid(playerId) != data[2])
	{
		return;
	}

	copy(motd, charsmax(motd), g_PrecachedMotdContent);
	if (data[1] == TOP_STREAK)
		copy(description, charsmax(description), "Рекорды сервера за всё время");
	else
	{
		EscapeStreakMotdText(g_CurrentMapName, mapName, charsmax(mapName));
		formatex(description, charsmax(description), "Рекорды карты · %s", mapName);
	}
	replace(motd, charsmax(motd), "%DESCRIPTION%", description);
	while (rows < sizeof playerNames && SQL_MoreResults(query))
	{
		SQL_ReadResult(query, 0, playerNames[rows], charsmax(playerNames[]));
		required += 14 + formatex(scores[rows], charsmax(scores[]), "<td>%d", SQL_ReadResult(query, 1));
		rows++;
		SQL_NextRow(query);
	}
	new tableLimit = min(charsmax(tableContent), charsmax(motd) - strlen(motd) + 9);
	// Reserve space for every score before escaping the nicknames.
	new nameLimit = min(charsmax(escapedName), (tableLimit - required) / max(1, rows));
	if (contain(motd, "%CONTENT%") < 0 || tableLimit < required)
	{
		client_print_color(playerId, print_team_red, "^4[Статистика]^1 Топ серий временно недоступен.");
		return;
	}
	for (new row; row < rows; row++)
	{
		EscapeStreakMotdText(playerNames[row], escapedName, nameLimit);
		tableLen += formatex(tableContent[tableLen], tableLimit - tableLen,
			"<tr><td>%d<td>%s%s", row + 1, escapedName, scores[row]);
	}
	if (!rows)
		copy(tableContent, tableLimit, "<tr><td colspan=3>Рекордов пока нет.");
	replace(motd, charsmax(motd), "%CONTENT%", tableContent);
	show_motd(playerId, motd, "Топ серий убийств");
}

EscapeStreakMotdText(const input[], output[], limit)
{
	new length, i;
	while (input[i] && length < limit)
	{
		new ch = input[i] & 255;
		if (ch == '<' || ch == '>' || ch == '&')
		{
			if (length + (ch == '&' ? 5 : 4) > limit)
				break;
			length += copy(output[length], limit - length, ch == '<' ? "&lt;" : ch == '>' ? "&gt;" : "&amp;");
			i++;
			continue;
		}
		new end = i + 1;
		if (ch >= 192)
			while ((input[end] & 192) == 128)
				end++;
		if (length + end - i > limit)
			break;
		while (i < end)
			output[length++] = input[i++];
	}
	output[length] = 0;
}

stock CreateKillStreakTable()
{
	SQL_SetAffinity("sqlite");

	g_DbHandle = SQL_MakeDbTuple("", "", "", KILL_STREAK_DB_NAME);
	if (g_DbHandle == Empty_Handle)
	{
		server_print("[IncomKillStreak] Error on making db tuple");
		return;
	}

	get_mapname(g_CurrentMapName, charsmax(g_CurrentMapName));

	is_knife_map = false;
	if (containi(g_CurrentMapName, "35hp") != -1)
	{
		is_knife_map = true;
	}

	new query[512];
	formatex(query, charsmax(query),
		"CREATE TABLE IF NOT EXISTS `%s` (		\
			`steam_id` VARCHAR(32),				\
			`player_name` VARCHAR(128),			\
			`mapname` VARCHAR(128),			    \
			`killstreak` INTEGER,				\
			PRIMARY KEY (`steam_id`, `mapname`)	\
		);",
		KILL_STREAK_TABLE_NAME
	);

	SQL_ThreadQuery(g_DbHandle, "KillStreakIgnoreHandle", query);
}

public KillStreakIgnoreHandle(failstate, Handle:query, error[], errcode, data[], size)
{
	if(failstate != TQUERY_SUCCESS)
	{
		server_print("[IncomKillStreak] Failed to execute query: %s", error);
	}
}
