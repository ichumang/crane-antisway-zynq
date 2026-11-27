/* proto.h - UART line protocol (NMEA 0183 style).
 *
 *   $<BODY>*<XX>\r\n     XX = XOR of all BODY characters, two hex digits
 *
 * Commands:  ENABLE, DISABLE, HOME, MOVE,<mm>, STOP, RESET,
 *            MODE,LQR | MODE,PID, SHAPER,ON | SHAPER,OFF
 * Replies:   $ACK,<CMD>*XX   $NAK,<CMD>,<REASON>*XX
 * Telemetry: $TEL,<seq>,<state>,<faults hex>,<x um>,<v um/s>,<angle mdeg>,
 *                 <angular speed mdeg/s>,<force mN>,<reference um>*XX
 * All numbers are integers: no floating-point formatting on the target.
 */
#ifndef PROTO_H
#define PROTO_H

#include <stddef.h>
#include <stdint.h>

#include "crane_types.h"
#include "fx.h"

#define PROTO_LINE_MAX 96u

typedef enum {
    PARSE_OK = 0,
    PARSE_FORMAT,
    PARSE_CHECKSUM,
    PARSE_UNKNOWN,
    PARSE_ARG
} parse_t;

typedef struct {
    cmd_id_t cmd;
    fx_t     arg;
} proto_cmd_t;

typedef struct {
    uint32_t seq;
    uint32_t state;
    uint32_t faults;
    int32_t  x_um;
    int32_t  v_um_s;
    int32_t  a_mdeg;
    int32_t  w_mdeg_s;
    int32_t  f_mn;
    int32_t  xr_um;
} telem_t;

uint8_t proto_checksum(const char *body, size_t len);
parse_t proto_parse(const char *line, proto_cmd_t *out);
size_t proto_reply(char *buf, size_t cap, cmd_id_t cmd, reply_t r);
size_t proto_parse_error(char *buf, size_t cap, parse_t e);
size_t proto_telemetry(char *buf, size_t cap, const telem_t *t);
const char *proto_cmd_name(cmd_id_t cmd);

/* Q16.16 -> integer engineering units */
int32_t proto_um(fx_t m);
int32_t proto_mdeg(fx_t rad);
int32_t proto_milli(fx_t v);

#endif /* PROTO_H */
