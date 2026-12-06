#ifndef VZS_SHARED_H
#define VZS_SHARED_H

#define VZS_DOMAIN              @"com.miron302.vizscreen"
#define VZS_PREFS_NOTIFY        "com.miron302.vizscreen/prefs"
#define VZS_FRAME_NOTIFY        "com.miron302.vizscreen.frame"
#define VZS_ENABLED_NOTIFY      "com.miron302.vizscreen.enabled"
#define VZS_BAND_NOTIFY_FMT     "com.miron302.vizscreen.bands.%d"
#define VZS_N_BANDS             64   /* analyser always produces 64 log-spaced bands */
#define VZS_N_TOKENS            8    /* 8 bands (bytes) per uint64 notify state      */
#define VZS_DEFAULT_COLOR_HEX   @"#FF375F"

#endif
