/* fx.h - fixed-point arithmetic.
 *
 *   fx_t   Q16.16 in int32_t (1.0 = 65536)
 *   Q2.30  coefficients in int32_t (1.0 = 2^30)
 *   Q8.24  scale factors in int32_t (1.0 = 2^24)
 *
 * All operations saturate to the int32 range and round to nearest.
 * Right shifts of negative values are done arithmetically by hand, so the
 * results do not depend on implementation-defined behaviour.
 */
#ifndef FX_H
#define FX_H

#include <stdint.h>

typedef int32_t fx_t;

#define FX_ONE   ((fx_t)65536)
#define FX_MAX   ((fx_t)INT32_MAX)
#define FX_MIN   ((fx_t)INT32_MIN)
#define Q30_ONE  ((int32_t)1073741824)

fx_t fx_sat(int64_t v);
int64_t fx_shr_round(int64_t v, unsigned n);   /* round(v / 2^n) */
fx_t fx_add(fx_t a, fx_t b);
fx_t fx_sub(fx_t a, fx_t b);
fx_t fx_abs(fx_t a);
fx_t fx_mul(fx_t a, fx_t b);                   /* Q16.16 x Q16.16 */
fx_t fx_mul_q30(fx_t a, int32_t c);            /* Q16.16 x Q2.30  */
fx_t fx_mul_q24(int32_t a, int32_t c);         /* int x Q8.24 -> Q16.16 */
fx_t fx_clamp(fx_t v, fx_t lo, fx_t hi);
int  fx_sign(fx_t v);

#endif /* FX_H */
