/* Ruleboy shared runtime: integers, PRNG, buttons, error flag, frames.

   Spec: docs/spec.md, "Types, values and expressions: Arithmetic" and
   "Built-ins". The interpreter (interp/interp.pl, compiler/arith.pl)
   implements the same operations; difftest compares the two. */

#include "rb_platform.h"

uint8_t rb_error_flag;
uint32_t rb_frames;
uint8_t rb_pressed_mask, rb_released_mask, rb_held_mask;
#ifdef RB_TRACE
uint8_t rb_trace_on = 1;
#endif

static uint16_t rb_rng = 1;
static uint8_t rb_prev_buttons;

static void rb_overflow(void)
{
    rb_error_flag = 1;
    RB_T(rb_trace_error("overflow", 0, 0));
}

static void rb_div_zero(void)
{
    rb_error_flag = 1;
    RB_T(rb_trace_error("div_zero", 0, 0));
}

void rb_seed(uint16_t seed)
{
    rb_rng = seed ? seed : 1;
}

/* Frame step 2: pressed went down, released went up, held is down. */
void rb_buttons(uint8_t now)
{
    rb_pressed_mask = (uint8_t)(now & ~rb_prev_buttons);
    rb_released_mask = (uint8_t)(rb_prev_buttons & ~now);
    rb_held_mask = now;
    rb_prev_buttons = now;
}

int32_t rb_frame_value(void)
{
    return (int32_t)(uint16_t)rb_frames;
}

/* 32-bit arithmetic: overflow wraps and sets the error flag. */

int32_t rb_add(int32_t a, int32_t b)
{
    int32_t r;
    if (__builtin_add_overflow(a, b, &r)) rb_overflow();
    return r;
}

int32_t rb_sub(int32_t a, int32_t b)
{
    int32_t r;
    if (__builtin_sub_overflow(a, b, &r)) rb_overflow();
    return r;
}

int32_t rb_mul(int32_t a, int32_t b)
{
    int32_t r;
    if (__builtin_mul_overflow(a, b, &r)) rb_overflow();
    return r;
}

/* `/` truncates toward zero; by zero it yields 0. */
int32_t rb_div(int32_t a, int32_t b)
{
    if (b == 0) { rb_div_zero(); return 0; }
    if (a == INT32_MIN && b == -1) { rb_overflow(); return INT32_MIN; }
    return a / b;
}

/* `%` is never negative: 0 to |b| - 1, whatever the signs; by zero it
   yields 0. r - b and r + b can't overflow, since |r| < |b|. */
int32_t rb_rem(int32_t a, int32_t b)
{
    if (b == 0) { rb_div_zero(); return 0; }
    if (b == -1) return 0;
    int32_t r = a % b;
    if (r < 0) r = b < 0 ? r - b : r + b;
    return r;
}

int32_t rb_neg(int32_t a)
{
    return rb_sub(0, a);
}

int32_t rb_abs(int32_t a)
{
    return a < 0 ? rb_neg(a) : a;
}

int32_t rb_sat(int32_t v, int32_t lo, int32_t hi)
{
    return v < lo ? lo : v > hi ? hi : v;
}

/* xorshift16, shifts 7, 9, 8. random(lo, hi) is
   lo + x % (hi - lo + 1), each step with the usual error checks. */
int32_t rb_random(int32_t lo, int32_t hi)
{
    uint16_t x = rb_rng;
    x ^= (uint16_t)(x << 7);
    x ^= (uint16_t)(x >> 9);
    x ^= (uint16_t)(x << 8);
    rb_rng = x;
    return rb_add(lo, rb_rem((int32_t)x, rb_add(rb_sub(hi, lo), 1)));
}

int32_t rb_every(int32_t n)
{
    return rb_rem(rb_frame_value(), n) == 0;
}

/* ---- Shapes: touches and onscreen ---- */

#include "rb_shapes.h"

/* ---- Distances and angles (spec, Built-ins). The interpreter's
   versions are in compiler/arith.pl; the steps that can overflow run in
   the same order there, so the error traces match. */

/* A 64-bit result as int32: wraps and sets the error flag if too big. */
static int32_t rb_wrap64(int64_t r)
{
    if (r < INT32_MIN || r > INT32_MAX) rb_overflow();
    return (int32_t)(uint32_t)(uint64_t)r;
}

/* S(d) = sin(d degrees) x 16384, rounded, d = 0..90 (spec, Built-ins). */
static const uint16_t rb_sines[91] PROGMEM = {
    0, 286, 572, 857, 1143, 1428, 1713, 1997, 2280, 2563, 2845, 3126,
    3406, 3686, 3964, 4240, 4516, 4790, 5063, 5334, 5604, 5872, 6138,
    6402, 6664, 6924, 7182, 7438, 7692, 7943, 8192, 8438, 8682, 8923,
    9162, 9397, 9630, 9860, 10087, 10311, 10531, 10749, 10963, 11174,
    11381, 11585, 11786, 11982, 12176, 12365, 12551, 12733, 12911,
    13085, 13255, 13421, 13583, 13741, 13894, 14044, 14189, 14330,
    14466, 14598, 14726, 14849, 14968, 15082, 15191, 15296, 15396,
    15491, 15582, 15668, 15749, 15826, 15897, 15964, 16026, 16083,
    16135, 16182, 16225, 16262, 16294, 16322, 16344, 16362, 16374,
    16382, 16384
};

