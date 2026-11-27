/* test_proto.c - line protocol. */
#include <string.h>

#include "check.h"
#include "proto.h"

void test_proto(void)
{
    proto_cmd_t c;
    char buf[PROTO_LINE_MAX];
    telem_t t = { 7u, 5u, 0x24u, -300000, 400000, -1500, 2500, -2750, -299990 };
    size_t n;

    /* checksum: XOR of the body ("HOME" = 0x48^0x4F^0x4D^0x45 = 0x0F) */
    CHECK("SWR-15", proto_checksum("HOME", 4u) == 0x0Fu);
    CHECK("SWR-15", (proto_parse("$HOME*0F", &c) == PARSE_OK) && (c.cmd == CMD_HOME));
    CHECK("SWR-15", proto_parse("$HOME*0E", &c) == PARSE_CHECKSUM);
    CHECK("SWR-15", proto_parse("HOME*0F", &c) == PARSE_FORMAT);
    CHECK("SWR-15", proto_parse("$HOME", &c) == PARSE_FORMAT);
    CHECK("SWR-15", proto_parse("$HOME*0F\r\n", &c) == PARSE_OK);

    /* commands with arguments: build valid lines with the right checksum */
    {
        static const char *const k_ok[] = {
            "MOVE,-250", "MOVE,420", "MODE,LQR", "MODE,PID", "SHAPER,ON", "SHAPER,OFF",
            "ENABLE", "DISABLE", "STOP", "RESET"
        };
        static const cmd_id_t k_id[] = {
            CMD_MOVE, CMD_MOVE, CMD_MODE_LQR, CMD_MODE_PID, CMD_SHAPER_ON, CMD_SHAPER_OFF,
            CMD_ENABLE, CMD_DISABLE, CMD_STOP, CMD_RESET
        };
        static const char *const k_bad[] = { "MOVE", "MOVE,abc", "MOVE,2000", "MODE,XYZ", "HOME,1", "JUMP" };
        static const parse_t k_bad_res[] = { PARSE_ARG, PARSE_ARG, PARSE_ARG, PARSE_UNKNOWN, PARSE_ARG, PARSE_UNKNOWN };
        unsigned i;
        int all = 1;
        for (i = 0u; i < 10u; i++) {
            char line[40];
            const uint8_t cs = proto_checksum(k_ok[i], strlen(k_ok[i]));
            (void)snprintf(line, sizeof(line), "$%s*%02X", k_ok[i], (unsigned)cs);
            all &= (proto_parse(line, &c) == PARSE_OK) && (c.cmd == k_id[i]);
            if (i == 0u) {
                all &= (c.arg == -16384);     /* -250 mm = -0.25 m */
            }
        }
        CHECK("SWR-15", all == 1);
        all = 1;
        for (i = 0u; i < 6u; i++) {
            char line[40];
            const uint8_t cs = proto_checksum(k_bad[i], strlen(k_bad[i]));
            (void)snprintf(line, sizeof(line), "$%s*%02X", k_bad[i], (unsigned)cs);
            all &= (proto_parse(line, &c) == k_bad_res[i]);
        }
        CHECK("SWR-15", all == 1);
    }

    /* replies and telemetry carry valid checksums */
    n = proto_reply(buf, sizeof(buf), CMD_MOVE, REPLY_RANGE);
    CHECK("SWR-15", (n > 0u) && (strncmp(buf, "$NAK,MOVE,RANGE*", 16) == 0));
    n = proto_reply(buf, sizeof(buf), CMD_HOME, REPLY_OK);
    CHECK("SWR-15", (n > 0u) && (strcmp(buf, "$ACK,HOME*6A\r\n") == 0));
    n = proto_telemetry(buf, sizeof(buf), &t);
    CHECK("SWR-15", (n > 0u) && (strcmp(buf, "$TEL,7,5,24,-300000,400000,-1500,2500,-2750,-299990*73\r\n") == 0));

    /* unit conversions */
    CHECK("SWR-15", proto_um(65536) == 1000000);
    CHECK("SWR-15", proto_mdeg(-65536) == -57296);
    CHECK("SWR-15", proto_milli(-655360) == -10000);
}
