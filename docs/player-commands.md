# Все команды сервера

## Команды игроков (чат)

### Меню и навигация

| Команда | Что делает |
|---|---|
| `/menu` | Главное меню. Первые пункты — «Кейсы», «Скины» и «Статистика» |
| `/case` | Кейсы: покупка, открытие (в т.ч. «все (быстро)» — 5 рулеток разом), апгрейд, конвертация валют, содержимое |
| `/skins` | Инвентарь, экипировка, быстрая продажа, передача, настройки автопродажи и обмен валют |
| `/skins-inventory` | Инвентарь: просмотр, продажа, передача скинов |
| `/quests` | Задания события |
| `/menu-stats` → `/stats-case` | Общая статистика кейсов и валют, история выпадений и её настройки |
| `/menu-streaks` | Рекорды серий убийств на карте и сервере. Путь через «Статистику» |
| `/menu-music` | Песни, личные настройки и остановка текущей музыки |
| `/menu-shop` | Магазин ANEW, Молотов, баланс снежинок и подписки |
| `/menu-subs` → `/damage*`, `/boost*` | Подписки: «+УРОН» и «УСИЛИТЕЛЬ ВАЛЮТЫ» |
| `/menu-more` | «Ещё» открывает карты и режим, оружие TeamDM, танцы и версию сервера |
| `/killflash` | Включить личную вспышку за убийство соперника, выбрать цвет или яркость с предпросмотром |
| `/menu-dances` → `/dance`, `/dance-max` | Танцы |
| `/menu-maps` → `/mode`, `/maps`, `/rtv`, `timeleft` | Карты |
| `/weapons` | Выбор оружия в TeamDM. Комплект сохраняется между картами и переподключениями. Во время «Оружия славы» меню временно закрыто |
| `/music` | Каталоги песен и личный переключатель музыки. Заказ за 10 ANEW по умолчанию, для администратора бесплатно |
| `/anew` → «Открыть каталог музыки» | Переход в `/music`. Оплата при подтверждении песни |
| `/stop_music` | Остановить текущую музыку |
| `/version` | Версия сервера |

### Валюта

| Команда | Что делает |
|---|---|
| `/snowflakes` | Баланс снежинок |
| `/tokens` | Баланс жетонов |
| `/convert` | Конвертация валют: жетоны ↔ снежинки (курс в меню; см. [cases-skins.md](./cases-skins.md)) |

### Скины по оружию (если включены)

`/skins-menu`, `/skins-ak47`, `/skins-awp`, `/skins-deagle`, `/skins-glock`,
`/skins-usp`, `/skins-knife`, `/skins-m4a1`.

### Развлечения и сервис

| Команда | Что делает |
|---|---|
| `/rs` | Обнулить свой счёт |
| `/dance*` | Танцы |
| `/damage`, `/damageinfo`, `/damagetrial` | Подписка «+УРОН»: статус, условия, пробные 3 дня |
| `/damagemap`, `/damageweek` | Купить «+УРОН» за AES очки: до конца карты (200), на неделю (1500) |
| `/boost`, `/boostinfo`, `/boosttrial` | Подписка «УСИЛИТЕЛЬ ВАЛЮТЫ» (+25%): статус, условия, пробные 3 дня |
| `/boostmap`, `/boostweek` | Купить усилитель за AES очки: до конца карты (200), на неделю (1500) |
| `/xpboost`, `/xpboosttrial` | Статус VIP-ускорителя опыта (+50%) и разовый пробный период на три дня |
| `/xpboostmap`, `/xpboostweek` | Купить VIP-ускоритель опыта до конца карты (200 ANEW) или на неделю (1500 ANEW) |
| `/anew` | Меню бонусов AES |
| `/buy_molotov` | Купить «Молотов» |
| `/rest-menu` | Меню запрета оружия (если включён) |
| `/msounds`, `/switch`, `/report`, `/score`, `/me`, `/hp` | Статистика/звуки |
| `/rus`, `/eng` | Переключение языка чата |
| `timeleft`, `thetime`, `nextmap`, `currentmap`, `ff` | Информация о карте |
| `rtv`, `/rtv`, `nominate <карта>`, `maps` | Досрочная смена карты и номинации — см. [map-manager.md](./map-manager.md) |
| `/mode`, `/box`, `/change` | Управление режимом карты |

