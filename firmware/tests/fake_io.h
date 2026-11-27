/* fake_io.h - register model of the crane_io FPGA peripheral for host tests
 * and the software-in-the-loop harness. Mirrors hw/rtl/crane_io.vhd:
 * snapshot latching, W1C flags, limit-switch inhibit of the DAC code,
 * watchdog (counted in control ticks here) that forces 0 V and disables
 * the amplifier until cleared with the amplifier off.
 */
#ifndef FAKE_IO_H
#define FAKE_IO_H

#include <stdint.h>

#include "crane_io.h"

typedef struct {
    int32_t  enc0;            /* live counters, set by the test */
    int32_t  enc1;
    uint32_t inputs;          /* live debounced inputs */
    int32_t  snap0;
    int32_t  snap1;
    uint32_t snap_in;
    uint32_t ctrl;            /* AMP_EN level */
    uint32_t sticky;          /* WDOG_TRIP, ENC0/1_ERR, DAC_OVERRUN */
    uint16_t dac_req;
    uint16_t dac_sent;
    uint32_t dac_writes;
    uint32_t kicks;
    uint32_t wdog_ticks;
    uint32_t wdog_limit;      /* ticks without kick before the trip */
    uint32_t id;
    uint32_t snaps;
} fake_io_t;

void fake_io_init(fake_io_t *f, cio_bus_t *bus);
void fake_io_tick(fake_io_t *f);              /* advance the watchdog by one tick */
int  fake_io_amp_out(const fake_io_t *f);     /* enable as seen by the drive */

#endif /* FAKE_IO_H */
