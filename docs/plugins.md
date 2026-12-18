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
| `incom_boost.amxx` | УСИЛИТЕЛЬ +25% к снежинкам/жетонам (подписка за AES очки) | cvar `amx_incom_boost_enable` (в `configs/incom_boost.cfg`) |
| `incom_boost.amxx` | VIP-ускоритель опыта AES +50% | cvar `amx_incom_xp_boost_enable` (в `configs/incom_boost.cfg`) |
| `incom_newyear_tree.amxx` | Ёлка желаний рядом со спавнами CT и T | `configs/incom_tree.cfg` |
| `incom_snow.amxx` | Снег с автоматической настройкой интенсивности при входе | `configs/plugins/plugin-incom_snow.cfg`, `incom_snow_intensity` (0–3, по умолчанию 3) |

Точки появления подарков: `configs/incom_gift_points/<карта>.ini`
(`amx_gift_add` / `amx_gift_remove`).

Подробности механик: [cases-skins.md](./cases-skins.md).

### УСИЛИТЕЛЬ валют (+25%)

Покупается за AES очки в `/anew` (цены как у «+ УРОН»: до конца карты — 200,
неделя — 1500, пробная 3 дня — бесплатно один раз) и из `/menu` → «Магазин»
→ «Подписки» → «УСИЛИТЕЛЬ ВАЛЮТЫ». Там доступны `/boosttrial`,
`/boostmap` (200), `/boostweek` (1500); очки списываются только при успешной
активации. Команда `/boost` показывает статус и общий бонус. Подписка
добавляет 25 процентных пунктов к бонусу престижа на награды за убийства,
подарки, ёлку, серии и задания. Для маленьких выплат дробная часть бонуса
определяет шанс получить дополнительную единицу валюты. Начисления проходят
через `incom_boost_increase_reward(id, reward)` из `include/incom_boost.inc`.

VIP-ускоритель опыта доступен там же. Он действует независимо от усилителя
валюты и даёт +50% к заработанному XP AES по тем же ценам.

### Ёлка желаний

Ёлки ставятся рядом со спавнами CT и T (`info_player_start`, `info_player_deathmatch`)
на свободной площадке в стороне от точек появления. Сквозь модель можно пройти.
Получение — удержание
[E] рядом с ёлкой (`incom_tree_hold_time`, 3 сек), прогресс — системная полоса
BarTime как при разминировании; рядом в HUD выводится подсказка.

`configs/incom_tree.cfg`: кулдаун (по SteamID, nvault `incom_tree`), снежинки
мин/макс, шанс и множитель легендарной выдачи (только снежинки × множитель),
шанс и длительность способности из обычных подарков, минимум игроков в
командах для выдачи (`incom_tree_min_players`, как у подарков на карте).
Награда пишется в чат забравшему. Ёлка активна только при включенном событии;
до кулдауна HUD пишет остаток ММ:СС.

## AES и статистика

`plugins-aes.ini` + `configs/aes/aes.cfg`, `configs/aes/bonus.ini` — см.
[aes.md](./aes.md). Статистика: `csstatsx_sql.amxx` (SQLite, cvars
`csstats_sql_*`, `csstats_rank "1"` = SteamID).

## Карты и раунды

| Плагин/конфиг | Назначение |
|---|---|
| `plugins-map_manager.ini`, `configs/map_manager*.ini` | MapManager: голосование, RTV, номинации, планировщик — см. [map-manager.md](./map-manager.md) |
| `configs/maps.ini`, `maplists.ini`, `mappacks.ini`, `nightmaps.ini` | Списки карт, ночная ротация |
| `mode.amxx` + `configs/mode/` | Авто-уменьшение карты при низком онлайне; `/mode`, `/box`, `/change` |

## Геймплей

