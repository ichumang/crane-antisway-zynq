/* crane_io.h - access to the crane_io FPGA peripheral (hw/rtl/crane_io.vhd).
 *
 * Register map (byte offsets, 32-bit registers):
 *   0x00 ID         RO  0x43524E31
 *   0x04 CTRL       RW  [0] AMP_EN request (level)  [1] SNAP (W1)  [2] ENC_CLR (W1,
 *                       bring-up only; the firmware works with counter differences)
 *   0x08 STATUS     RO / W1C
 *                       [0] DAC_BUSY       [1] WDOG_TRIP (cleared with the clear key)
 *                       [2] ENC0_ERR  W1C  [3] ENC1_ERR  W1C
 *                       [4] INHIBIT_NEG    [5] INHIBIT_POS   (live)
 *                       [6] AMP_EN output  [7] DAC_OVERRUN W1C
 *   0x0C INPUTS     RO  debounced: [0] REF_SW [1] LIM_NEG [2] LIM_POS [3] AMP_READY
 *   0x10 ENC0       RO  trolley counter at the last SNAP
 *   0x14 ENC1       RO  pendulum counter at the last SNAP
 *   0x18 SNAP_IN    RO  INPUTS at the last SNAP
 *   0x1C DAC        RW  [15:0] code, a write starts a frame
 *   0x20 DAC_SENT   RO  code actually sent (after limit inhibit / watchdog)
 *   0x24 WDOG       WO  0x5A5A5A5A kick, 0xC1EA0000 clear trip (only with AMP_EN = 0)
 */
#ifndef CRANE_IO_H
#define CRANE_IO_H

#include <stdint.h>

#define CIO_ID        0x00u
#define CIO_CTRL      0x04u
#define CIO_STATUS    0x08u
#define CIO_INPUTS    0x0Cu
#define CIO_ENC0      0x10u
#define CIO_ENC1      0x14u
#define CIO_SNAP_IN   0x18u
#define CIO_DAC       0x1Cu
#define CIO_DAC_SENT  0x20u
#define CIO_WDOG      0x24u

#define CIO_ID_VALUE  0x43524E31u

#define CIO_CTRL_AMP_EN   (1u << 0)
#define CIO_CTRL_SNAP     (1u << 1)
#define CIO_CTRL_ENC_CLR  (1u << 2)

#define CIO_ST_DAC_BUSY    (1u << 0)
#define CIO_ST_WDOG_TRIP   (1u << 1)
#define CIO_ST_ENC0_ERR    (1u << 2)
#define CIO_ST_ENC1_ERR    (1u << 3)
#define CIO_ST_INH_NEG     (1u << 4)
#define CIO_ST_INH_POS     (1u << 5)
#define CIO_ST_AMP_EN      (1u << 6)
#define CIO_ST_DAC_OVERRUN (1u << 7)
#define CIO_ST_W1C         (CIO_ST_ENC0_ERR | CIO_ST_ENC1_ERR | CIO_ST_DAC_OVERRUN)

#define CIO_IN_REF_SW     (1u << 0)
#define CIO_IN_LIM_NEG    (1u << 1)
#define CIO_IN_LIM_POS    (1u << 2)
#define CIO_IN_AMP_READY  (1u << 3)

#define CIO_WDOG_KICK     0x5A5A5A5Au
#define CIO_WDOG_CLEAR    0xC1EA0000u

#define CIO_DAC_ZERO      0x8000u

typedef struct {
    uint32_t (*read32)(void *ctx, uint32_t offset);
    void (*write32)(void *ctx, uint32_t offset, uint32_t value);
    void *ctx;
} cio_bus_t;

typedef struct {
    int32_t  enc0;
    int32_t  enc1;
    uint32_t inputs;
    uint32_t status;
} cio_snapshot_t;

typedef struct {
    const cio_bus_t *bus;
    uint32_t ctrl_shadow;
} cio_t;

int  cio_init(cio_t *io, const cio_bus_t *bus);     /* 0 = OK, -1 = wrong ID */
void cio_snapshot(cio_t *io, cio_snapshot_t *s);
void cio_dac(const cio_t *io, uint16_t code);
void cio_amp_enable(cio_t *io, int on);
void cio_kick(const cio_t *io);
void cio_clear_faults(cio_t *io);                 /* W1C flags, watchdog trip */

#endif /* CRANE_IO_H */
