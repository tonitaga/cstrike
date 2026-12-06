#if defined _incom_boost_included
    #endinput
#endif
#define _incom_boost_included

#pragma reqlib incom_boost

// True while the player owns an active currency boost.
native bool:incom_boost_active(id);

// Returns the reward with the boost already applied (unchanged when the boost
// is inactive). The boost percentage stays private to incom_boost.
native incom_boost_increase_reward(id, reward);
