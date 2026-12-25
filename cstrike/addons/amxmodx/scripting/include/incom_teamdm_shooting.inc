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
    TEAMDM_MODE_POINTS,
    TEAMDM_MODE_MEAT,
    TEAMDM_MODE_RETAKE,
    TEAMDM_MODE_BOMBARDMENT,
    TEAMDM_MODE_LAST_BULLET
};

native bool:incom_teamdm_shooting_vote_active();
native incom_teamdm_match_mode();
// The de_* ballot delegates the Meat setup and match to TeamDM.
native bool:incom_teamdm_de_meat_available();
native bool:incom_teamdm_de_meat_start_vote(mode = TEAMDM_MODE_MEAT);
native bool:incom_teamdm_de_meat_busy();
const Float:INCOM_MODE_HUD_Y = 0.84;
const Float:INCOM_MODE_HINT_Y = 0.75;
// True while every player is a valid target: «Мясорубка» or an FFA arms race.
native bool:incom_teamdm_ffa_mode();
// True until the ammo vote picks «Обычные» on awp maps: AWP shots explode.
native bool:incom_teamdm_explosive_ammo();
// True while the match announcer series is playing; sounds should wait for it.
native bool:incom_announcer_busy();
native incom_teamdm_flag_goal();
const TEAMDM_POINT_PRECISION = 100;

native incom_teamdm_record_objective(id);
native incom_teamdm_record_points(id, units);
// Victims are encoded as player-slot bits, including the owner on a self-kill.
native incom_teamdm_record_mine_blast(owner, victims);
native incom_teamdm_points_goal();
native incom_teamdm_objective_score(terrorists, counterTerrorists);
native incom_teamdm_points_win(team, terrorists, counterTerrorists);
native incom_teamdm_flag_win(team, terrorists, counterTerrorists);