| Плагин | Назначение | Ключевые cvars |
|---|---|---|
| `incom_respawn.amxx` | Возрождение после смерти (TDM) | `amx_incom_respawn_enable 1/0` |
| `incom_side_swap.amxx` | Автоматическая смена сторон на `de_*` и `cs_*` | `amx_incom_side_swap_rounds` |
| `incom_kill_flash.amxx` | Личная полупрозрачная вспышка после убийства соперника, включая убийства ножом | `/menu` → «Ещё» → «Вспышка за убийство» |
| `incom_weapon_glory.amxx` | «Оружие славы» в TeamDM | `amx_incom_weapon_glory_*` |
| `weapons_replacement.amxx` + `configs/weapons_replacement.ini` | Замена моделей оружия | — |
| `weaponstate_remember.amxx` | Запоминает state оружия | — |
| `weapons_maxclip.amxx` | Размер магазина | команда `weapon_maxclip` |
| `incom_weapons_delete.amxx` | Удаление лежащего оружия | — |
| `incom_gravity.amxx` | Случайное изменение гравитации на 60 секунд по настройке сервера | `amx_incom_gravity_max_duration` |
| `incom_random_health.amxx` | Случайное HP | `amx_incom_random_health_*` |
| `incom_damage_control.amxx` | Контроль урона + подписка «+УРОН» | `amx_incom_damage_control_*` |
| `incom_kill_streak_reward.amxx` | Награды за серии убийств | `configs/incom_kill_streak_reward.ini` (серии → предметы/HP) |
| `incom_flag.amxx` | Захват нейтрального флага в TeamDM | [plugin-incom_flag.cfg](../cstrike/addons/amxmodx/configs/plugins/plugin-incom_flag.cfg) |
| `reapi_healthnade.amxx` + `healthnade_aes_layer.amxx` | «Хилка» + мост AES. При питье и броске действует максимум здоровья с бонусом AES за спавн | `HealthNade_NadeDrop 0` в [HealthNade.cfg](../cstrike/addons/amxmodx/configs/plugins/HealthNade.cfg) отключает выпадение после смерти |
| `molotov_grenade.amxx` + `molotov_aes_layer.amxx` | «Молотов» + мост AES. После смерти игрока «Молотов» нельзя подобрать | `molotov_*` (цена `molotov_cost`, радиус и т.д.) |
| `incom_grenade_change_models.amxx` | Новогодние модели гранат | `configs/incom_grenade_change_models.cfg` |
| `better_smoke.amxx` | Улучшенный дым | `amx_smokegren_*` (цвет, время жизни) |
| `team_grenade_trail.amxx` | Трассеры гранат по командам | `amx_grentrail_*` |
| `advanced_vampire.amxx` | Вампиризм за убийство соперника-человека | `configs/advanced_vampire_access.ini` |
| `e6a_knife.amxx`, `e6a_bhop.amxx` | Сильные удары ножом / Bhop-режим на 60 секунд по настройке сервера. Длительность задаёт `amx_e6a_bhop_timer` и переход между раундами её не сбрасывает. Во время музыкальной волны запуск проверяется каждые 5 секунд | `amx_e6a_*` |
| `reapi_parachute.amxx` | Парашют | — |
| `amx_damager.amxx` | Показ урона | `amx_damager_*` |
| `amxx_grafity.amxx` | Кастомное граффити | — |
| `incom_camera_changer.amxx` | Камера при подключении | `amx_incom_camera_changer_*` |
| `incom_podbot.amxx` | Видимость PODBot в тёмных местах | `incom_podbot_dark_visibility 1` |
| `spectator_bot.amxx` | Боты-наблюдатели с рекламой | `configs/spectator_bot.ini` |
| `in_game_ads.amxx` | Баннеры на картах | `configs/in_game_ads/` |
| `random_models` (`amx_random_models_*`) | Случайные модели игроков | `configs/random_models.ini` |
| `custom_models.amxx` + `configs/custom_models.ini` | Персональные модели (IP/SteamID/флаг) | — |

В [game.cfg](../cstrike/game.cfg) параметр `mp_nadedrops 2` включает выпадение всех обычных гранат после смерти игрока.

Гранаты лежат на земле 15 секунд. Срок задаёт `amx_incom_weapons_delete_grenade_time` в [plugin-incom_weapons_delete.cfg](../cstrike/addons/amxmodx/configs/plugins/plugin-incom_weapons_delete.cfg).

На картах `de_*` и `cs_*` TeamDM стартует выключенным, на остальных включается
автоматически. Во время карты режим можно переключить через
`amx_incom_respawn_enable 1` или `amx_incom_respawn_enable 0`. Защита после возрождения снимается при выстреле, взмахе ножом или броске гранаты.

При включении TeamDM плагин добавляет флаг `f` к `mp_round_infinite`.
Раунд продолжается после гибели последнего игрока команды, и игрок может
возродиться в том же раунде. При выключении TeamDM плагин возвращает
предыдущее значение, если действует установленное им значение.

