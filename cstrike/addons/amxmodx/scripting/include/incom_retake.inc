#if defined _incom_retake_included
    #endinput
#endif
#define _incom_retake_included

// True from the start of retake until its result or return to classic play.
native bool:incom_retake_active();
stock const RETAKE_ROUND_GOALS[] = {10, 15, 20};
