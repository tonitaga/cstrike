#include <amxmodx>
#include <amxmisc>
#include <incom_currency_admin>

#define PLUGIN "INCOM Currency Admin"
#define VERSION "1.0"
#define AUTHOR "INCOMSYSTEM"
#define MAX_CURRENCY_AMOUNT 2000000000

enum _:CurrencyType
{
    CURRENCY_SNOWFLAKES,
    CURRENCY_TOKENS
};

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    register_concmd("amx_currency", "CommandCurrency", ADMIN_CVAR,
                    "<snowflakes|tokens> <name|SteamID> <add|take|set> <amount>");
}

public CommandCurrency(id, level, cid)
{
    if (!cmd_access(id, level, cid, 5))
        return PLUGIN_HANDLED;

    new currencyArg[20], targetArg[64], operationArg[16], amountArg[24];
    read_argv(1, currencyArg, charsmax(currencyArg));
    read_argv(2, targetArg, charsmax(targetArg));
    read_argv(3, operationArg, charsmax(operationArg));
    read_argv(4, amountArg, charsmax(amountArg));

    new currency = ParseCurrency(currencyArg);
    new mode = ParseMode(operationArg);
    new amount;
    if (currency < 0 || mode < 0 || !ParseAmount(amountArg, amount)
        || (mode != CURRENCY_SET && amount == 0))
    {
        PrintUsage(id);
        return PLUGIN_HANDLED;
    }

    new target, key[40];
    if (!ResolveTarget(id, targetArg, target, key, charsmax(key)))
        return PLUGIN_HANDLED;

    new oldBalance, newBalance, bool:success;
    if (currency == CURRENCY_SNOWFLAKES)
        success = incom_newyear_snowflakes_admin_adjust(key, mode, amount, oldBalance, newBalance);
    else
        success = incom_tokens_admin_adjust(key, mode, amount, oldBalance, newBalance);

    if (!success)
    {
        console_print(id, "[Баланс] Не удалось изменить баланс. Проверьте, что плагины валют загружены.");
        return PLUGIN_HANDLED;
    }

    new currencyName[24], action[24], targetName[MAX_NAME_LENGTH];
    copy(currencyName, charsmax(currencyName), currency == CURRENCY_SNOWFLAKES ? "снежинок" : "жетонов");
    switch (mode)
    {
        case CURRENCY_ADD: copy(action, charsmax(action), "начислил");
        case CURRENCY_TAKE: copy(action, charsmax(action), "списал");
        case CURRENCY_SET: copy(action, charsmax(action), "установил баланс");
    }

    if (target)
        get_user_name(target, targetName, charsmax(targetName));
    else
        copy(targetName, charsmax(targetName), key);

    new adminName[MAX_NAME_LENGTH], adminAuth[40];
    if (id)
    {
        get_user_name(id, adminName, charsmax(adminName));
        get_user_authid(id, adminAuth, charsmax(adminAuth));
    }
    else
    {
        copy(adminName, charsmax(adminName), "Server console");
        copy(adminAuth, charsmax(adminAuth), "Console");
    }

    console_print(id, "[Баланс] %s: %d -> %d %s для %s (%s).",
                  currencyName, oldBalance, newBalance, currencyName, targetName, key);
    log_amx("^"%s<%d><%s><>^" %s %s %d for ^"%s<%d><%s><>^" (%d -> %d)",
            adminName, id ? get_user_userid(id) : 0, adminAuth,
            action, currencyName, mode == CURRENCY_SET ? newBalance : amount,
            targetName, target ? get_user_userid(target) : 0, key, oldBalance, newBalance);

    if (target)
        client_print_color(target, print_team_default,
                           "^4[Баланс]^1 Администратор ^3%s^1 %s ^4%d^1 %s. Баланс: ^3%d^1.",
                           adminName, action, mode == CURRENCY_SET ? newBalance : amount,
                           currencyName, newBalance);
    return PLUGIN_HANDLED;
}

bool:ResolveTarget(admin, const targetArg[], &target, key[], keyLength)
{
    target = 0;
    if (IsAuthKey(targetArg))
    {
        new online = find_player("c", targetArg);
        if (online)
        {
            new userId = get_user_userid(online), reference[16];
            formatex(reference, charsmax(reference), "#%d", userId);
            target = cmd_target(admin, reference, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF);
            if (!target)
                return false;
            get_user_authid(target, key, keyLength);
            return IsAuthKey(key);
        }

        copy(key, keyLength, targetArg);
        return true;
    }

    target = cmd_target(admin, targetArg, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF);
    if (!target)
        return false;
    get_user_authid(target, key, keyLength);
    if (!IsAuthKey(key))
    {
        console_print(admin, "[Баланс] У игрока ещё нет подтверждённого SteamID/VALVE ID.");
        return false;
    }
    return true;
}

ParseCurrency(const value[])
{
    if (equali(value, "snowflakes") || equali(value, "snowflake"))
        return CURRENCY_SNOWFLAKES;
    if (equali(value, "tokens") || equali(value, "token"))
        return CURRENCY_TOKENS;
    return -1;
}

ParseMode(const value[])
{
    if (equali(value, "add") || equali(value, "give"))
        return CURRENCY_ADD;
    if (equali(value, "take") || equali(value, "subtract") || equali(value, "sub"))
        return CURRENCY_TAKE;
    if (equali(value, "set"))
        return CURRENCY_SET;
    return -1;
}

bool:ParseAmount(const value[], &amount)
{
    if (!value[0])
        return false;

    amount = 0;
    for (new i; value[i]; i++)
    {
        if (value[i] < '0' || value[i] > '9')
            return false;
        new digit = value[i] - '0';
        if (amount > (MAX_CURRENCY_AMOUNT - digit) / 10)
            return false;
        amount = amount * 10 + digit;
    }
    return true;
}

bool:IsAuthKey(const key[])
{
    if (!((equali(key, "STEAM_", 6) || equali(key, "VALVE_", 6)) && !equali(key, "STEAM_ID_PENDING")))
        return false;

    new colons;
    for (new i = 6; key[i]; i++)
    {
        if (key[i] == ':')
            colons++;
        else if (key[i] < '0' || key[i] > '9')
            return false;
    }
    return colons == 2;
}

PrintUsage(id)
{
    console_print(id, "Использование: amx_currency <snowflakes|tokens> <имя|SteamID> <add|take|set> <количество>");
    console_print(id, "Примеры: amx_currency snowflakes Tonitaga add 1200");
    console_print(id, "         amx_currency tokens STEAM_1:0:123456 set 5000");
}