Задержка возрождения после смерти в TeamDM задаётся через
`amx_incom_respawn_time`. По умолчанию она составляет 2 секунды.

В TeamDM деньги игрока показывают текущую серию. За убийство живым
игроком соперника-человека начисляется $1, при смерти счётчик сбрасывается
до $0. Стандартные начисления отключаются на время TeamDM.

### Автоматическая смена сторон

На картах `de_*` и `cs_*` игроки T и CT меняются сторонами перед началом
следующего раунда. Счёт переносится вместе с командами. Наблюдатели
остаются в наблюдении. Отсчёт начинается заново после перезапуска матча.

| Cvar | По умолчанию | Назначение |
|---|---:|---|
| `amx_incom_side_swap_rounds` | 5 | Число завершённых раундов между сменами сторон. 0 отключает автосмену |

Настройки находятся в [plugin-incom_side_swap.cfg](../cstrike/addons/amxmodx/configs/plugins/plugin-incom_side_swap.cfg).

### Выбор режима TeamDM

На картах с автоматическим TeamDM игроки в T и CT голосуют один раз за карту.
После набора минимума участников начинается отсчёт. На `de_*` и `cs_*`
опрос отсутствует. До выбора режима идёт обычная игра TeamDM без цели.

Перед первым этапом экран темнеет и начинается пятисекундный отсчёт на HUD
с голосом от 5 до 1. Движение и стрельба блокируются уже на отсчёте.
Первый этап выбирает захват флага, гонку вооружений или обычную игру.
При выборе флага отдельным голосованием устанавливается цель в 10, 15, 20
или 30 доставок. Последний этап выбирает стрельбу только в голову или без
ограничений. Ножи, гранаты и подарки наносят обычный урон при любом выборе.

В меню отображаются доли поданных голосов. После выбора меню остаётся
видимым с отключёнными кнопками. Во время опроса экран чёрный, движение,
стрельба и использование предметов заблокированы. После последнего этапа
или отмены меню закрывается, а затемнение снимается. Этап
завершается по таймеру или когда проголосовали все участники. При равенстве
вариант выбирается случайно из лидирующих. Без голосов используются обычная
игра, цель в 10 флагов и свободная стрельба. После опроса сервер выполняет
`sv_restart 1`. При пересечении с голосованием MapManager приоритет у выбора карты.

Настройки хранятся в [plugin-incom_teamdm_shooting.cfg](../cstrike/addons/amxmodx/configs/plugins/plugin-incom_teamdm_shooting.cfg).

| Cvar | По умолчанию | Назначение |
|---|---:|---|
| `amx_incom_teamdm_vote_time` | 10 | Длительность одного этапа в секундах |
| `amx_incom_teamdm_vote_min_players` | 4 | Минимум реальных игроков в T и CT |
| `amx_incom_teamdm_vote_first_delay` | 30 | Задержка после набора минимума в секундах. Сбрасывается, если игроков стало меньше |

Захват флага и гонка вооружений могут завершить карту раньше обычного.
Победа блокирует движение и стрельбу и показывает MOTD с итогом. Через
семь секунд сервер переключается на выбранную карту или запускает
штатное голосование MapManager. При обычном истечении времени карты
работает штатное расписание MapManager.

### Случайное здоровье

Событие длится 60 секунд по настройке сервера `amx_incom_random_health_max_duration`.

В [plugin-incom_random_health.cfg](../cstrike/addons/amxmodx/configs/plugins/plugin-incom_random_health.cfg)
команда `amx_incom_random_health_block_map "35hp"` исключает карты, в названии
которых есть `35hp`. Каждое дополнительное исключение задаётся отдельной
командой. Регистр букв не важен.

### Оружие славы

Настройки хранятся в [plugin-incom_weapon_glory.cfg](../cstrike/addons/amxmodx/configs/plugins/plugin-incom_weapon_glory.cfg).

| Cvar | По умолчанию | Назначение |
|---|---|---|
| `amx_incom_weapon_glory_enable` | 1 | Включает событие в TeamDM |
| `amx_incom_weapon_glory_interval` | 120 | Интервал проверки в секундах. 0 отключает событие |
| `amx_incom_weapon_glory_chance` | 5 | Шанс запуска при проверке в процентах |
| `amx_incom_weapon_glory_duration` | 60 | Длительность события в секундах |
| `amx_incom_weapon_glory_weapons` | P90, M249, M3, Scout, FAMAS, UMP45 | Классы огнестрельного оружия через пробел |
| `amx_incom_weapon_glory_block_map` | `35hp`, `awp`, `usp`, `deagle` | Отдельная строка на каждую подстроку названия карты, где событие пропускается |