### Статистика

`/rank`, `/top15`, `/rankstats`, `/stats`, `/statsme`, `/topstreak`,
`/mapstreak`, `/stats-case`.

## Админ-команды (консоль/чат)

### Валюта и подарки

| Команда | Флаг | Что делает |
|---|---|---|
| `amx_currency <snowflakes\|tokens> <имя\|SteamID> <add\|take\|set> <N>` | `ADMIN_CVAR` | Начислить/списать/установить баланс (см. [currency-admin.md](./currency-admin.md)) |
| `amx_gift_add` | `ADMIN_CFG` | Добавить точку появления подарков |
| `amx_gift_remove` | `ADMIN_CFG` | Удалить ближайшую точку подарков |
| `amx_gift_wave` | `ADMIN_CFG` | Вызвать волну подарков |

### Карты и сервер

| Команда | Флаг | Что делает |
|---|---|---|
| `amx_map <карта>` | `ADMIN_MAP` | Сменить карту |
| `amx_extendmap <мин>` | `ADMIN_MAP` | Продлить текущую карту |
| `mapm_start_vote` / `mapm_stop_vote` | `ADMIN_MAP` | Запустить/остановить голосование |
| `amx_cvar <имя> <значение>` | `ADMIN_CVAR` | Изменить cvar |
| `amx_reloadadmins` | `ADMIN_CFG` | Перечитать `users.ini` |
| `amx_cfg <файл>` | `ADMIN_CFG` | Выполнить конфиг из `configs/` |
| `amx_pause` | `ADMIN_CVAR` | Пауза сервера |
| `amx_on` / `amx_off` | `ADMIN_CFG` | Вкл/выкл плагины по списку pausecfg |

### Игроки

| Команда | Флаг | Что делает |
|---|---|---|
| `amx_kick <цель> [причина]` | `ADMIN_KICK` | Кик |
| `amx_ban` / `amx_banip` / `amx_addban` / `amx_unban` | `ADMIN_BAN` | Баны |
| `amx_slay <цель>` / `amx_slap <цель> [урон]` | `ADMIN_SLAY` | Убить/шлёпнуть |
| `amx_nick <цель> <ник>` | `ADMIN_SLAY` | Сменить ник |
| `amx_who` | `ADMIN_ADMIN` | Список игроков с правами |
| `amx_last` | `ADMIN_BAN` | Последние отключившиеся |
| `amx_say`, `amx_psay`, `amx_tsay`, `amx_csay`, `amx_chat` | `ADMIN_CHAT` | Сообщения |
| `amx_votemap`, `amx_votekick`, `amx_voteban`, `amx_vote`, `amx_cancelvote` | `ADMIN_VOTE` | Голосования |
| `amx_kickmenu`, `amx_banmenu`, `amx_slapmenu`, `amx_teammenu` | меню | Быстрые меню |
| `amxmodmenu` | админ | Главное админ-меню |
| `aes_exp_menu_set <цель> <опыт>`, `aes_exp_menu_level <цель> <уровень>` | `ADMIN_CVAR` | Правка опыта/уровня AES |
| `cm_set_prefix …` | `ADMIN_RCON` | Префикс чата (ChatManager) |
| `weapon_maxclip …` | `ADMIN_CFG` | Лимит патронов |

### Подарки и мины (новый год)

Мины-подарки: удержание `E` у подобранного подарка — установка мины
(перезарядка `incom_newyear_gifts_mine_cooldown`). Подарки появляются на точках
`configs/incom_gift_points/<карта>.ini`; управление — `amx_gift_add` /
`amx_gift_remove` / `amx_gift_wave`.
