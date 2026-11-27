/* proto.c */
#include "proto.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *name;
    cmd_id_t    cmd;
    const char *arg;    /* fixed argument, or NULL */
} cmd_entry_t;

static const cmd_entry_t k_cmds[] = {
    { "ENABLE",  CMD_ENABLE,     NULL  },
    { "DISABLE", CMD_DISABLE,    NULL  },
    { "HOME",    CMD_HOME,       NULL  },
    { "MOVE",    CMD_MOVE,       NULL  },
    { "STOP",    CMD_STOP,       NULL  },
    { "RESET",   CMD_RESET,      NULL  },
    { "MODE",    CMD_MODE_LQR,   "LQR" },
    { "MODE",    CMD_MODE_PID,   "PID" },
    { "SHAPER",  CMD_SHAPER_ON,  "ON"  },
    { "SHAPER",  CMD_SHAPER_OFF, "OFF" },
};

#define N_CMDS (sizeof(k_cmds) / sizeof(k_cmds[0]))

static const char *const k_reply[] = { "OK", "STATE", "RANGE", "INTERLOCK", "UNKNOWN" };
static const char *const k_parse[] = { "OK", "FORMAT", "CHECKSUM", "UNKNOWN", "ARG" };

uint8_t proto_checksum(const char *body, size_t len)
{
    uint8_t c = 0u;
    size_t i;
    for (i = 0u; i < len; i++) {
        c = (uint8_t)(c ^ (uint8_t)body[i]);
    }
    return c;
}

static int hexval(char c)
{
    if ((c >= '0') && (c <= '9')) {
        return c - '0';
    }
    if ((c >= 'A') && (c <= 'F')) {
        return c - 'A' + 10;
    }
    return -1;
}

const char *proto_cmd_name(cmd_id_t cmd)
{
    size_t i;
    for (i = 0u; i < N_CMDS; i++) {
        if (k_cmds[i].cmd == cmd) {
            return k_cmds[i].name;
        }
    }
    return "?";
}

static int32_t scale_round(fx_t v, int64_t num, int64_t den)
{
    const int64_t p = (int64_t)v * num;
    const int64_t r = (p >= 0) ? ((p + (den / 2)) / den) : -(((-p) + (den / 2)) / den);
    return (r > INT32_MAX) ? INT32_MAX : ((r < INT32_MIN) ? INT32_MIN : (int32_t)r);
}

int32_t proto_um(fx_t m)
{
    return scale_round(m, 1000000, 65536);
}

int32_t proto_mdeg(fx_t rad)
{
    /* 180000 / pi = 57295.7795 mdeg per rad, used as 57295.780 (relative error 9e-9) */
    return scale_round(rad, 57295780, 65536LL * 1000LL);
}

int32_t proto_milli(fx_t v)
{
    return scale_round(v, 1000, 65536);
}

parse_t proto_parse(const char *line, proto_cmd_t *out)
{
    const char *star;
    const char *comma;
    size_t body_len;
    size_t name_len;
    char name[16];
    const char *arg = NULL;
    size_t i;
    int h;
    int l;

    if ((line == NULL) || (out == NULL) || (line[0] != '$')) {
        return PARSE_FORMAT;
    }
    star = strchr(line, '*');
    if ((star == NULL) || (strlen(star) < 3u)) {
        return PARSE_FORMAT;
    }
    body_len = (size_t)(star - (line + 1));
    if ((body_len == 0u) || (body_len >= PROTO_LINE_MAX)) {
        return PARSE_FORMAT;
    }
    h = hexval(star[1]);
    l = hexval(star[2]);
    if ((h < 0) || (l < 0) || ((star[3] != '\0') && (star[3] != '\r') && (star[3] != '\n'))) {
        return PARSE_FORMAT;
    }
    if (proto_checksum(line + 1, body_len) != (uint8_t)((h << 4) | l)) {
        return PARSE_CHECKSUM;
    }

    comma = memchr(line + 1, ',', body_len);
    name_len = (comma != NULL) ? (size_t)(comma - (line + 1)) : body_len;
    if ((name_len == 0u) || (name_len >= sizeof(name))) {
        return PARSE_UNKNOWN;
    }
    memcpy(name, line + 1, name_len);
    name[name_len] = '\0';
    if (comma != NULL) {
        arg = comma + 1;
    }

    for (i = 0u; i < N_CMDS; i++) {
        if (strcmp(k_cmds[i].name, name) != 0) {
            continue;
        }
        if (k_cmds[i].cmd == CMD_MOVE) {
            char tmp[16];
            char *end = NULL;
            long mm;
            size_t alen;
            if (arg == NULL) {
                return PARSE_ARG;
            }
            alen = (size_t)(star - arg);
            if ((alen == 0u) || (alen >= sizeof(tmp))) {
                return PARSE_ARG;
            }
            memcpy(tmp, arg, alen);
            tmp[alen] = '\0';
            mm = strtol(tmp, &end, 10);
            if ((end == NULL) || (*end != '\0') || (mm < -1000L) || (mm > 1000L)) {
                return PARSE_ARG;
            }
            out->cmd = CMD_MOVE;
            out->arg = (fx_t)(((int64_t)mm * 65536 + ((mm >= 0) ? 500 : -500)) / 1000);
            return PARSE_OK;
        }
        if (k_cmds[i].arg == NULL) {
            if (arg != NULL) {
                return PARSE_ARG;
            }
            out->cmd = k_cmds[i].cmd;
            out->arg = 0;
            return PARSE_OK;
        }
        if ((arg != NULL) && ((size_t)(star - arg) == strlen(k_cmds[i].arg)) &&
            (strncmp(arg, k_cmds[i].arg, strlen(k_cmds[i].arg)) == 0)) {
            out->cmd = k_cmds[i].cmd;
            out->arg = 0;
            return PARSE_OK;
        }
    }
    return PARSE_UNKNOWN;
}

static size_t finish(char *buf, size_t cap, int n)
{
    uint8_t c;
    int m;

    if ((n <= 0) || ((size_t)n + 5u >= cap)) {
        return 0u;
    }
    c = proto_checksum(buf + 1, (size_t)n - 1u);
    m = snprintf(buf + n, cap - (size_t)n, "*%02X\r\n", (unsigned)c);
    return (m == 5) ? ((size_t)n + 5u) : 0u;
}

size_t proto_reply(char *buf, size_t cap, cmd_id_t cmd, reply_t r)
{
    int n;
    if (r == REPLY_OK) {
        n = snprintf(buf, cap, "$ACK,%s", proto_cmd_name(cmd));
    } else {
        n = snprintf(buf, cap, "$NAK,%s,%s", proto_cmd_name(cmd), k_reply[(unsigned)r % 5u]);
    }
    return finish(buf, cap, n);
}

size_t proto_parse_error(char *buf, size_t cap, parse_t e)
{
    return finish(buf, cap, snprintf(buf, cap, "$NAK,LINE,%s", k_parse[(unsigned)e % 5u]));
}

size_t proto_telemetry(char *buf, size_t cap, const telem_t *t)
{
    const int n = snprintf(buf, cap, "$TEL,%lu,%lu,%lX,%ld,%ld,%ld,%ld,%ld,%ld",
                           (unsigned long)t->seq, (unsigned long)t->state, (unsigned long)t->faults,
                           (long)t->x_um, (long)t->v_um_s, (long)t->a_mdeg, (long)t->w_mdeg_s,
                           (long)t->f_mn, (long)t->xr_um);
    return finish(buf, cap, n);
}
