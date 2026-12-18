#if defined _incom_spawn_points_included
    #endinput
#endif
#define _incom_spawn_points_included

// Custom "Мясорубка" spawn points saved for the current map.
native incom_spawn_count();
// Copies one spawn point (feet origin) into the output vector.
native incom_spawn_get(index, Float:origin[3]);
