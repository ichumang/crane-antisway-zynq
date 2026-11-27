/* proto_shim.h - flat C interface to the line protocol (proto.c) for the
 * host-side tests (python/crane/proto_c.py). Host build only. */
#ifndef PROTO_SHIM_H
#define PROTO_SHIM_H

#include <stdint.h>

/* returns parse_t; cmd and arg as proto_parse sets them */
int32_t  ps_parse(const char *line, int32_t *cmd, int32_t *arg);
uint32_t ps_reply_line(int32_t cmd, int32_t reply, char *buf, uint32_t cap);
uint32_t ps_parse_error_line(int32_t result, char *buf, uint32_t cap);
/* f: seq, state, faults, x_um, v_um_s, a_mdeg, w_mdeg_s, f_mn, xr_um */
uint32_t ps_telemetry_line(const int32_t f[9], char *buf, uint32_t cap);
uint32_t ps_checksum(const char *body, uint32_t len);
/* Q16.16 -> integer units, as the firmware converts telemetry */
int32_t  ps_um(int32_t q16);
int32_t  ps_mdeg(int32_t q16);
int32_t  ps_milli(int32_t q16);

#endif /* PROTO_SHIM_H */
