# AES — Advanced Experience System

Опыт, уровни, звания и бонусы. Плагины форка 0.5.9.1 (serfreeman1337) подключены
через `configs/plugins-aes.ini`:

| Плагин | Роль |
|---|---|
| `aes_main.amxx` | Ядро: трекинг игроков, хранение опыта |
| `aes_exp_cstrike.amxx` | Начисление опыта за действия CS |
| `aes_informer.amxx` | HUD-информер под радаром |
| `aes_statsx_cstrike.amxx` | Красивые топы и статистика |
| `aes_exp_editor.amxx` | Меню админа для правки опыта/уровней |
| `aes_bonus_system.amxx` + `aes_bonus_cstrike.amxx` | Бонусы `/anew` и выдача на спавне |
| `exitem_respawn.amxx` | Возрождение из меню ANEW |

Мосты в новогодние механики: `healthnade_aes_layer.amxx` и `molotov_aes_layer.amxx`
— позволяют купить «Хилку» и «Молотов» через бонусы.

## Хранение и отслеживание (`configs/aes/aes.cfg`)

- `aes_track_mode "1"` — привязка опыта: `-1` авто, `0` ник, `1` SteamID, `2` IP.
- `aes_sql_driver "sqlite"` + `aes_sql_name "aes_player_stats"` — SQLite-база
  (таблица `aes_sql_table`), `aes_sql_create_db "1"` сам создаёт таблицу.
- `aes_track_pause "0"` — 1 = заморозить начисление опыта.
- `aes_track_bots "0"` — 1 = учитывать ботов.

## Уровни

`aes_level "0.0 40.0 … 24000.0"` — список порогов опыта. Уровень игрока = сколько
порогов пройдено. Править аккуратно: изменения ретроактивно не пересчитывают
статистику в SQL.

## Опыт за действия (`aes_exp_cstrike`)

| Cvar | Действие | Текущее значение |
|---|---|---|
| `aes_xp_frag` | убийство | 5.0 |
| `aes_xp_hs` | убийство в голову | 10.0 |
| `aes_xp_c4_plant` / `explode` / `defused` | установка/взрыв/разминирование | 5.0 / 10.0 / 10.0 |
| `aes_xp_hostage_got` / `rescue` | спасение заложников | 20.0 / 20.0 |
| `aes_xp_vip_escaped` / `killed` | VIP-механики | 10.0 / 10.0 |
| `aes_xp_death` | штраф за смерть | 0.0 |
| `aes_xp_goal_min_players` | мин. игроков для бонусного опыта | 2.0 |
| `aes_xp_ffa` | режим FFA | 0 |

## Бонусы ANEW (`/anew`)

- `aes_anew_frags` и т.п. — таблицы «количество действие → сколько бонусов».
- `aes_bonus_levelup "10"` — бонусов за новый уровень.
- `aes_bonus_enable "1"` — вкл/выкл бонусы; `aes_bonus_spawn "1"` — выдача на спавне.
- `aes_block_round_bonus_on_pistol_and_knife_maps "1"` — блок бонусов на pistol/knife
  картах (список `aes_lockmap "<карта>"` в `aes.cfg`).
- Меню бонусов описывается в `configs/aes/bonus.ini`: секции `[menu]`, `[items]`,
  `[spawn]`; элементы `<call>` (вызов функции плагина) и `<give>` (выдача предмета).
  Квалификаторы: `points`, `exp`, `level`, `levels`, `time`, `round`, `flag`
  (например `t` — только T, `~t` — все кроме T, `a~t` — нужен флаг `a` и команда T).

## Команды

| Команда | Кто | Что |
|---|---|---|
| `say /anew` | игроки | Меню бонусов |
| `say /aenable` | игроки | Переключить HUD-информер |
| `aes_exp_menu_set <цель> <опыт>` | ADMIN_CVAR | Установить опыт |
| `aes_exp_menu_level <цель> <уровень>` | ADMIN_CVAR | Установить уровень |
| `aes_exp_menu` | консоль | Включить меню редактора |

## Звания и веб-статистика

Пороги званий: `aes_statsx_skill` (60…210). Картинки званий для веб-MOTD —
`web/skill/`, стили — `web/aes_v.css`.

## Статистика (csstatsx_sql)

Ранк и статистика хранятся в SQLite: `csstats_sql_db "amxx"`, таблица `csstats`,
`csstats_rank "1"` (SteamID), обновление на диск `csstats_sql_update "-1"`.
Команды игроков: `/rank`, `/top15`, `/rankstats`, `/stats`, `/me`, `/hp`.
