#pragma once

#include <math.h>

#undef isfinite
#undef isinf
#undef isnan
#undef signbit

#define MH_BY_WIDTH(function, x) \
    (sizeof(x) == sizeof(float) ? function((float)(x)) : sizeof(x) == sizeof(double) ? function((double)(x)) : function((long double)(x)))

#define isfinite(x) MH_BY_WIDTH(__builtin_isfinite, x)
#define isinf(x) MH_BY_WIDTH(__builtin_isinf, x)
#define isnan(x) MH_BY_WIDTH(__builtin_isnan, x)
#define signbit(x) MH_BY_WIDTH(__builtin_signbit, x)
