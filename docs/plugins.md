# Кастомные плагины сервера

Все плагины подключаются через `configs/plugins.ini` (новогодние — в конце файла,
сгруппированы). Компиляция: `cstrike/addons/amxmodx/scripting/amxxpc.exe <файл>.sma`
(см. `AGENTS.md`).

## Новогоднее событие

| Плагин | Назначение | Конфиг |
|---|---|---|
| `incom_newyear_gifts.amxx` | Подарки на карте, снежинки, мины, кейсы, скины, апгрейд, задания | `configs/incom_newyear_gifts.cfg` |
| `incom_tokens.amxx` | Жетоны (валюта) | `configs/incom_tokens.cfg` |
| `incom_case_drops.amxx` | API роллов кейсов (`incom_case_drops.inc`) | — |
| `incom_case_stats.amxx` | Lifetime-статистика кейсов и валют (`/stats-case`) | — |
| `incom_currency_admin.amxx` | `amx_currency` — управление балансами | см. [currency-admin.md](./currency-admin.md) |

Точки появления подарков: `configs/incom_gift_points/<карта>.ini`
(`amx_gift_add` / `amx_gift_remove`).

Подробности механик: [cases-skins.md](./cases-skins.md).

## AES и статистика

`plugins-aes.ini` + `configs/aes/aes.cfg`, `configs/aes/bonus.ini` — см.
[aes.md](./aes.md). Статистика: `csstatsx_sql.amxx` (SQLite, cvars
`csstats_sql_*`, `csstats_rank "1"` = SteamID).

## Карты и раунды

| Плагин/конфиг | Назначение |
|---|---|
| `plugins-map_manager.ini`, `configs/map_manager*.ini` | MapManager: голосование (`mapm_rtv_percent 60`), планировщик (`mapm_timeleft_to_vote 2`), номинации, информер, эффекты голосования |
| `configs/maps.ini`, `maplists.ini`, `mappacks.ini`, `nightmaps.ini` | Списки карт, ночная ротация |
| `mode.amxx` + `configs/mode/` | Авто-уменьшение карты при низком онлайне; `/mode`, `/box`, `/change` |

## Геймплей

| Плагин | Назначение | Ключевые cvars |
|---|---|---|
| `incom_respawn.amxx` | Возрождение после смерти (TDM) | `amx_incom_respawn_enable 1/0` |
| `weapons_replacement.amxx` + `configs/weapons_replacement.ini` | Замена моделей оружия | — |
| `weaponstate_remember.amxx` | Запоминает state оружия | — |
| `weapons_maxclip.amxx` | Размер магазина | команда `weapon_maxclip` |
| `incom_weapons_delete.amxx` | Удаление лежащего оружия | — |
| `incom_gravity.amxx` | Гравитация | `amx_incom_gravity_*` |
| `incom_random_health.amxx` | Случайное HP | `amx_incom_random_health_*` |
| `incom_damage_control.amxx` | Контроль урона + подписка «+УРОН» | `amx_incom_damage_control_*` |
| `incom_kill_streak_reward.amxx` | Награды за серии убийств | `configs/incom_kill_streak_reward.ini` (серии → предметы/HP) |
| `reapi_healthnade.amxx` + `healthnade_aes_layer.amxx` | «Хилка» + мост AES | — |
| `molotov_grenade.amxx` + `molotov_aes_layer.amxx` | «Молотов» + мост AES | `molotov_*` (цена `molotov_cost`, радиус и т.д.) |
| `incom_grenade_change_models.amxx` | Новогодние модели гранат | `configs/incom_grenade_change_models.cfg` |
| `better_smoke.amxx` | Улучшенный дым | `amx_smokegren_*` (цвет, время жизни) |
| `team_grenade_trail.amxx` | Трассеры гранат по командам | `amx_grentrail_*` |
| `advanced_vampire.amxx` | Вампиризм | `configs/advanced_vampire_access.ini` |
| `e6a_knife.amxx`, `e6a_bhop.amxx` | Сильные удары ножом / Bhop-раунд | `amx_e6a_*` |
| `reapi_parachute.amxx` | Парашют | — |
| `amx_damager.amxx` | Показ урона | `amx_damager_*` |
| `amxx_grafity.amxx` | Кастомное граффити | — |
| `incom_random_health.amxx` | Событие случайного HP | `amx_incom_random_health_*` |
| `incom_camera_changer.amxx` | Камера при подключении | `amx_incom_camera_changer_*` |
| `incom_podbot.amxx` | Видимость PODBot в тёмных местах | `incom_podbot_dark_visibility 1` |
| `spectator_bot.amxx` | Боты-наблюдатели с рекламой | `configs/spectator_bot.ini` |
| `in_game_ads.amxx` | Баннеры на картах | `configs/in_game_ads/` |
| `random_models` (`amx_random_models_*`) | Случайные модели игроков | `configs/random_models.ini` |
| `custom_models.amxx` + `configs/custom_models.ini` | Персональные модели (IP/SteamID/флаг) | — |

## Чат и звук

| Плагин | Назначение | Конфиг |
|---|---|---|
| `chatmanager.amxx` + `chatmanager_addon.amxx` | Чат, префиксы (`configs/chatmanager_prefixes.ini`, blacklist, whitelist), `/rus`, `/eng` | — |
| `incom_music.amxx` | Музыка в конце раунда + заказ песен по TTS | `configs/incom_music.ini` (`"название" = "путь"`), cvars `amx_incom_music_*` |
| `incom_tts.amxx` | Озвучка чата | cvars `amx_incom_tts_enable/cooldown` |
| `incom_version.amxx` | `/version` | — |
| `f_ultimate_sounds.amxx` (выключен) | Звуки серий | `lastman_mode`, `streak_mode` и т.д. |

## Меню и интерфейс

| Файл | Назначение |
|---|---|
| `configs/player_menu.ini` | `/menu` сервера (разделы и команды) |
| `configs/custommenuitems.cfg` | Пункты AMX-меню |
| `configs/dance_menu.ini` | Танцы: `имя \| анимация \| модель \| кадр \| скорость \| флаги` |
| `configs/cmdaccess.ini` | Переопределение прав команд |
| `configs/clcmds.ini`, `cmds.ini`, `speech.ini`, `configs.ini` | Меню AMX |
| `configs/cvars.ini` | Пресеты cvar-меню |

## Модели игроков

- `configs/custom_models.ini` — персональные: `"IP|STEAMID|u|t|*"` `"модель_t"` `"модель_ct"`.
- `configs/random_models.ini` + `amx_random_models_*` — случайные для игроков.
- Новогодние: `models/player/santa_t`, `models/player/santa_ct`, шапки —
  `models/santa_hats/` (плагин `santa_hats.amxx`).
