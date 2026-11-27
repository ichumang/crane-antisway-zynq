/* crane_types.h - operating states, commands, replies and fault bits.
 *
 * Shared by the supervisor, the line protocol and the host tool
 * (python/crane/api.py reads the names and bits from this file).
 */
#ifndef CRANE_TYPES_H
#define CRANE_TYPES_H

typedef enum {
    ST_DISABLED = 0,
    ST_IDLE,
    ST_HOME_SEEK,
    ST_HOME_BACKOFF,
    ST_HOME_CENTER,
    ST_READY,
    ST_MOVING,
    ST_STOPPING,
    ST_FAULT,
    ST_COUNT
} sup_state_t;

typedef enum {
    CMD_NONE = 0,
    CMD_ENABLE,
    CMD_DISABLE,
    CMD_HOME,
    CMD_MOVE,          /* arg: target in Q16.16 m */
    CMD_STOP,
    CMD_RESET,
    CMD_MODE_LQR,
    CMD_MODE_PID,
    CMD_SHAPER_ON,
    CMD_SHAPER_OFF
} cmd_id_t;

typedef enum {
    REPLY_OK = 0,
    REPLY_STATE,       /* not allowed in this state      */
    REPLY_RANGE,       /* target outside the soft limits */
    REPLY_INTERLOCK,   /* amplifier not ready, overtravel switch or fault active */
    REPLY_UNKNOWN
} reply_t;

#define FLT_OVERTRAVEL   (1u << 0)
#define FLT_SOFTLIMIT    (1u << 1)
#define FLT_FOLLOWING    (1u << 2)
#define FLT_SWAY         (1u << 3)
#define FLT_ENCODER      (1u << 4)
#define FLT_WATCHDOG     (1u << 5)
#define FLT_AMP          (1u << 6)
#define FLT_HOME_TIMEOUT (1u << 7)
#define FLT_DAC          (1u << 8)
#define FLT_OVERSPEED    (1u << 9)

#endif /* CRANE_TYPES_H */
