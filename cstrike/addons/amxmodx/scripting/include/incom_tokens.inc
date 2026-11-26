#if defined _incom_tokens_included
    #endinput
#endif
#define _incom_tokens_included

// Palette's balance, unopened drops and ownership share a single wallet record.
native incom_tokens_balance(const key[]);
native incom_tokens_limit();
native incom_tokens_palette_load(const key[], queue[], length, &owned);
native bool:incom_tokens_palette_commit(const key[], delta, const queue[], owned);
