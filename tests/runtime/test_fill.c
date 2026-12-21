/* rb_fill_buffer (runtime/rb_fill.h) against a pixel-by-pixel reference.

   Every rectangle whose corners lie on a coarse grid of edge cases
   (page boundaries, the screen edges), plus random rectangles, each
   drawn white and black over a random background. Run by
   `make difftest`; exits 1 at the first difference. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../runtime/rb_fill.h"

static void ref_fill(uint8_t *buf, int x0, int y0, int x1, int y1, int white)
{
    int x, y;
    for (y = y0; y < y1; y++)
        for (x = x0; x < x1; x++) {
            uint8_t *p = buf + (y / 8) * RB_SCREEN_W + x;
            uint8_t bit = (uint8_t)(1u << (y % 8));
            if (white) *p |= bit; else *p &= (uint8_t)~bit;
        }
}

static unsigned long rng = 12345;

static unsigned next(void)
{
    rng = rng * 1103515245ul + 12345ul;
    return (unsigned)(rng >> 16) & 0x7FFF;
}

static int check(int x0, int y0, int x1, int y1, int white)
{
    uint8_t a[1024], b[1024];
    int i;
    for (i = 0; i < 1024; i++) a[i] = b[i] = (uint8_t)next();
    rb_fill_buffer(a, (uint8_t)x0, (uint8_t)y0, (uint8_t)x1, (uint8_t)y1, (uint8_t)white);
    ref_fill(b, x0, y0, x1, y1, white);
    if (memcmp(a, b, sizeof a) != 0) {
        printf("FAIL rb_fill_buffer x %d..%d y %d..%d white %d\n", x0, x1, y0, y1, white);
        return 0;
    }
    return 1;
}

int main(void)
{
    static const int xs[] = { 0, 1, 7, 8, 9, 63, 64, 120, 127, 128 };
    static const int ys[] = { 0, 1, 6, 7, 8, 9, 15, 16, 17, 31, 32, 55, 56, 57, 63, 64 };
    int nx = sizeof xs / sizeof xs[0], ny = sizeof ys / sizeof ys[0];
    int a, b, c, d, w, n = 0;

    for (a = 0; a < nx; a++)
        for (b = a + 1; b < nx; b++)
            for (c = 0; c < ny; c++)
                for (d = c + 1; d < ny; d++)
                    for (w = 0; w < 2; w++, n++)
                        if (!check(xs[a], ys[c], xs[b], ys[d], w)) return 1;
    for (a = 0; a < 20000; a++, n++) {
        int x0 = (int)(next() % 128), y0 = (int)(next() % 64);
        int x1 = x0 + 1 + (int)(next() % (unsigned)(128 - x0));
        int y1 = y0 + 1 + (int)(next() % (unsigned)(64 - y0));
        if (!check(x0, y0, x1, y1, (int)(next() & 1))) return 1;
    }
    printf("rb_fill_buffer: %d rectangles match the reference.\n", n);
    return 0;
}
