#if defined _incom_currency_admin_included
    #endinput
#endif
#define _incom_currency_admin_included

enum _:IncomCurrencyAdjustment
{
    CURRENCY_ADD,
    CURRENCY_TAKE,
    CURRENCY_SET
};

// Operates on a persisted STEAM_/VALVE_ wallet key; works for offline accounts.
native bool:incom_newyear_snowflakes_admin_adjust(const key[], mode, amount, &old_balance, &new_balance);
native bool:incom_tokens_admin_adjust(const key[], mode, amount, &old_balance, &new_balance);
