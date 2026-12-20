#include <amxmodx>
#include <cstrike>
#include <engine>
#include <fakemeta>
#include <nvault>
#include <reapi>
#include <incom_newyear_gifts>
#include <incom_boost>

#define PLUGIN  "INCOM New Year Tree"
#define VERSION "1.1"
#define AUTHOR  "INCOMSYSTEM"

#define TREE_MODEL           "models/awp_india_christmast/christmast_tree_bigger.mdl"
#define TREE_CLASS           "incom_newyear_tree"
#define TREE_VAULT           "incom_tree"
#define TREE_COUNT           2
#define TREE_INTERACT_RADIUS 96.0

// Existing assets from the gifts plugin — nothing new to distribute.
#define TREE_LEGENDARY_SPARK "sprites/incom/newyear/gift_spark_legendary.spr"
#define TREE_LEGENDARY_SOUND "incom/newyear/gift_wave.wav"

// Unique per-player task id for the legendary fireworks bursts.
#define TASK_LEGENDARY_FX    471100

// Спавн-классы: [0] — CT (info_player_start), [1] — T (info_player_deathmatch)
new const TREE_SPAWN_CLASSES[TREE_COUNT][] = {"info_player_start", "info_player_deathmatch"};

// Centers between the main CT and T spawn rows, above the floor trace.
new const XMAS_TREE_MAP[] = "$2000$_xmas";
new const Float:XMAS_TREE_SPOTS[TREE_COUNT][3] = {{92.0, 670.0, -64.0}, {92.0, -478.0, -64.0}};
new bool:g_UseXmasTreeSpots;

new g_TreeEntities[TREE_COUNT];
new bool:g_TreeSpawned[TREE_COUNT];
new g_TreeVault = INVALID_HANDLE;
new g_TreeEnabled, g_TreeCooldown, g_TreeRewardMin, g_TreeRewardMax;
new g_TreeLegendaryChance, g_TreeLegendaryMultiplier;
new g_TreeEffectChance, g_TreeEffectDuration, g_TreeHoldTime;
new g_TreeMinPlayers;
new g_LegendarySpark;
new g_NewYearGiftsEnabled;
new bool:g_TreeWasActive;
new Float:g_TreeHoldStart[33];

public plugin_precache()
{
	precache_model(TREE_MODEL);
	g_LegendarySpark = precache_model(TREE_LEGENDARY_SPARK);
	precache_sound(TREE_LEGENDARY_SOUND);
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	new map[32];
	get_mapname(map, charsmax(map));
	g_UseXmasTreeSpots = equali(map, XMAS_TREE_MAP) != 0;

	bind_pcvar_num(
		create_cvar("incom_tree_enabled", "1",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 1.0,
			.description = "Ёлки желаний на спавнах^n0 - Отключены^n1 - Включены"),
		g_TreeEnabled
	);
	bind_pcvar_num(
		create_cvar("incom_tree_cooldown", "5",
			.has_min = true, .min_val = 1.0, .has_max = true, .max_val = 1440.0,
			.description = "Кулдаун подарка с ёлки, в минутах (по SteamID игрока)"),
		g_TreeCooldown
	);
	bind_pcvar_num(
		create_cvar("incom_tree_reward_min", "25",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 999999.0,
			.description = "Минимум снежинок с ёлки"),
		g_TreeRewardMin
	);
	bind_pcvar_num(
		create_cvar("incom_tree_reward_max", "60",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 999999.0,
			.description = "Максимум снежинок с ёлки"),
		g_TreeRewardMax
	);
	bind_pcvar_num(
		create_cvar("incom_tree_legendary_chance", "3",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 100.0,
			.description = "Шанс легендарной выдачи (снежинки x множитель), в процентах"),
		g_TreeLegendaryChance
	);
	bind_pcvar_num(
		create_cvar("incom_tree_legendary_multiplier", "10",
			.has_min = true, .min_val = 1.0, .has_max = true, .max_val = 100.0,
			.description = "Множитель снежинок за легендарную выдачу"),
		g_TreeLegendaryMultiplier
	);
	bind_pcvar_num(
		create_cvar("incom_tree_effect_chance", "25",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 100.0,
			.description = "Шанс способности (как из обычных подарков) с ёлки, в процентах"),
		g_TreeEffectChance
	);
	bind_pcvar_num(
		create_cvar("incom_tree_effect_duration", "60",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 300.0,
			.description = "Длительность способности с ёлки, в секундах"),
		g_TreeEffectDuration
	);
	bind_pcvar_num(
		create_cvar("incom_tree_hold_time", "3",
			.has_min = true, .min_val = 1.0, .has_max = true, .max_val = 30.0,
			.description = "Сколько секунд удерживать E рядом с ёлкой, чтобы получить подарок"),
		g_TreeHoldTime
	);
	bind_pcvar_num(
		create_cvar("incom_tree_min_players", "4",
			.has_min = true, .min_val = 0.0, .has_max = true, .max_val = 32.0,
			.description = "Минимум игроков в командах для получения подарка с ёлки^n\
							0 - без ограничения"),
		g_TreeMinPlayers
	);

	// Состояние cvar-ов отслеживается поллингом в TreeThink — hook_cvar_change
	// здесь приводил к падению HLDS при загрузке карты (подтверждено бисекцией).
	g_NewYearGiftsEnabled = get_cvar_pointer("incom_newyear_gifts_enabled");

	g_TreeVault = nvault_open(TREE_VAULT);
	if (g_TreeVault == INVALID_HANDLE)
	{
		set_fail_state("Unable to open the wish tree vault");
		return;
	}

	server_cmd("exec ^"addons/amxmodx/configs/incom_tree.cfg^"");
	server_exec();

	g_TreeWasActive = IsTreeActive();
	if (g_TreeWasActive)
	{
		SpawnTrees();
	}

	set_task(0.25, "TreeThink", .flags = "b");
	set_task(150.0, "VaultSync", .flags = "b");
}

