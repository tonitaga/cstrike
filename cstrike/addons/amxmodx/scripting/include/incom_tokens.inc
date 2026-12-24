#if defined _incom_tokens_included
    #endinput
#endif
#define _incom_tokens_included

enum
{
    TOKEN_CASE_PALETTE,
    TOKEN_CASE_HERITAGE,
    TOKEN_CASE_COUNT
};

#define TOKEN_CASE_SLOTS 32
#define TOKEN_CASE_SKIN_LIMIT 999999
#define CASE_STOCK_MAX 1000

// Token balance, unopened drops and ownership share a single wallet record.
native incom_tokens_balance(const key[]);
native incom_tokens_limit();
// Credits a connected player's wallet and returns the amount added.
native incom_tokens_credit(id, amount);
native incom_tokens_palette_load(const key[], queue[], length, &owned);
native bool:incom_tokens_palette_commit(const key[], delta, const queue[], owned);
native incom_tokens_case_load(const key[], type, queue[], length, &owned);
native bool:incom_tokens_case_commit(const key[], type, delta, const queue[], owned);


// Counts are indexed by the existing case reward slot.
native incom_tokens_case_load_counts(const key[], type, queue[], length, counts[TOKEN_CASE_SLOTS]);
native bool:incom_tokens_case_commit_counts(const key[], type, delta, const queue[], const counts[TOKEN_CASE_SLOTS]);
native bool:incom_tokens_case_transfer_skin(const sourceKey[], const targetKey[], type, slot);
