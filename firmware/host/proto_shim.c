/* proto_shim.c */
#include "proto_shim.h"

#include "proto.h"

int32_t ps_parse(const char *line, int32_t *cmd, int32_t *arg)
{
    proto_cmd_t c = { CMD_NONE, 0 };
    const parse_t r = proto_parse(line, &c);
    *cmd = (int32_t)c.cmd;
    *arg = c.arg;
    return (int32_t)r;
}

uint32_t ps_reply_line(int32_t cmd, int32_t reply, char *buf, uint32_t cap)
{
    return (uint32_t)proto_reply(buf, (size_t)cap, (cmd_id_t)cmd, (reply_t)reply);
}

uint32_t ps_parse_error_line(int32_t result, char *buf, uint32_t cap)
{
    return (uint32_t)proto_parse_error(buf, (size_t)cap, (parse_t)result);
}

uint32_t ps_telemetry_line(const int32_t f[9], char *buf, uint32_t cap)
{
    telem_t t;
    t.seq      = (uint32_t)f[0];
    t.state    = (uint32_t)f[1];
    t.faults   = (uint32_t)f[2];
    t.x_um     = f[3];
    t.v_um_s   = f[4];
    t.a_mdeg   = f[5];
    t.w_mdeg_s = f[6];
    t.f_mn     = f[7];
    t.xr_um    = f[8];
    return (uint32_t)proto_telemetry(buf, (size_t)cap, &t);
}

uint32_t ps_checksum(const char *body, uint32_t len)
{
    return (uint32_t)proto_checksum(body, (size_t)len);
}

int32_t ps_um(int32_t q16)
{
    return proto_um(q16);
}

int32_t ps_mdeg(int32_t q16)
{
    return proto_mdeg(q16);
}

int32_t ps_milli(int32_t q16)
{
    return proto_milli(q16);
}
