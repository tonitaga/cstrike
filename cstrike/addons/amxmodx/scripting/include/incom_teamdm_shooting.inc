#if defined _incom_teamdm_shooting_included
    #endinput
#endif
#define _incom_teamdm_shooting_included

enum _:TeamDmMode
{
    TEAMDM_MODE_PENDING,
    TEAMDM_MODE_PLAIN,
    TEAMDM_MODE_FLAG,
    TEAMDM_MODE_ARMS,
    TEAMDM_MODE_POINTS
};

native bool:incom_teamdm_shooting_vote_active();
native incom_teamdm_match_mode();
native incom_teamdm_flag_goal();
native incom_teamdm_points_goal();
native incom_teamdm_points_win(team, terrorists, counterTerrorists);
native incom_teamdm_flag_win(team, terrorists, counterTerrorists);