public plugin_end()
{
	if (g_TreeVault != INVALID_HANDLE)
	{
		nvault_close(g_TreeVault);
	}
}

// Компакция nvault: close сбрасывает буферизованный журнал на диск в .vault,
// чтобы резкое закрытие консоли (крестик / Ctrl+C) не теряло кулдауны ёлки.
public VaultSync()
{
	if (g_TreeVault != INVALID_HANDLE)
	{
		nvault_close(g_TreeVault);
		g_TreeVault = nvault_open(TREE_VAULT);
	}
}

bool:IsTreeActive()
{
	return g_TreeEnabled && g_NewYearGiftsEnabled && get_pcvar_num(g_NewYearGiftsEnabled);
}

RemoveTrees()
{
	for (new side; side < TREE_COUNT; side++)
	{
		if (is_valid_ent(g_TreeEntities[side]))
		{
			remove_entity(g_TreeEntities[side]);
		}
		g_TreeEntities[side] = 0;
		g_TreeSpawned[side] = false;
	}
}

SpawnTrees()
{
	RemoveTrees();

	for (new side; side < TREE_COUNT; side++)
	{
		new Float:origin[3];
		if (!FindTreeSpot(side, origin))
		{
			server_print("[NewYearTree] No valid spawn spot on side %d", side);
			continue;
		}

		new tree = create_entity("info_target");
		if (!tree)
		{
			continue;
		}

		entity_set_string(tree, EV_SZ_classname, TREE_CLASS);
		entity_set_model(tree, TREE_MODEL);
		entity_set_int(tree, EV_INT_movetype, MOVETYPE_NONE);
		entity_set_int(tree, EV_INT_solid, SOLID_NOT);
		entity_set_origin(tree, origin);
		g_TreeEntities[side] = tree;
		g_TreeSpawned[side] = true;
	}
}

bool:FindTreeSpot(side, Float:origin[3])
{
    if (g_UseXmasTreeSpots)
    {
        origin = XMAS_TREE_SPOTS[side];
        if (IsGroundSpot(origin) && HasTreeSpawnClearance(origin))
            return true;
    }

    new const Float:offsets[][] = {
        {72.0, 0.0}, {-72.0, 0.0}, {0.0, 72.0}, {0.0, -72.0},
        {96.0, 96.0}, {-96.0, 96.0}, {96.0, -96.0}, {-96.0, -96.0}
    };
    new spawnEntity = -1, trace = create_tr2();
    new Float:spawnOrigin[3], Float:fraction;

    while ((spawnEntity = find_ent_by_class(spawnEntity, TREE_SPAWN_CLASSES[side])) > 0)
    {
        entity_get_vector(spawnEntity, EV_VEC_origin, spawnOrigin);
        for (new i; i < sizeof offsets; i++)
        {
            origin = spawnOrigin;
            origin[0] += offsets[i][0];
            origin[1] += offsets[i][1];
            engfunc(EngFunc_TraceLine, spawnOrigin, origin, IGNORE_MONSTERS, 0, trace);
            get_tr2(trace, TR_flFraction, fraction);
            if (fraction == 1.0 && !get_tr2(trace, TR_StartSolid)
                && IsGroundSpot(origin) && HasTreeSpawnClearance(origin))
            {
                free_tr2(trace);
                return true;
            }
        }
    }

    free_tr2(trace);
    return false;
}

