# Настройка и запуск сервера

## Быстрый старт

1. Клонировать репозиторий (или скачать архив с GitHub: `tonitaga/incomsystem_cstrike`).
2. Запустить `run_server.bat` из корня — он:
   - поднимает FastDL (HFS) и настраивает `sv_downloadurl` в `cstrike/hfs/runtime-fastdl.cfg`;
   - запускает помощник озвучки чата Node.js;
   - запускает HLDS на `GAME_PORT=27015` (UDP) и [HLTV](./hltv.md) на `HLTV_PORT=27020` (UDP). Оба порта и `SERVER_IP` указаны в начале `run_server.bat`;
   - при падении HLDS перезапускает его автоматически.
3. Проверка без запуска: `run_server.bat --check` — проверяет FastDL и настройки TTS.

Подключение игроков: `connect incomsystem-dev-zone.ru`.

## Правильное выключение сервера

- **Корректно:** команда `quit` в консоли HLDS (или через RCON `rcon quit`) —
  плагины успевают сбросить nvault-хранилища на диск (`plugin_end`).
- **Некорректно:** закрытие окна HLDS крестиком или `Ctrl+C` в его терминале —
  процесс может завершиться до сброса буферов.
- Покупка и открытие кейса сохраняют баланс, очередь и скины вместе до
  подтверждения покупки или показа награды.
- Как страховка плагины валют (`incom_newyear_gifts`, `incom_tokens`,
  `incom_boost`, `incom_newyear_tree`, `incom_case_stats`) раз в 2.5 минуты
  сами компактируют свои nvault-хранилища (close+open), поэтому при резком
  закрытии теряется максимум пара минут данных, а не вся сессия.

## FastDL (HFS)

- HTTP-сервер HFS раздаёт папку `cstrike/` целиком.
- Порт задаётся в `cstrike/hfs/config.yaml` (`port:`).
- Внешний адрес: `cstrike/hfs/hfs.cfg`, строка `sv_downloadurl "https://fastdl.example.com/cstrike/"`.
  Если пусто — `tools/start_fastdl.ps1` сам подставит LAN/локальный IPv4.
- Ссылка попадает в `cstrike/hfs/runtime-fastdl.cfg` при каждом успешном старте.
- `tools/start_fastdl.ps1` также проверяет наличие обязательных файлов кейса
  (`motd/newyear/index.html`, `catalog.js`, `upgrade.js` и др.).

## Ключевые конфиги

| Файл | О чём |
|---|---|
| `cstrike/server.cfg` | Основные настройки HLDS (hostname, rcon, Rates) |
| `cstrike/addons/amxmodx/configs/amxx.cfg` | Настройки AMX Mod X: доступ по умолчанию, приветствия, логи |
| `cstrike/addons/amxmodx/configs/modules.ini` | Подключаемые модули AMXX |
| `cstrike/addons/amxmodx/configs/plugins.ini` | Список загружаемых плагинов (строка с `;` = выключен) |
| `cstrike/addons/amxmodx/configs/plugins-aes.ini` | Плагины AES |
| `cstrike/addons/amxmodx/configs/plugins-map_manager.ini` | Плагины MapManager |
| `cstrike/addons/amxmodx/configs/plugins/plugin-csstatsx_sql.cfg` | Статистика CSStatsX SQL. Значение `csstats_sql_autoclear_day "0"` отключает ежемесячный сброс |
| `cstrike/mapcycle.txt`, `configs/maps.ini`, `nightmaps.ini` | Ротация карт |
| `cstrike/reunion.cfg`, `cstrike/revoice.cfg` | Non-Steam авторизация и голосовой чат |
| `cstrike/userconfig.cfg` | Клиентские бинды (например `bind "n" "say /skins-menu"`) |

## Администраторы (users.ini)

`cstrike/addons/amxmodx/configs/users.ini`:

```
"SteamID" "" "abcde…" "ce"   ; по SteamID
"IP"     "" "abcde…"  "de"   ; по IP
"Ник"    "пароль" "abcde…" "a" ; по нику + паролю (setinfo _pw "пароль")
```

Формат: `"<идентификатор>" "<пароль>" "<флаги доступа>" "<тип подключения>"`.
Типы: `c` — SteamID, `d` — IP, `a` — ник+пароль, `k` — тег имени (`#`), `*` — любой.

После правки: `amx_reloadadmins`.

## Включение/выключение плагинов

Правка `configs/plugins.ini` (закомментировать строку `;`) — применяется при
перезапуске сервера. Оперативно — консольная команда `amx_pausecfg`
(см. `amx_pausecfgmenu`), `amx_on` / `amx_off`.

Примеры уже настроенных связок:
- `healthnade_aes_layer.amxx`, `molotov_aes_layer.amxx` — мосты AES для покупки
  «Хилки» и «Молотова» через бонусы `/anew`.
- `santa_hats.amxx` — новогодние шапки (модели `models/santa_hats/`).

## TTS (озвучка чата)

Запуск, команда `/voice` и диагностика описаны в [документации incom_tts](./incom-tts.md).

## Частые операции

| Задача | Как |
|---|---|
| Смена карты немедленно | `amx_map <карта>` |
| Запустить голосование за карту | `mapm_start_vote` (ADMIN_MAP) |
| Продлить карту | `amx_extendmap <минуты>` |
| Перезагрузить админов | `amx_reloadadmins` |
| Посмотреть плагины/модули | `amx_plugins`, `amx_modules` |
| Изменить cvar на лету | `amx_cvar <имя> <значение>` |
| Включить Team DeathMatch-режим | `amx_incom_respawn_enable 1` (`0` — обычный) |
| Добавить точку появления подарков | `amx_gift_add` (стоя в нужном месте) |
| Убрать точку подарков | `amx_gift_remove` |
| Вызвать волну подарков | `amx_gift_wave` |
| Начислить валюту | `amx_currency <snowflakes|tokens> <имя|SteamID> <add|take|set> <N>` — см. [currency-admin.md](./currency-admin.md) |