Один случайный ствол сразу заменяет основное и дополнительное оружие у
всех живых игроков. Возрождающиеся игроки получают то же оружие. При выдаче
в запасе 210 патронов. Нож, броня, гранаты и предметы целей остаются.
Покупка и подбор другого огнестрельного оружия, оружейные награды за серии
и меню `/weapons` приостановлены до завершения события. После окончания
TeamDM сразу выдаёт живым игрокам выбранные ими комплекты.

### Глушители

`weaponstate_remember.amxx` запоминает положение глушителей M4A1 и USP
отдельно для каждого оружия по SteamID или ValveID. Выбор сохраняется в nVault
`weaponstate_remember` и применяется при получении оружия после переподключения,
смены карты или перезапуска сервера. Режимы стрельбы Glock и FAMAS запоминаются
в пределах текущего подключения.

## Чат и звук

| Плагин | Назначение | Конфиг |
|---|---|---|
| `chatmanager.amxx` + `chatmanager_addon.amxx` | Чат, префиксы (`configs/chatmanager_prefixes.ini`, blacklist, whitelist), `/rus`, `/eng` | — |
| `incom_music.amxx` | Музыка в конце раунда, каталоги и музыкальная волна | `configs/incom_music.ini` и `configs/plugins/plugin-incom_music.cfg` |
| `incom_tts.amxx` | Озвучка чата через VoiceTranscoder | [Настройки incom_tts](./incom-tts.md) |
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


### Музыкальные каталоги и волна

В `configs/incom_music.ini` каждая секция `[catalog:Название]` создаёт пункт
в `/music`. Внутри идут строки `"Название песни" = "incom/файл.mp3"`.
Порядок секций определяет номера каталогов. Новые файлы загружаются клиентами
при подключении после смены карты. Пункт «Открыть каталог музыки» в
`/anew` открывает те же каталоги. Очки ANEW списываются при подтверждении
конкретной песни в `/music`.

В секции `[greeting]` ключ `track` задаёт приветственную песню. Пустой путь
выключает её. В секции `[roundend]` указываются треки для случайного
воспроизведения в конце раунда.

В секции `[wave]` можно настроить название (`name`), каталог по имени или
номеру (`catalog = "#2"`), путь к анонсу и его длительность
(`announcement`, `announcement_seconds`). Можно указать несколько строк
`announcement`, перед каждой волной случайно выбирается одна запись. При двух или более
записях две соседние волны используют разные анонсы. В новогоднем наборе
десять реплик с новой женской озвучкой и разными тихими музыкальными подложками.
При пустом списке анонс пропускается.
`tracks` задаёт число песен в волне (от 1 до 32). В конфиге сервера установлено 6 песен. Если строка отсутствует, плагин выбирает 10.
Новое значение применяется к следующей волне после смены карты.
`clip_seconds` задаёт длительность фрагмента (18 секунд по умолчанию).
В секции `[wave_clips]` можно
связать исходную песню с отдельно подготовленной нарезкой.

| Cvar | По умолчанию | Назначение |
|---|---:|---|
| `amx_incom_music_catalog_price` | 10 | Цена заказа через `/music` в очках ANEW |
| `amx_incom_music_wave_minutes` | 20 | Интервал волн в минутах, 0 отключает волну |

Волна начинается по таймеру и прерывает текущую музыку. После голосового
анонса случайно выбранные треки звучат подряд без повторов.
Новогодний каталог содержит 20 композиций, доступных для отдельного заказа.
Нарезки плавно набирают громкость за 0,8 секунды и затихают за последние
1,6 секунды. Волна запускается, когда в каталоге есть столько песен, сколько задано в `tracks`, или больше. Пока идёт волна, новые
заказы через `/music` и `/anew` закрыты. nVault хранит время запуска, последний
анонс и прогресс текущей волны между картами. Смена карты прерывает текущий
фрагмент, затем волна продолжает со следующего. Заказы открываются после
расчётного окончания последнего фрагмента. Личный переключатель музыки
сохраняется по SteamID.