/* T(k) = tan((k + 1/2) degrees) x 65536, rounded, k = 0..89. */
static const uint32_t rb_tangents[90] PROGMEM = {
    572, 1716, 2861, 4008, 5158, 6310, 7467, 8628, 9794, 10967,
    12146, 13333, 14529, 15734, 16949, 18175, 19413, 20663, 21928,
    23208, 24503, 25815, 27146, 28496, 29866, 31259, 32675, 34116,
    35583, 37078, 38604, 40161, 41751, 43377, 45042, 46746, 48494,
    50288, 52130, 54024, 55973, 57981, 60053, 62191, 64402, 66690,
    69061, 71520, 74075, 76733, 79502, 82390, 85408, 88567, 91878,
    95355, 99014, 102871, 106945, 111258, 115834, 120702, 125893,
    131445, 137399, 143806, 150722, 158218, 166373, 175284, 185068,
    195866, 207854, 221246, 236315, 253409, 272977, 295614, 322120,
    353601, 391628, 438512, 497795, 575202, 680617, 832714, 1071504,
    1501021, 2502719, 7509682
};

/* sin of an angle already reduced to 0..359. */
static int32_t rb_sine(int32_t b)
{
    if (b <= 90) return (int32_t)pgm_read_word(&rb_sines[b]);
    if (b <= 180) return (int32_t)pgm_read_word(&rb_sines[180 - b]);
    if (b <= 270) return -(int32_t)pgm_read_word(&rb_sines[b - 180]);
    return -(int32_t)pgm_read_word(&rb_sines[360 - b]);
}

/* a % 360, from 0 to 359. Angles are usually in range already (a field
   such as 0..359), so skip the 32-bit division, slow on the AVR, when it
   isn't needed. */
static int32_t rb_degrees(int32_t a)
{
    int32_t b;
    if (a >= 0 && a < 360) return a;
    if (a >= -360 && a < 0) return a + 360;
    b = a % 360;
    return b < 0 ? b + 360 : b;
}

/* p / 16384, rounded to nearest, halves away from zero. */
static int32_t rb_scaled(int64_t p)
{
    int64_t r = p >= 0 ? (p + 8192) >> 14 : -((-p + 8192) >> 14);
    return rb_wrap64(r);
}

/* len x s / 16384, rounded as rb_scaled, for a sine s (|s| <= 16384).
   When len fits 16 bits the product fits 32, and a 16 x 16 multiply is
   far cheaper on the AVR than 64-bit arithmetic. */
static int32_t rb_len_sine(int32_t len, int32_t s)
{
    if (len >= -32767 && len <= 32767) {
        int32_t p = (int32_t)(int16_t)len * (int16_t)s;
        return p >= 0 ? (p + 8192) >> 14 : -((-p + 8192) >> 14);
    }
    return rb_scaled((int64_t)len * s);
}

int32_t rb_dx(int32_t len, int32_t a)
{
    return rb_len_sine(len, rb_sine(rb_degrees(a)));
}

int32_t rb_dy(int32_t len, int32_t a)
{
    int32_t b = rb_degrees(a) + 90;
    if (b >= 360) b -= 360;
    return rb_len_sine(len, -rb_sine(b));
}

/* D(u, v): how many k have v x 65536 >= u x T(k). T only grows, so
   a binary search finds the first k where it fails. */
static int32_t rb_quarter(int64_t u, int64_t v)
{
    int32_t lo = 0, hi = 90;
    int64_t vs = v * 65536;
    while (lo < hi) {
        int32_t mid = (lo + hi) / 2;
        if (vs >= u * (int64_t)pgm_read_dword(&rb_tangents[mid])) lo = mid + 1;
        else hi = mid;
    }
    return lo;
}

int32_t rb_angle(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    int64_t e = rb_sub(x2, x1);
    int64_t n = rb_sub(y1, y2);
    int32_t a;
    if (e >= 0 && n > 0) a = rb_quarter(n, e);
    else if (e > 0 && n <= 0) a = 90 + rb_quarter(e, -n);
    else if (e <= 0 && n < 0) a = 180 + rb_quarter(-n, -e);
    else if (e < 0 && n >= 0) a = 270 + rb_quarter(-e, n);
    else a = 0;
    return a == 360 ? 0 : a;
}

/* The whole-number square root, rounded down. */
static uint32_t rb_isqrt(uint64_t n)
{
    uint64_t r = 0, bit = (uint64_t)1 << 62;
    while (bit > n) bit >>= 2;
    while (bit) {
        if (n >= r + bit) { n -= r + bit; r = (r >> 1) + bit; }
        else r >>= 1;
        bit >>= 2;
    }
    return (uint32_t)r;
}

int32_t rb_distance(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    int64_t dx = rb_sub(x2, x1);
    int64_t dy = rb_sub(y2, y1);
    uint64_t n = (uint64_t)(dx * dx) + (uint64_t)(dy * dy);
    uint64_t r = rb_isqrt(n);
    if (n - r * r > r) r++;
    return rb_wrap64((int64_t)r);
}

int32_t rb_manhattan(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    int32_t a = rb_abs(rb_sub(x2, x1));
    int32_t b = rb_abs(rb_sub(y2, y1));
    return rb_add(a, b);
}
