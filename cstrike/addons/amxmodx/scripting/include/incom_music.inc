#if defined _incom_music_included
    #endinput
#endif
#define _incom_music_included

// Includes the DJ intro, all tracks, and an active wave awaiting its next track.
native bool:incom_music_wave_active();
native incom_music_play_event(const sound[]);
native incom_music_stop_event();

enum _:IncomSound
{
    INCOM_SOUND_MUSIC,
    INCOM_SOUND_TTS,
    INCOM_SOUND_STREAK,
    INCOM_SOUND_MUSIC_HUD,
    INCOM_SOUND_COUNT
};

native bool:incom_sound_enabled(id, option);