bool:HasTreeSpawnClearance(const Float:origin[3])
{
    new spawnEntity;
    new Float:spawnOrigin[3];

    for (new side; side < TREE_COUNT; side++)
    {
        spawnEntity = -1;
        while ((spawnEntity = find_ent_by_class(spawnEntity, TREE_SPAWN_CLASSES[side])) > 0)
        {
            entity_get_vector(spawnEntity, EV_VEC_origin, spawnOrigin);
            if (get_distance_f(origin, spawnOrigin) < 64.0)
                return false;
        }
    }
    return true;
}

bool:IsGroundSpot(Float:origin[3])
{
	new Float:start[3], Float:finish[3], Float:fraction, Float:normal[3];
	start = origin;
	finish = origin;
	start[2] += 32.0;
	finish[2] -= 96.0;

	new trace = create_tr2();
	engfunc(EngFunc_TraceLine, start, finish, IGNORE_MONSTERS, 0, trace);
	get_tr2(trace, TR_flFraction, fraction);
	get_tr2(trace, TR_vecEndPos, origin);
	get_tr2(trace, TR_vecPlaneNormal, normal);
	new bool:valid = fraction < 1.0 && !get_tr2(trace, TR_StartSolid) && normal[2] >= 0.65;
	free_tr2(trace);

	origin[2] += 1.0;
	return valid && engfunc(EngFunc_PointContents, origin) == CONTENTS_EMPTY;
}

