/* dx and dy (rb_common.c) against the spec's formula worked out in 64
   bits: S(b) from the table, then len x sin / 16384 rounded halves away
   from zero (spec, Built-ins: Functions about directions). rb_dx and
   rb_dy take shortcuts for angles already in 0..359 and lengths that fit
   16 bits; this checks that the shortcuts give the same answers, at the
   edges of each shortcut and at random. Run by `make difftest`; exits 1
   at the first difference. */

#include <stdio.h>
#include <stdlib.h>
#include "../../runtime/rb_common.c"

static int64_t ref_sin(int64_t a)
{
    int64_t b = a % 360;
    if (b < 0) b += 360;
    return rb_sine((int32_t)b);
}

static int64_t ref_round(int64_t p)
{
    return p >= 0 ? (p + 8192) / 16384 : -((-p + 8192) / 16384);
}

static int32_t ref_wrap(int64_t v)
{
    return (int32_t)(uint32_t)(uint64_t)v;
}

static int32_t ref_dx(int32_t len, int32_t a) { return ref_wrap(ref_round((int64_t)len * ref_sin(a))); }
static int32_t ref_dy(int32_t len, int32_t a) { return ref_wrap(ref_round(-(int64_t)len * ref_sin((int64_t)a + 90))); }

static int bad;

static void check(int32_t len, int32_t a)
{
    int32_t x = rb_dx(len, a), y = rb_dy(len, a);
    if (x != ref_dx(len, a) || y != ref_dy(len, a)) {
        if (bad++ < 5)
            printf("FAIL dx/dy(%ld, %ld): got %ld %ld, want %ld %ld\n", (long)len, (long)a,
                   (long)x, (long)y, (long)ref_dx(len, a), (long)ref_dy(len, a));
    }
}

static unsigned long rng = 777;

static int32_t next(void)
{
    rng = rng * 1103515245ul + 12345ul;
    return (int32_t)(uint32_t)((rng >> 8) ^ (rng << 13));
}

int main(void)
{
    static const int32_t lens[] = {
        0, 1, -1, 2, 10, -10, 127, 255, 1000, 32766, 32767, 32768, -32766, -32767,
        -32768, -32769, 65535, 131071, 131072, -131072, 2147483647, -2147483647 - 1
    };
    static const int32_t angles[] = {
        -2147483647 - 1, -721, -720, -361, -360, -359, -1, 0, 1, 89, 90, 91,
        179, 180, 181, 269, 270, 271, 359, 360, 361, 719, 720, 2147483647
    };
    unsigned i, j;
    int32_t a;
    for (i = 0; i < sizeof lens / sizeof lens[0]; i++) {
        for (j = 0; j < sizeof angles / sizeof angles[0]; j++) check(lens[i], angles[j]);
        for (a = -800; a <= 800; a++) check(lens[i], a);
    }
    for (i = 0; i < 2000000; i++) {
        int32_t r = next();
        check(i & 1 ? r : r % 40000, next() % (i & 2 ? 2000 : 400));
        check(r, next());
    }
    if (bad) { printf("test_trig: %d differences\n", bad); return 1; }
    printf("test_trig: dx and dy match the spec's formula\n");
    return 0;
}
