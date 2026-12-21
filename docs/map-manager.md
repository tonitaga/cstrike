# MapManager — управление картами

Плагины подключаются через `configs/plugins-map_manager.ini` (строка с `;` = аддон
выключен). Ядро — `map_manager_core.amxx`, остальное — аддоны.

## Включённые аддоны

| Аддон | Назначение |
|---|---|
| `map_manager_core.amxx` | Голосование за следующую карту |
| `map_manager_scheduler.amxx` | Когда запускать голосование (время/раунды/фраги) |
| `map_manager_rtv.amxx` | RockTheVote — досрочное голосование |
| `map_manager_nomination.amxx` | Номинация карт игроками |
| `map_manager_effects.amxx` | Эффекты при голосовании (затемнение, блок чата/голоса) |
| `map_manager_informer.amxx` | Информер: `timeleft`, `thetime`, `nextmap`, `currentmap` |
| `map_manager_sounds.amxx` | Звуки голосования |

## Выключенные аддоны (готовые `.amxx` в `plugins/`)

| Аддон | Что делает |
|---|---|
| `map_manager_adv_lists.amxx` | Списки карт по расписанию (`configs/maplists.ini`: «Day Maps» днём, «Night Maps» ночью + `nightmaps.ini`) |
| `map_manager_blocklist.amxx` | Блок последних сыгранных карт (`mapm_blocklist_ban_last_maps`) |
| `map_manager_online_sorter.amxx` | Фильтр карт по онлайну (поля min/max в списке карт) |
| `map_manager_priority.amxx` | Приоритеты карт в голосовании |
| `map_manager_online_checker.amxx` | Автоподбор карты под онлайн |
| `map_manager_gui.amxx` | Выбор карты мышью в GUI (+ `configs/mappacks.ini` со спрайтами) |

## ⚠️ Конфиг не подключён

`configs/map_manager.cfg` с настроенными значениями **не исполняется** — в
`server.cfg` и `amxx.cfg` нет `exec`. Сейчас работают дефолты из плагинов.
Чтобы применить настройки, добавь в `cstrike/server.cfg`:

```
exec addons/amxmodx/configs/map_manager.cfg
```

## Ключевые cvars (ядро)

| Cvar | Дефолт cfg / плагина | Описание |
|---|---|---|
| `mapm_prefix` | `^4[MapManager]` | Префикс сообщений (`!d !t !g` или `^1 ^3 ^4`) |
| `mapm_votelist_size` | 8 / 5 | Количество карт в голосовании |
| `mapm_show_result_type` | 1 / 1 | Показ результатов: 0 выкл, 1 меню, 2 HUD |
| `mapm_show_selects` | 0 | Показывать отдельные голоса в общем чате |
| `mapm_show_percent` | 1 | Проценты в меню: 0/1/2 |
| `mapm_random_nums` | 0 | Случайная нумерация пунктов меню |
| `mapm_prepare_time` | 5 | Секунд до начала голосования |
| `mapm_vote_time` | 10 | Длительность голосования |
| `mapm_vote_item_offset` | 0 | Сдвиг клавиш меню |
| `mapm_only_external_vote_items` | 0 | 1 = только карты из внешних списков |
| `mapm_early_finish_vote` | 1 | Досрочное завершение, если проголосовали все |

## Планировщик

| Cvar | cfg / плагин | Описание |
|---|---|---|
| `mapm_change_type` | 0 / 1 | 0 — сразу после голосования, 1 — в конце раунда, 2 — в конце карты |
| `mapm_timeleft_to_vote` | 1 / 2 | Голосование за N минут до конца карты |
| `mapm_rounds_to_vote` | 2 | …или за N раундов до конца |
| `mapm_frags_to_vote` | 5 | …или с N фрагов до конца |
| `mapm_last_round` | 0 | 1 = «последний раунд» после голосования |
| `mapm_second_vote` | 0 | Второй тур при отсутствии большинства (`…_second_vote_percent 50`) |
| `mapm_default_map` | de_dust2 | Куда уходить, если никто не проголосовал |
| `mapm_extended_time` / `…_rounds` / `…_map_max` | 15 / 3 / 3 | Продление карты |

## RTV (досрочное голосование)

`mapm_rtv_percent 60` — нужен % голосов; `mapm_rtv_players 5` — минимум игроков;
`mapm_rtv_delay 0` — задержка от начала карты; `mapm_rtv_allow_extend 0` —
вариант «продлить» в голосовании.

## Номинации

`mapm_nom_maps_in_vote 3` — максимум номинированных карт в голосовании,
`mapm_nom_maps_per_player 3` — на игрока, `mapm_nom_denominate_time 5` —
секунды на отмену своей номинации. Игроки: `nominate <карта>` в чате, список
доступных — `maps` / `/maps`.

## Списки карт

- `configs/maps.ini` — основной список. Формат: `<карта> [min] [max] [priority]`
  (min/max — для «Online Sorter», priority — для «Priority»).
- `configs/nightmaps.ini` — список для ночного времени (используется аддоном
  «Advanced lists» + `configs/maplists.ini`).

## Звуки и эффекты

`configs/map_manager_settings.ini`: секции `[nomination_maplist_commands]`
(`maps`, `/maps`), `[sound_vote_started]`, `[sound_vote_finished]`,
`[sounds_countdown]` (`1…10` = звук отсчёта). Эффекты: `mapm_black_screen 1`,
`mapm_block_chat 1`, `mapm_block_voice 1`, `mapm_freeze_in_vote 1`.

## Запуск голосования вручную

Чтобы сменить карту не дожидаясь времени/раундов:

1. Убедись, что сейчас нет активного голосования (`mapm_stop_vote`, если нужно
   отменить текущее).
2. Выполни в консоли сервера или админ-чате:

```
mapm_start_vote
```

Требуется флаг `ADMIN_MAP` (`d` в `users.ini`).

3. Дальше всё автоматически:
   - `mapm_prepare_time 5` — 5 секунд подготовки (игрокам показывается
     предупреждение + звук из `[sound_vote_started]`);
   - `mapm_vote_time 10` — голосование: игроки выбирают карту цифрами 1–8
     (`mapm_votelist_size`), в меню показываются проценты;
   - если проголосовали все — голосование завершается досрочно
     (`mapm_early_finish_vote 1`);
   - победитель меняется по `mapm_change_type`: `0` — сразу после голосования,
     `1` — в конце текущего раунда, `2` — в конце времени карты;
   - если голосов нет — сменится `mapm_default_map de_dust2`
     (`mapm_extend_map_if_no_votes 1` вместо этого продлит текущую карту).

Карта меняется только на карту из списка `configs/maps.ini` (или из номинаций
и внешних списков — см. разделы выше).

После завершения матча TeamDM вариант «Продлить карту» доступен по обычным
настройкам MapManager. При продлении начинается голосование за следующий матч
на той же карте. Продолжительность и лимит продлений задаются
`mapm_extended_time` и `mapm_extended_map_max`.

## Команды

| Команда | Кто | Что |
|---|---|---|
| `rtv` / `/rtv` | игроки | Голосовать за досрочную смену карты |
| `nominate <карта>` | игроки | Номинировать карту |
| `maps` / `/maps` | игроки | Список карт для номинации |
| `timeleft`, `thetime`, `nextmap`, `currentmap` | игроки | Информация о карте |
| `mapm_start_vote` | `ADMIN_MAP` | Запустить голосование сейчас |
| `mapm_stop_vote` | `ADMIN_MAP` | Отменить голосование |