// Периодический проход: слежу за cvar-ами, HUD по центру у любой ёлки + удержание E.
public TreeThink()
{
	// Поллинг вместо hook_cvar_change: спавн/удаление ёлок при смене настроек.
	new bool:active = IsTreeActive();
	if (active != g_TreeWasActive)
	{
		g_TreeWasActive = active;
		if (active)
		{
			SpawnTrees();
		}
		else
		{
			RemoveTrees();
		}
	}

	if (!active)
	{
		return;
	}

	// Как у подарков на карте: при малом онлайне подарок с ёлки не выдаётся.
	new minimum = clamp(g_TreeMinPlayers, 0, MaxClients);
	new playing = 0;
	if (minimum)
	{
		new roster[MAX_PLAYERS], online;
		get_players(roster, online, "ch");
		for (new i = 0; i < online; i++)
		{
			new CsTeams:team = cs_get_user_team(roster[i]);
			if (team == CS_TEAM_T || team == CS_TEAM_CT)
				playing++;
		}
	}
	new bool:notEnoughPlayers = minimum > 0 && playing < minimum;

	new players[MAX_PLAYERS], count;
	new remaining;
	get_players(players, count, "ah");

	for (new i; i < count; i++)
	{
		new playerId = players[i];

		// Ботам — ни HUD, ни наград.
		if (is_user_bot(playerId))
		{
			g_TreeHoldStart[playerId] = 0.0;
			continue;
		}

		new Float:playerOrigin[3];
		entity_get_vector(playerId, EV_VEC_origin, playerOrigin);

		new bool:nearTree = false;
		for (new side; side < TREE_COUNT; side++)
		{
			if (!g_TreeSpawned[side] || !is_valid_ent(g_TreeEntities[side]))
				continue;

			new Float:sideOrigin[3];
			entity_get_vector(g_TreeEntities[side], EV_VEC_origin, sideOrigin);
			if (get_distance_f(playerOrigin, sideOrigin) <= TREE_INTERACT_RADIUS)
			{
				nearTree = true;
				break;
			}
		}

		if (!nearTree)
		{
			if (g_TreeHoldStart[playerId] > 0.0)
			{
				g_TreeHoldStart[playerId] = 0.0;
				rg_send_bartime(playerId, 0, true);
			}
			continue;
		}

		if (notEnoughPlayers)
		{
			if (g_TreeHoldStart[playerId] > 0.0)
			{
				g_TreeHoldStart[playerId] = 0.0;
				rg_send_bartime(playerId, 0, true);
			}
			ShowTreeHud(playerId, 255, 170, 130,
				"Ёлка желаний^nНужно минимум %d игроков (сейчас %d)", minimum, playing);
			continue;
		}

		remaining = TreeCooldownRemaining(playerId);

		if (remaining > 0)
		{
			if (g_TreeHoldStart[playerId] > 0.0)
			{
				g_TreeHoldStart[playerId] = 0.0;
				rg_send_bartime(playerId, 0, true);
			}
			ShowTreeHud(playerId, 255, 200, 130,
				"Подарок уже забран^nВозвращайся через %02d:%02d", remaining / 60, remaining % 60);
			continue;
		}

		new bool:holding = (entity_get_int(playerId, EV_INT_button) & IN_USE) != 0;
		if (!holding)
		{
			if (g_TreeHoldStart[playerId] > 0.0)
			{
				g_TreeHoldStart[playerId] = 0.0;
				rg_send_bartime(playerId, 0, true);
			}
			ShowTreeHud(playerId, 144, 235, 180,
				"Ёлка желаний^nУдерживай [E] - получишь подарок");
			continue;
		}

		if (g_TreeHoldStart[playerId] <= 0.0)
		{
			// Полоса удержания как при разминировании/минировании — системный BarTime.
			g_TreeHoldStart[playerId] = get_gametime();
			rg_send_bartime(playerId, clamp(g_TreeHoldTime, 1, 30), true);
		}

		new Float:holdProgress = (get_gametime() - g_TreeHoldStart[playerId]) / float(g_TreeHoldTime);
		if (holdProgress >= 1.0)
		{
			g_TreeHoldStart[playerId] = 0.0;
			rg_send_bartime(playerId, 0, true);
			GiveTreeReward(playerId);
			continue;
		}

		// Пока игрок держит E, движок сам рисует полосу BarTime — HUD не нужен.
	}
}

ShowTreeHud(playerId, red, green, blue, const message[], any:...)
{
	new formatted[192];
	vformat(formatted, charsmax(formatted), message, 6);

	// Director HUD stack: keeps the four regular HUD channels for the
	// permanent blocks. Holdtime slightly above the 0.25 s TreeThink
	// interval — identical redraws overlap harmlessly, and AMXX tasks never
	// fire early, so a tiny reserve keeps the prompt from blinking.
	set_dhudmessage(red, green, blue, -1.0, 0.42, 0, 0.0, 0.30, 0.05, 0.0);
	show_dhudmessage(playerId, "%s", formatted);
}

TreeCooldownRemaining(playerId)
{
	new key[40], lastUsed = 0;
	if (!GetTreeKey(playerId, key, charsmax(key)))
		return 0;

	new buffer[16];
	if (g_TreeVault != INVALID_HANDLE && nvault_get(g_TreeVault, key, buffer, charsmax(buffer)))
		lastUsed = str_to_num(buffer);

	new cooldownSeconds = clamp(g_TreeCooldown, 1, 1440) * 60;
	return max(0, cooldownSeconds - (get_systime() - lastUsed));
}

GetTreeKey(playerId, key[], length)
{
	get_user_authid(playerId, key, length);
	if (!(equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6))
		|| equali(key, "STEAM_ID_PENDING") || contain(key, ":") < 0)
	{
		return false;
	}
	return true;
}

