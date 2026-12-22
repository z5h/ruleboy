/* rb_circle.h against copies of Arduboy2's drawCircle and fillCircle.

   The reference is Arduboy2 6.0.0's drawCircle, fillCircle,
   fillCircleHelper, drawFastVLine and drawPixel, white. Its
   drawFastVLine takes a uint8_t height, which breaks for r > 127; there
   the reference uses an int height, the algorithm's intent (the spec
   allows r up to 255). Centres from well off the screen to past its
   edges, every radius 0..40 and a spread up to 255, over a random
   background. Run by `make difftest`; exits 1 at the first difference. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../runtime/rb_circle.h"

/* ---- Reference: Arduboy2 ---- */

static uint8_t *ref_buf;

static void draw_pixel(int16_t x, int16_t y)
{
    if (x < 0 || x > RB_SCREEN_W - 1 || y < 0 || y > RB_SCREEN_H - 1) return;
    ref_buf[((uint8_t)y / 8) * RB_SCREEN_W + (uint8_t)x] |= (uint8_t)(1 << ((uint8_t)y % 8));
}

static void draw_fast_vline(int16_t x, int16_t y, int h)
{
    int end = y + h, a;
    for (a = y > 0 ? y : 0; a < (end < RB_SCREEN_H ? end : RB_SCREEN_H); a++)
        draw_pixel(x, (int16_t)a);
}

/* Arduboy2's uint8_t height, for r <= 127; the int height above. */
static void vline(int16_t x, int16_t y, int h, int r)
{
    draw_fast_vline(x, y, r <= 127 ? (uint8_t)h : h);
}

static void ref_circle(int16_t x0, int16_t y0, int r)
{
    int16_t f = (int16_t)(1 - r), ddF_x = 1, ddF_y = (int16_t)(-2 * r), x = 0, y = (int16_t)r;
    draw_pixel(x0, (int16_t)(y0 + r));
    draw_pixel(x0, (int16_t)(y0 - r));
    draw_pixel((int16_t)(x0 + r), y0);
    draw_pixel((int16_t)(x0 - r), y0);
    while (x < y) {
        if (f >= 0) { y--; ddF_y += 2; f += ddF_y; }
        x++; ddF_x += 2; f += ddF_x;
        draw_pixel((int16_t)(x0 + x), (int16_t)(y0 + y));
        draw_pixel((int16_t)(x0 - x), (int16_t)(y0 + y));
        draw_pixel((int16_t)(x0 + x), (int16_t)(y0 - y));
        draw_pixel((int16_t)(x0 - x), (int16_t)(y0 - y));
        draw_pixel((int16_t)(x0 + y), (int16_t)(y0 + x));
        draw_pixel((int16_t)(x0 - y), (int16_t)(y0 + x));
        draw_pixel((int16_t)(x0 + y), (int16_t)(y0 - x));
        draw_pixel((int16_t)(x0 - y), (int16_t)(y0 - x));
    }
}

static void ref_disc(int16_t x0, int16_t y0, int r)
{
    int16_t f = (int16_t)(1 - r), ddF_x = 1, ddF_y = (int16_t)(-2 * r), x = 0, y = (int16_t)r;
    vline(x0, (int16_t)(y0 - r), 2 * r + 1, r);
    while (x < y) {
        if (f >= 0) { y--; ddF_y += 2; f += ddF_y; }
        x++; ddF_x += 2; f += ddF_x;
        vline((int16_t)(x0 + x), (int16_t)(y0 - y), 2 * y + 1, r);
        vline((int16_t)(x0 + y), (int16_t)(y0 - x), 2 * x + 1, r);
        vline((int16_t)(x0 - x), (int16_t)(y0 - y), 2 * y + 1, r);
        vline((int16_t)(x0 - y), (int16_t)(y0 - x), 2 * x + 1, r);
    }
}

/* ---- Test ---- */

static unsigned long rng = 777;

static unsigned next(void)
{
    rng = rng * 1103515245ul + 12345ul;
    return (unsigned)(rng >> 16) & 0x7FFF;
}

static int check(int x, int y, int r, int disc)
{
    uint8_t a[1024], b[1024];
    int i;
    for (i = 0; i < 1024; i++) a[i] = b[i] = (uint8_t)next();
    ref_buf = b;
    if (disc) {
        rb_disc_buffer(a, (int16_t)x, (int16_t)y, rb_radius(r));
        ref_disc((int16_t)x, (int16_t)y, r);
    } else {
        rb_circle_buffer(a, (int16_t)x, (int16_t)y, rb_radius(r));
        ref_circle((int16_t)x, (int16_t)y, r);
    }
    if (memcmp(a, b, sizeof a) != 0) {
        printf("FAIL rb_%s_buffer at %d,%d r %d\n", disc ? "disc" : "circle", x, y, r);
        return 0;
    }
    return 1;
}

int main(void)
{
    static const int big[] = { 63, 64, 100, 127, 128, 129, 150, 200, 254, 255 };
    int x, y, r, d, i, n = 0;

    for (y = -50; y <= 114; y += 3)
        for (x = -50; x <= 178; x += 5)
            for (r = 0; r <= 40; r += 1 + (int)(next() % 4))
                for (d = 0; d < 2; d++, n++)
                    if (!check(x, y, r, d)) return 1;
    for (i = 0; i < 4000; i++)
        for (d = 0; d < 2; d++, n++)
            if (!check((int)(next() % 1000) - 436, (int)(next() % 1000) - 468,
                       big[next() % 10], d))
                return 1;
    /* A negative radius draws nothing; above 255 is drawn as 255. */
    {
        uint8_t a[1024], z[1024];
        memset(a, 0, sizeof a); memset(z, 0, sizeof z);
        rb_disc_buffer(a, 64, 32, rb_radius(-1));
        rb_circle_buffer(a, 64, 32, rb_radius(-7));
        if (memcmp(a, z, sizeof a) != 0) { printf("FAIL negative radius drew\n"); return 1; }
        if (rb_radius(256) != 255 || rb_radius(100000) != 255 || rb_radius(0) != 0) {
            printf("FAIL rb_radius\n"); return 1;
        }
    }
    printf("rb_circle: %d circles and discs match Arduboy2.\n", n);
    return 0;
}
