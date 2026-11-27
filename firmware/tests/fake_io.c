/* fake_io.c */
#include "fake_io.h"

#include <string.h>

static uint16_t inhibit(const fake_io_t *f, uint16_t code)
{
    if (((f->inputs & CIO_IN_LIM_NEG) != 0u) && (code < CIO_DAC_ZERO)) {
        return CIO_DAC_ZERO;
    }
    if (((f->inputs & CIO_IN_LIM_POS) != 0u) && (code > CIO_DAC_ZERO)) {
        return CIO_DAC_ZERO;
    }
    return code;
}

int fake_io_amp_out(const fake_io_t *f)
{
    return ((f->ctrl & CIO_CTRL_AMP_EN) != 0u) && ((f->sticky & CIO_ST_WDOG_TRIP) == 0u);
}

static uint32_t status(const fake_io_t *f)
{
    uint32_t s = f->sticky;
    if (((f->inputs & CIO_IN_LIM_NEG) != 0u) && (f->dac_req < CIO_DAC_ZERO)) {
        s |= CIO_ST_INH_NEG;
    }
    if (((f->inputs & CIO_IN_LIM_POS) != 0u) && (f->dac_req > CIO_DAC_ZERO)) {
        s |= CIO_ST_INH_POS;
    }
    if (fake_io_amp_out(f) != 0) {
        s |= CIO_ST_AMP_EN;
    }
    return s;
}

/* reads are not const: hardware registers may change on read */
// cppcheck-suppress constParameterCallback
static uint32_t rd(void *ctx, uint32_t off)
{
    const fake_io_t *f = (const fake_io_t *)ctx;
    switch (off) {
    case CIO_ID:       return f->id;
    case CIO_CTRL:     return f->ctrl;
    case CIO_STATUS:   return status(f);
    case CIO_INPUTS:   return f->inputs;
    case CIO_ENC0:     return (uint32_t)f->snap0;
    case CIO_ENC1:     return (uint32_t)f->snap1;
    case CIO_SNAP_IN:  return f->snap_in;
    case CIO_DAC:      return f->dac_req;
    case CIO_DAC_SENT: return f->dac_sent;
    default:           return 0u;
    }
}

static void wr(void *ctx, uint32_t off, uint32_t v)
{
    fake_io_t *f = (fake_io_t *)ctx;
    switch (off) {
    case CIO_CTRL:
        f->ctrl = v & CIO_CTRL_AMP_EN;
        if ((v & CIO_CTRL_SNAP) != 0u) {
            f->snap0   = f->enc0;
            f->snap1   = f->enc1;
            f->snap_in = f->inputs;
            f->snaps++;
        }
        if ((v & CIO_CTRL_ENC_CLR) != 0u) {
            f->enc0 = 0;
            f->enc1 = 0;
        }
        break;
    case CIO_STATUS:
        f->sticky &= ~(v & CIO_ST_W1C);
        break;
    case CIO_DAC:
        f->dac_req = (uint16_t)(v & 0xFFFFu);
        f->dac_writes++;
        f->dac_sent = ((f->sticky & CIO_ST_WDOG_TRIP) != 0u) ? CIO_DAC_ZERO : inhibit(f, f->dac_req);
        break;
    case CIO_WDOG:
        if (v == CIO_WDOG_KICK) {
            f->wdog_ticks = 0u;
            f->kicks++;
        } else if ((v == CIO_WDOG_CLEAR) && ((f->ctrl & CIO_CTRL_AMP_EN) == 0u)) {
            f->sticky &= ~CIO_ST_WDOG_TRIP;
            f->wdog_ticks = 0u;
        } else {
            /* any other value is ignored */
        }
        break;
    default:
        break;
    }
}

void fake_io_init(fake_io_t *f, cio_bus_t *bus)
{
    memset(f, 0, sizeof(*f));
    f->id         = CIO_ID_VALUE;
    f->dac_req    = CIO_DAC_ZERO;
    f->dac_sent   = CIO_DAC_ZERO;
    f->wdog_limit = 4u;
    f->inputs     = CIO_IN_AMP_READY;
    bus->read32  = rd;
    bus->write32 = wr;
    bus->ctx     = f;
}

/* one control period: watchdog runs only while the enable is requested and
 * trips wdog_limit periods after the last kick (crane_io.vhd: 4 x 5 ms);
 * a code that is no longer allowed is replaced by zero, as the FPGA does */
void fake_io_tick(fake_io_t *f)
{
    if ((f->ctrl & CIO_CTRL_AMP_EN) == 0u) {
        f->wdog_ticks = 0u;
    } else if ((f->sticky & CIO_ST_WDOG_TRIP) == 0u) {
        f->wdog_ticks++;
        if (f->wdog_ticks >= f->wdog_limit) {
            f->sticky |= CIO_ST_WDOG_TRIP;
        }
    } else {
        /* tripped: stays until the clear key */
    }
    if (((f->sticky & CIO_ST_WDOG_TRIP) != 0u) || (inhibit(f, f->dac_sent) != f->dac_sent)) {
        f->dac_sent = CIO_DAC_ZERO;
    }
}
