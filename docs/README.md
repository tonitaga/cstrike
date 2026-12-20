# Документация сервера INCOMSYSTEM

Навигация по всей документации. Актуальная версия сервера — см. [`CHANGELOG.md`](../CHANGELOG.md).

## Настройка и запуск

| Документ | О чём |
|---|---|
| [server-setup.md](./server-setup.md) | Запуск сервера, FastDL/HFS, админы (`users.ini`), TTS, `server.cfg`, включение/выключение плагинов |
| [hltv.md](./hltv.md) | Запуск HLTV и подключение зрителей через CS 1.6 |
| [plugins.md](./plugins.md) | Все кастомные плагины: назначение, cvars, файлы конфигурации |
| [aes.md](./aes.md) | AES (опыт/уровни/бонусы): настройка, уровни, бонусы `/anew`, редактор опыта |
| [announcer.md](./announcer.md) | Строчки информатора матча: нумерация озвучки, порядок проигрывания |

## Игровые системы

| Документ | О чём |
|---|---|
| [cases-skins.md](./cases-skins.md) | Кейсы, скины, апгрейд: цены, шансы, схемы выпадения, MOTD-страницы |
| [currency-admin.md](./currency-admin.md) | Снежинки и жетоны: команда `amx_currency`, программный API, лимиты |
| [player-commands.md](./player-commands.md) | Все игровые команды чата (`/menu`, `/case`, `/skins`…) и админ-команды |
| [map-manager.md](./map-manager.md) | MapManager: голосования, RTV, номинации, планировщик, списки карт |

## Справочники по инструментам

Скрипты сборки контента лежат в `tools/` (см. `AGENTS.md`):
`build_newyear_skins.py`, `build_heritage_skins.py`, `build_palette_skins.py`,
`build_newyear_player_knives.py`, `render_newyear_case_cards.py`,
`preview_newyear_skins.py`, `start_fastdl.ps1`.

## Концепт-материалы

Папка `newyear-concepts/` — референсы редкостей, сториборд кейса, скетчи карточек скинов.