GiveTreeReward(playerId)
{
	new roll = random_num(0, 9999);
	new legendaryWeight = clamp(g_TreeLegendaryChance, 0, 100) * 100;
	new bool:legendary = roll < legendaryWeight;

	new amount = random_num(clamp(g_TreeRewardMin, 0, 999999), clamp(g_TreeRewardMax, 0, 999999));

	// Легендарная выдача — только снежинки с множителем, без шансов и эффектов.
	if (legendary)
	{
		amount *= clamp(g_TreeLegendaryMultiplier, 1, 100);

		new playerName[MAX_NAME_LENGTH];
		get_user_name(playerId, playerName, charsmax(playerName));
		log_amx("[NewYearTree] Legendary gift: %s got +%d snowflakes", playerName, amount);
	}

	amount = incom_boost_increase_reward(playerId, amount);
	amount = incom_newyear_snowflakes_credit(playerId, amount);

	// Награда всегда приходит в чат тому, кто забрал подарок.
	if (legendary)
	{
		client_print_color(playerId, print_team_default,
			"^4[Ёлка]^1 Легендарный подарок! ^4+%d снежинок^1!", amount);
	}
	else
	{
		client_print_color(playerId, print_team_default,
			"^4[Ёлка]^1 Ты забрал подарок: ^4+%d снежинок^1.", amount);
	}

	if (legendary)
	{
		CelebrateLegendary(playerId);
	}

	if (g_TreeVault != INVALID_HANDLE)
	{
		new key[40], record[16];
		if (GetTreeKey(playerId, key, charsmax(key)))
		{
			formatex(record, charsmax(record), "%d", get_systime());
			nvault_set(g_TreeVault, key, record);
		}
	}

	// Способность (как из обычных подарков) — только у обычной выдачи.
	if (!legendary)
	{
		new effectChance = clamp(g_TreeEffectChance, 0, 100) * 100;
		if (random_num(0, 9999) < effectChance)
		{
			incom_newyear_gift_effect_random(playerId, clamp(g_TreeEffectDuration, 0, 300));
		}
	}
}

// Temporary engine effects avoid persistent entities during the celebration.
CelebrateLegendary(playerId)
{
	// Фанфары всем: знакомые колокольчики подарков, но выше тоном.
	new players[MAX_PLAYERS], count;
	get_players(players, count, "ch");
	for (new i; i < count; i++)
	{
		rh_emit_sound2(players[i], players[i], CHAN_ITEM, TREE_LEGENDARY_SOUND,
			VOL_NORM, ATTN_NONE, 0, 140);
	}

	// Белая вспышка экрана счастливчику.
	message_begin(MSG_ONE, get_user_msgid("ScreenFade"), _, playerId);
	write_short((1 << 12)); // fade 1 сек
	write_short((1 << 10)); // hold 0.25 сек
	write_short(0);         // FFADE_IN
	write_byte(255);
	write_byte(255);
	write_byte(255);
	write_byte(160);
	message_end();

	// Столб света: колонна легендарных свечений над игроком.
	new Float:origin[3];
	entity_get_vector(playerId, EV_VEC_origin, origin);

	for (new level; level < 6; level++)
	{
		message_begin_f(MSG_PVS, SVC_TEMPENTITY, origin);
		write_byte(TE_SPRITE);
		write_coord_f(origin[0]);
		write_coord_f(origin[1]);
		write_coord_f(origin[2] + 40.0 + level * 40.0);
		write_short(g_LegendarySpark);
		write_byte(2 + level);  // масштаб шире к небу
		write_byte(200);        // яркость
		message_end();
	}

	// Салют: три всплеска искр с интервалом в полсекунды.
	set_task(0.5, "LegendaryFirework", TASK_LEGENDARY_FX + playerId, "", 0, "a", 2);
}

// Веер легендарных искр вверх вокруг счастливчика.
public LegendaryFirework(taskId)
{
	new playerId = taskId - TASK_LEGENDARY_FX;
	if (playerId < 1 || playerId > MaxClients || !is_user_connected(playerId) || !is_user_alive(playerId))
	{
		return;
	}

	new Float:origin[3];
	entity_get_vector(playerId, EV_VEC_origin, origin);
	origin[2] += 56.0;

	message_begin_f(MSG_PVS, SVC_TEMPENTITY, origin);
	write_byte(TE_SPRITE_SPRAY);
	write_coord_f(origin[0]);
	write_coord_f(origin[1]);
	write_coord_f(origin[2]);
	write_coord_f(random_float(-24.0, 24.0)); // разлёт по X
	write_coord_f(random_float(-24.0, 24.0)); // разлёт по Y
	write_coord_f(random_float(90.0, 150.0)); // вверх
	write_short(g_LegendarySpark);
	write_byte(14); // количество искр
	write_byte(14); // скорость
	write_byte(80); // разброс
	message_end();
}
