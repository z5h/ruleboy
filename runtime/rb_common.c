/* Ruleboy shared runtime: integers, PRNG, buttons, error flag, frames.

   Spec: docs/spec.md, "Types, values and expressions: Arithmetic" and
   "Built-ins". The interpreter (interp/interp.pl, compiler/arith.pl)
   implements the same operations; difftest compares the two. */

#include "rb_platform.h"

uint8_t rb_error_flag;
uint32_t rb_frames;
uint8_t rb_pressed_mask, rb_released_mask, rb_held_mask;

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

/* `%` takes the sign of the dividend; by zero it yields 0. */
int32_t rb_rem(int32_t a, int32_t b)
{
    if (b == 0) { rb_div_zero(); return 0; }
    if (b == -1) return 0;
    return a % b;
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
