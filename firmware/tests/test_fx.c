/* test_fx.c - fixed-point primitives. */
#include "check.h"
#include "fx.h"

/* same values as CP_X_PER_COUNT_Q24 / CP_A_PER_COUNT_Q24 in the generated header */
#define K_X_PER_COUNT_Q24 21990233     /* 2^24 x 65536 / 50 000 */
#define K_A_PER_COUNT_Q24 690843530    /* 2^24 x 65536 x 2 pi / 10 000 */

void test_fx(void)
{
    /* rounding is symmetric around .5 steps and independent of sign handling */
    CHECK("SWR-08", fx_shr_round(3, 1) == 2);      /* 1.5 -> 2   */
    CHECK("SWR-08", fx_shr_round(-3, 1) == -1);    /* -1.5 -> -1 (half up) */
    CHECK("SWR-08", fx_shr_round(-5, 2) == -1);    /* -1.25 -> -1 */
    CHECK("SWR-08", fx_shr_round(-7, 2) == -2);    /* -1.75 -> -2 */

    /* saturation instead of wrap-around */
    CHECK("SWR-08", fx_add(FX_MAX, 1) == FX_MAX);
    CHECK("SWR-08", fx_sub(FX_MIN, 1) == FX_MIN);
    CHECK("SWR-08", fx_abs(FX_MIN) == FX_MAX);
    CHECK("SWR-08", fx_mul(FX_ONE * 30000, FX_ONE * 30000) == FX_MAX);

    /* products */
    CHECK("SWR-08", fx_mul(FX_ONE / 2, FX_ONE / 2) == FX_ONE / 4);
    CHECK("SWR-08", fx_mul(-FX_ONE * 3, FX_ONE / 2) == -(FX_ONE * 3) / 2);
    CHECK("SWR-08", fx_mul_q30(FX_ONE * 2, Q30_ONE / 4) == FX_ONE / 2);

    /* encoder scaling: 50 000 counts = 1 m, 10 000 counts = 2 pi rad */
    /* count scaling as used by the firmware: 50 000 counts/m, 10 000 counts/rev */
    CHECK("SWR-08", fx_mul_q24(50000, K_X_PER_COUNT_Q24) == FX_ONE);
    CHECK("SWR-08", fx_mul_q24(-25000, K_X_PER_COUNT_Q24) == -FX_ONE / 2);
    CHECK("SWR-08", fx_mul_q24(2500, K_A_PER_COUNT_Q24) == 102944);   /* pi/2 = 1.5708 */
}
