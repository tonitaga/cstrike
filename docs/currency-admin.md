# Управление валютой сервера (amx_currency)

Документация административной команды и программного API для начисления,
списания и установки баланса снежинок и жетонов.

Плагин: `incom_currency_admin.amxx` (`INCOM Currency Admin 1.0`).
Исходники: `cstrike/addons/amxmodx/scripting/incom_currency_admin.sma`,
API: `scripting/include/incom_currency_admin.inc`.

---

## Валюты

| Валюта | Аргумент | Как начисляется игрокам | Хранилище | Лимит |
|---|---|---|---|---|
| Снежинки | `snowflakes` (алиас `snowflake`) | подарки, убийства, задания, дубликаты кейсов, апгрейд | nvault `incom_newyear_gifts` | 999 999 |
| Жетоны | `tokens` (алиас `token`) | убийства, «Палитра»/«Наследие», апгрейд | nvault `incom_tokens` | cvar `incom_tokens_balance_limit`, 0 = 2 000 000 000 |

---

## Команда amx_currency

```
amx_currency <snowflakes|tokens> <имя|SteamID> <add|take|set> <количество>
```

- **Доступ:** флаг `ADMIN_CVAR` (буква `g` в `users.ini`). Работает и из консоли сервера.
- **Количество:** только цифры, максимум 2 000 000 000.
  - `add`/`take` с `0` — ошибка использования (ничего не делает);
  - `set 0` разрешён — обнуляет баланс.

### Операции

| Операция | Алиасы | Действие |
|---|---|---|
| `add` | `give` | Начислить `количество` к текущему балансу |
| `take` | `subtract`, `sub` | Списать `количество`, ниже нуля не уходит |
| `set` | — | Установить баланс ровно в `количество` |

### Цель

1. **Имя онлайн-игрока** — цель ищется через `cmd_target`, учитывается иммунитет
   (`CMDTARGET_OBEY_IMMUNITY`), можно указывать себя.
2. **Полный SteamID/VALVE ID** (`STEAM_1:0:123456`, `VALVE_5:0:987`) — работает
   **в том числе для офлайн-аккаунтов**: баланс начисляется в постоянное
   хранилище и игрок увидит его при следующем входе.

> Команда принимает только подтверждённые ключи `STEAM_…`/`VALVE_…`
> (`STEAM_ID_PENDING` отклоняется).

### Что происходит после успешной команды

- В консоль администратора: `[Баланс] снежинок: 120 -> 1420 снежинок для <игрок> (<ключ>).`
- В логи AMXX пишется запись со старым и новым балансом.
- Если цель онлайн — игрок получает сообщение в чат:
  `Администратор <ник> начислил N снежинок. Баланс: M.`

### Примеры

```bat
amx_currency snowflakes Tonitaga add 1200        :: +1200 снежинок игроку Tonitaga
amx_currency tokens STEAM_1:0:123456 set 5000    :: жетоны офлайн-аккаунту: ровно 5000
amx_currency snowflakes Vova take 300            :: списать 300 снежинок
amx_currency tokens STEAM_1:0:123456 set 0       :: обнулить жетоны
```

### Проверка баланса (игроками)

- `/snowflakes` — снежинки
- `/tokens` — жетоны

---

## Лимиты при начислении

Начисления аккуратно обрезаются по лимитам — баланс не может стать отрицательным
или превысить потолок:

| Валюта | add | take | set |
|---|---|---|---|
| Снежинки | кап по 999 999 | `max(0, старый − N)` | `min(N, 999 999)` |
| Жетоны | если дошли до лимита — без изменений | `max(0, старый − N)` | `min(N, лимит)` |

Ручные начисления администратором работают **даже при выключенном новогоднем
событии** (`incom_newyear_gifts_enabled 0`) — отключается только автоматическое
начисление.

---

## Программный API (для других плагинов)

`#include <incom_currency_admin>`

```pawn
// Ключ — подтверждённый STEAM_/VALVE_ ключ (можно офлайн-аккаунт).
// mode: CURRENCY_ADD / CURRENCY_TAKE / CURRENCY_SET.
// Возвращает false, если плагины валют не загружены; old/new — балансы до/после.
native bool:incom_newyear_snowflakes_admin_adjust(const key[], mode, amount, &old_balance, &new_balance);
native bool:incom_tokens_admin_adjust(const key[], mode, amount, &old_balance, &new_balance);
```

Начисление живому игроку (с учётом лимитов и внутренней статистики):

```pawn
// из incom_newyear_gifts.inc — возвращает фактически начисленную сумму (0 при капе/выключенном событии)
native incom_newyear_snowflakes_credit(id, amount);
// из incom_tokens.inc
native incom_tokens_credit(id, amount);
// прочее: incom_tokens_balance(key), incom_tokens_limit(),
// incom_newyear_snowflakes_admin_adjust для прямого доступа по ключу.
```

---

## Хранение

| Данные | Файл nvault | Ключ |
|---|---|---|
| Снежинки + инвентарь + купленные кейсы | `incom_newyear_gifts` | SteamID игрока |
| Жетоны + владение «Палитра»/«Наследие» | `incom_tokens` | SteamID игрока |
| Экипировка скинов | `incom_newyear_gifts` | `equip:<SteamID>` |

Данные переживают смену карты и перезапуск сервера.
