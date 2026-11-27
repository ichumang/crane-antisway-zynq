/* crane_io.c */
#include "crane_io.h"

#include <stddef.h>

int cio_init(cio_t *io, const cio_bus_t *bus)
{
    if ((io == NULL) || (bus == NULL) || (bus->read32 == NULL) || (bus->write32 == NULL)) {
        return -1;
    }
    io->bus = bus;
    io->ctrl_shadow = 0u;
    if (bus->read32(bus->ctx, CIO_ID) != CIO_ID_VALUE) {
        return -1;
    }
    bus->write32(bus->ctx, CIO_CTRL, 0u);
    bus->write32(bus->ctx, CIO_DAC, CIO_DAC_ZERO);
    return 0;
}

void cio_snapshot(cio_t *io, cio_snapshot_t *s)
{
    const cio_bus_t *b = io->bus;

    /* latch both counters and the inputs in the same clock cycle */
    b->write32(b->ctx, CIO_CTRL, io->ctrl_shadow | CIO_CTRL_SNAP);
    s->enc0   = (int32_t)b->read32(b->ctx, CIO_ENC0);
    s->enc1   = (int32_t)b->read32(b->ctx, CIO_ENC1);
    s->inputs = b->read32(b->ctx, CIO_SNAP_IN);
    s->status = b->read32(b->ctx, CIO_STATUS);
}

void cio_dac(const cio_t *io, uint16_t code)
{
    io->bus->write32(io->bus->ctx, CIO_DAC, (uint32_t)code);
}

void cio_amp_enable(cio_t *io, int on)
{
    io->ctrl_shadow = (on != 0) ? CIO_CTRL_AMP_EN : 0u;
    io->bus->write32(io->bus->ctx, CIO_CTRL, io->ctrl_shadow);
}

void cio_kick(const cio_t *io)
{
    io->bus->write32(io->bus->ctx, CIO_WDOG, CIO_WDOG_KICK);
}

void cio_clear_faults(cio_t *io)
{
    /* the watchdog trip can only be cleared with the amplifier disabled */
    cio_amp_enable(io, 0);
    io->bus->write32(io->bus->ctx, CIO_STATUS, CIO_ST_W1C);
    io->bus->write32(io->bus->ctx, CIO_WDOG, CIO_WDOG_CLEAR);
}
