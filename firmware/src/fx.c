/* fx.c */
#include "fx.h"

fx_t fx_sat(int64_t v)
{
    if (v > (int64_t)INT32_MAX) {
        return FX_MAX;
    }
    if (v < (int64_t)INT32_MIN) {
        return FX_MIN;
    }
    return (fx_t)v;
}

/* floor(v / 2^n) for any sign, then round half up */
int64_t fx_shr_round(int64_t v, unsigned n)
{
    int64_t r;

    if (n == 0u) {
        return v;
    }
    r = v + ((int64_t)1 << (n - 1u));
    if (r >= 0) {
        return r >> n;
    }
    return -((-(r + 1)) >> n) - 1;
}

fx_t fx_add(fx_t a, fx_t b)
{
    return fx_sat((int64_t)a + (int64_t)b);
}

fx_t fx_sub(fx_t a, fx_t b)
{
    return fx_sat((int64_t)a - (int64_t)b);
}

fx_t fx_abs(fx_t a)
{
    return (a < 0) ? fx_sat(-(int64_t)a) : a;
}

fx_t fx_mul(fx_t a, fx_t b)
{
    return fx_sat(fx_shr_round((int64_t)a * (int64_t)b, 16u));
}

fx_t fx_mul_q30(fx_t a, int32_t c)
{
    return fx_sat(fx_shr_round((int64_t)a * (int64_t)c, 30u));
}

fx_t fx_mul_q24(int32_t a, int32_t c)
{
    return fx_sat(fx_shr_round((int64_t)a * (int64_t)c, 24u));
}

fx_t fx_clamp(fx_t v, fx_t lo, fx_t hi)
{
    if (v < lo) {
        return lo;
    }
    return (v > hi) ? hi : v;
}

int fx_sign(fx_t v)
{
    return (v > 0) ? 1 : ((v < 0) ? -1 : 0);
}
