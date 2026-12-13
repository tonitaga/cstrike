#if defined _incom_boost_included
    #endinput
#endif
#define _incom_boost_included

#pragma reqlib incom_boost

// True while the player owns an active currency boost.
native bool:incom_boost_active(id);

// Applies the AES prestige bonus and any active currency subscription to earned rewards.
native incom_boost_increase_reward(id, reward);
