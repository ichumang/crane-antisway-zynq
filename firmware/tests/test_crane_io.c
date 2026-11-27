/* test_crane_io.c - FPGA driver against the register model of crane_io.vhd. */
#include "check.h"
#include "crane_io.h"
#include "fake_io.h"

void test_crane_io(void)
{
    fake_io_t f;
    cio_bus_t bus;
    cio_t io;
    cio_snapshot_t s;
    int i;

    /* start-up: wrong image refused, right one leaves enable off and zero force */
    fake_io_init(&f, &bus);
    f.id = 0x12345678u;
    CHECK("SWR-19", cio_init(&io, &bus) != 0);
    // cppcheck-suppress redundantAssignment ; f.id is read through the bus callback
    f.id = CIO_ID_VALUE;
    f.dac_sent = 0x1234u;
    CHECK("SWR-19", cio_init(&io, &bus) == 0);
    CHECK("SWR-19", (f.dac_sent == CIO_DAC_ZERO) && (fake_io_amp_out(&f) == 0));
    CHECK("SWR-19", cio_init(&io, NULL) != 0);

    /* snapshot: counters and inputs latched together; later changes do not
     * leak into the values of this tick */
    f.enc0 = 123456;
    f.enc1 = -789;
    f.inputs = CIO_IN_AMP_READY | CIO_IN_REF_SW;
    cio_snapshot(&io, &s);
    f.enc0 = 0;
    f.inputs = 0u;
    CHECK("SWR-01", (s.enc0 == 123456) && (s.enc1 == -789) && (f.snaps == 1u));
    CHECK("SWR-01", s.inputs == (CIO_IN_AMP_READY | CIO_IN_REF_SW));
    CHECK("SWR-01", (f.snap0 == 123456) && (f.snap_in == (CIO_IN_AMP_READY | CIO_IN_REF_SW)));

    /* the snapshot write keeps the enable request */
    cio_amp_enable(&io, 1);
    cio_snapshot(&io, &s);
    CHECK("SWR-01", fake_io_amp_out(&f) == 1);

    /* watchdog: kicks keep the drive enabled, no kick trips it, the clear
     * needs the enable off (cio_clear_faults does that first) */
    for (i = 0; i < 20; i++) {
        cio_kick(&io);
        fake_io_tick(&f);
    }
    CHECK("SWR-04", (fake_io_amp_out(&f) == 1) && (f.kicks == 20u));
    cio_dac(&io, 0xC000u);
    for (i = 0; i < 4; i++) {
        fake_io_tick(&f);
    }
    CHECK("SWR-04", (fake_io_amp_out(&f) == 0) && ((f.sticky & CIO_ST_WDOG_TRIP) != 0u));
    CHECK("SWR-04", f.dac_sent == CIO_DAC_ZERO);
    cio_dac(&io, 0xC000u);
    CHECK("SWR-04", f.dac_sent == CIO_DAC_ZERO);        /* blocked while tripped */
    f.sticky |= CIO_ST_ENC0_ERR | CIO_ST_DAC_OVERRUN;
    cio_clear_faults(&io);
    CHECK("SWR-04", f.sticky == 0u);
    CHECK("SWR-04", (io.ctrl_shadow == 0u) && (fake_io_amp_out(&f) == 0));

    /* overtravel inhibit: force towards an active switch becomes zero,
     * also for a code that is already on the DAC */
    cio_dac(&io, 0x1000u);
    CHECK("SWR-05", f.dac_sent == 0x1000u);
    f.inputs = CIO_IN_AMP_READY | CIO_IN_LIM_NEG;
    fake_io_tick(&f);
    CHECK("SWR-05", f.dac_sent == CIO_DAC_ZERO);
    cio_dac(&io, 0x2000u);
    CHECK("SWR-05", f.dac_sent == CIO_DAC_ZERO);
    cio_dac(&io, 0xA000u);
    CHECK("SWR-05", f.dac_sent == 0xA000u);              /* away from the switch */
    f.inputs = CIO_IN_AMP_READY | CIO_IN_LIM_POS;
    fake_io_tick(&f);
    CHECK("SWR-05", f.dac_sent == CIO_DAC_ZERO);
}
