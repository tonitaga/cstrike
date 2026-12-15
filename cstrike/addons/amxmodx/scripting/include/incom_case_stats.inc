#if defined _incom_case_stats_included
    #endinput
#endif
#define _incom_case_stats_included

// Add lifetime account stats: cases, snowflakes, tokens, legendary drops, knife drops.
native incom_case_stats_add(id, cases, snowflakes, tokens, legendary, knives, bool:syncNow = false);
native incom_case_stats_record_openings(id, cases, snowflakes, tokens, legendary, knives,
    const skins[], const groups[], const credits[], bool:tokenCase);

// Read kept skin drops newest first for inventory migration.
native incom_case_stats_recent_skins(id, skins[], capacity);
