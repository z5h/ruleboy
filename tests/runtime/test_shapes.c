/* Shapes (rb_common.c: rb_touches, rb_onscreen, rb_offscreen) and line, rect and fill
   drawing (rb_draw.h) against pixels drawn by copies of Arduboy2's
   routines, with no clipping, on a large grid.

   The references are Arduboy2 6.0.0's drawPixel, drawLine, drawRect,
   fillRect, drawCircle and fillCircle (with an int height, as in
   test_circle.c), and Sprites::drawSelfMasked for sprites. Random pairs
   of every kind of shape, near each other and also moved far away (a
   shape test doesn't depend on where the pair is), then random lines,
   rects and fills, some with ends far off the screen, drawn on the
   screen. Run by `make difftest`; exits 1 at the first difference. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../runtime/rb_common.c"

/* rb_common.c's trace calls are compiled out (no RB_TRACE). */

/* ---- The reference: pixels on a 1400 x 1400 grid around (0, 0) ---- */

#define G 1400
#define O 700
static uint32_t grid[G][G];     /* stamp of the shape that lit each pixel */
static uint32_t stamp;
static int mode;                /* 0: mark, 1: test against marks */
static int hit, off, on, lit;   /* mode 1 found a marked pixel; a pixel was off screen;
                                   a pixel was on screen; any pixel */

static void put(long x, long y)
{
    if (x < -O || x >= G - O || y < -O || y >= G - O) { printf("grid too small\n"); exit(1); }
    lit = 1;
    if (x < 0 || x >= RB_SCREEN_W || y < 0 || y >= RB_SCREEN_H) off = 1;
    else on = 1;
    if (mode == 0) grid[y + O][x + O] = stamp;
    else if (grid[y + O][x + O] == stamp) hit = 1;
}

static void ref_line(long x0, long y0, long x1, long y1, void (*plot)(long, long))
{
    long dx, dy, err, t, ystep;
    int steep = labs(y1 - y0) > labs(x1 - x0);
    if (steep) { t = x0; x0 = y0; y0 = t; t = x1; x1 = y1; y1 = t; }
    if (x0 > x1) { t = x0; x0 = x1; x1 = t; t = y0; y0 = y1; y1 = t; }
    dx = x1 - x0; dy = labs(y1 - y0); err = dx / 2; ystep = y0 < y1 ? 1 : -1;
    for (; x0 <= x1; x0++) {
        if (steep) plot(y0, x0); else plot(x0, y0);
        err -= dy;
        if (err < 0) { y0 += ystep; err += dx; }
    }
}

static void ref_fill(long x, long y, long w, long h, void (*plot)(long, long))
{
    long i, j;
    for (j = 0; j < h; j++) for (i = 0; i < w; i++) plot(x + i, y + j);
}

/* drawRect: two fast horizontal and two fast vertical lines. */
static void ref_rect(long x, long y, long w, long h, void (*plot)(long, long))
{
    if (w <= 0 || h <= 0) return;
    ref_fill(x, y, w, 1, plot);
    ref_fill(x, y + h - 1, w, 1, plot);
    ref_fill(x, y, 1, h, plot);
    ref_fill(x + w - 1, y, 1, h, plot);
}

static void ref_circle(long x0, long y0, long r)
{
    long f = 1 - r, ddx = 1, ddy = -2 * r, x = 0, y = r;
    if (r < 0) return;
    if (r > 255) r = 255, f = 1 - r, ddy = -2 * r, y = r;
    put(x0, y0 + r); put(x0, y0 - r); put(x0 + r, y0); put(x0 - r, y0);
    while (x < y) {
        if (f >= 0) { y--; ddy += 2; f += ddy; }
        x++; ddx += 2; f += ddx;
        put(x0 + x, y0 + y); put(x0 - x, y0 + y); put(x0 + x, y0 - y); put(x0 - x, y0 - y);
        put(x0 + y, y0 + x); put(x0 - y, y0 + x); put(x0 + y, y0 - x); put(x0 - y, y0 - x);
    }
}

static void ref_disc(long x0, long y0, long r)
{
    long f, ddx = 1, ddy, x = 0, y;
    if (r < 0) return;
    if (r > 255) r = 255;
    f = 1 - r; ddy = -2 * r; y = r;
    ref_fill(x0, y0 - r, 1, 2 * r + 1, put);
    while (x < y) {
        if (f >= 0) { y--; ddy += 2; f += ddy; }
        x++; ddx += 2; f += ddx;
        ref_fill(x0 + x, y0 - y, 1, 2 * y + 1, put);
        ref_fill(x0 + y, y0 - x, 1, 2 * x + 1, put);
        ref_fill(x0 - x, y0 - y, 1, 2 * y + 1, put);
        ref_fill(x0 - y, y0 - x, 1, 2 * x + 1, put);
    }
}

static void ref_sprite(const uint8_t *img, int frame, long x, long y)
{
    int w = img[0], h = img[1], pages = (h + 7) / 8, c, r;
    const uint8_t *d = img + 2 + frame * w * pages;
    for (r = 0; r < h; r++)
        for (c = 0; c < w; c++)
            if ((d[(r / 8) * w + c] >> (r % 8)) & 1) put(x + c, y + r);
}

static void ref_shape(const rb_shape *s)
{
    switch (s->kind) {
    case RB_SH_PIXEL: put(s->a, s->b); break;
    case RB_SH_LINE: ref_line(s->a, s->b, s->c, s->d, put); break;
    case RB_SH_RECT: ref_rect(s->a, s->b, s->c, s->d, put); break;
    case RB_SH_FILL: ref_fill(s->a, s->b, s->c, s->d, put); break;
    case RB_SH_CIRCLE: ref_circle(s->a, s->b, s->c); break;
    case RB_SH_DISC: ref_disc(s->a, s->b, s->c); break;
    default: ref_sprite(s->img, s->frame, s->a, s->b); break;
    }
}

/* ---- Random shapes ---- */

static unsigned long rng = 4242;

static long next15(void)
{
    rng = rng * 1103515245ul + 12345ul;
    return (long)((rng >> 16) & 0x7FFF);
}

static long next(void) { return next15() << 15 | next15(); }

static long between(long lo, long hi) { return lo + next() % (hi - lo + 1); }

static uint8_t sprites[8][2 + 3 * 16 * 2];   /* up to 16 x 16, 3 frames */

static void make_sprites(void)
{
    int i, j;
    for (i = 0; i < 8; i++) {
        int w = (int)between(1, 16), h = (int)between(1, 16), pages = (h + 7) / 8;
        int dense = (int)between(0, 3);
        sprites[i][0] = (uint8_t)w; sprites[i][1] = (uint8_t)h;
        for (j = 0; j < 3 * w * pages; j++) {
            uint8_t b = (uint8_t)next();
            if (dense == 0) b &= (uint8_t)next();       /* sparse */
            if (dense == 3) b |= (uint8_t)next();       /* dense */
            sprites[i][2 + j] = b;
        }
        if (i == 7) memset(sprites[i] + 2, 0, (size_t)(3 * w * pages));   /* blank */
    }
}

/* A shape near (0, 0); big radii and long shapes now and then. */
static rb_shape random_shape(long spread)
{
    rb_shape s;
    s.kind = (uint8_t)between(0, 6);
    s.a = (int32_t)between(-spread, spread);
    s.b = (int32_t)between(-spread, spread);
    s.img = 0; s.frame = 0;
    switch (s.kind) {
    case RB_SH_LINE:
        s.c = (int32_t)between(-spread, spread);
        s.d = (int32_t)between(-spread, spread);
        if (next() % 8 == 0) s.c = s.a + (int32_t)between(-200, 200), s.d = s.b + (int32_t)between(-200, 200);
        break;
    case RB_SH_RECT:
    case RB_SH_FILL:
        s.c = (int32_t)between(-2, spread);
        s.d = (int32_t)between(-2, spread);
        break;
    case RB_SH_CIRCLE:
    case RB_SH_DISC:
        s.c = (int32_t)(next() % 16 == 0 ? between(100, 300) : between(-1, spread / 2));
        s.d = 0;
        break;
    case RB_SH_DRAW:
        s.img = sprites[next() % 8];
        s.frame = (uint8_t)between(0, 2);
        s.c = s.d = 0;
        break;
    default:
        s.c = s.d = 0;
    }
    return s;
}

static rb_shape moved(rb_shape s, int32_t dx, int32_t dy)
{
    s.a += dx; s.b += dy;
    if (s.kind == RB_SH_LINE) { s.c += dx; s.d += dy; }
    return s;
}

static void show(const char *what, const rb_shape *s)
{
    printf("  %s: kind %d (%ld, %ld, %ld, %ld) frame %d\n", what, s->kind,
           (long)s->a, (long)s->b, (long)s->c, (long)s->d, s->frame);
}

static int pairs(int n, long spread)
{
    int i;
    for (i = 0; i < n; i++) {
        rb_shape s = random_shape(spread), t = random_shape(spread);
        int want, want_on, want_off, empty, got;
        stamp++;
        mode = 0; off = 0; on = 0; lit = 0; ref_shape(&s);
        want_on = !off; want_off = !on; empty = !lit;
        mode = 1; hit = 0; ref_shape(&t); want = hit;
        got = rb_touches(&s, &t);
        if (got != want || rb_touches(&t, &s) != want) {
            printf("FAIL rb_touches gave %d, Arduboy2's pixels say %d\n", got, want);
            show("first", &s); show("second", &t);
            return 0;
        }
        if (rb_onscreen(&s) != want_on) {
            printf("FAIL rb_onscreen gave %d, Arduboy2's pixels say %d\n", rb_onscreen(&s), want_on);
            show("shape", &s);
            return 0;
        }
        if (rb_offscreen(&s) != want_off) {
            printf("FAIL rb_offscreen gave %d, Arduboy2's pixels say %d\n", rb_offscreen(&s), want_off);
            show("shape", &s);
            return 0;
        }
        {   /* the same pair far away: near each corner of the int32_t range */
            static const int32_t far[4][2] = {
                { 2147483647 - 700, 2147483647 - 700 }, { -2147483647 + 700, 5 },
                { 1000000000, -2147483647 + 700 }, { -123456789, 987654321 } };
            const int32_t *f = far[i % 4];
            rb_shape fs = moved(s, f[0], f[1]), ft = moved(t, f[0], f[1]);
            if (rb_touches(&fs, &ft) != want) {
                printf("FAIL rb_touches moved by (%ld, %ld) gave %d, not %d\n",
                       (long)f[0], (long)f[1], rb_touches(&fs, &ft), want);
                show("first", &s); show("second", &t);
                return 0;
            }
            if (rb_onscreen(&fs) != empty) {   /* only a shape with no pixels */
                printf("FAIL rb_onscreen far away gave %d\n", rb_onscreen(&fs));
                show("shape", &s);
                return 0;
            }
            if (!rb_offscreen(&fs)) {
                printf("FAIL rb_offscreen far away gave 0\n");
                show("shape", &s);
                return 0;
            }
        }
    }
    return 1;
}

/* ---- Drawing on the screen ---- */

static uint8_t ref_screen[1024];

static void screen_pixel(long x, long y)
{
    if (x < 0 || x >= RB_SCREEN_W || y < 0 || y >= RB_SCREEN_H) return;
    ref_screen[(y / 8) * RB_SCREEN_W + x] |= (uint8_t)(1 << (y % 8));
}

static int drawing(int n)
{
    uint8_t a[1024];
    int i;
    for (i = 0; i < n; i++) {
        int kind = i % 3;
        long reach = i % 5 == 0 ? 100000 : 300;
        long x = between(-reach, reach) + 64, y = between(-reach, reach) + 32;
        long p = between(-reach, reach) + 64, q = between(-reach, reach) + 32;
        if (kind != 0) p = between(-3, reach), q = between(-3, reach);
        memset(a, 0, sizeof a);
        memset(ref_screen, 0, sizeof ref_screen);
        if (kind == 0) {
            rb_line_buffer(a, (int32_t)x, (int32_t)y, (int32_t)p, (int32_t)q);
            ref_line(x, y, p, q, screen_pixel);
        } else if (kind == 1) {
            rb_rect_buffer(a, (int32_t)x, (int32_t)y, (int32_t)p, (int32_t)q);
            ref_rect(x, y, p, q, screen_pixel);
        } else {
            rb_fill_rect(a, (int32_t)x, (int32_t)y, (int32_t)p, (int32_t)q, 1);
            {   /* fillRect, clipped by hand (the reference loop would be long) */
                long x0 = x < 0 ? 0 : x, y0 = y < 0 ? 0 : y;
                long x1 = x + p > RB_SCREEN_W ? RB_SCREEN_W : x + p;
                long y1 = y + q > RB_SCREEN_H ? RB_SCREEN_H : y + q;
                ref_fill(x0, y0, x1 - x0, y1 - y0, screen_pixel);
            }
        }
        if (memcmp(a, ref_screen, sizeof a) != 0) {
            printf("FAIL drawing %s(%ld, %ld, %ld, %ld)\n",
                   kind == 0 ? "line" : kind == 1 ? "rect" : "fill", x, y, p, q);
            return 0;
        }
    }
    /* Ends at the very edges of the int32_t range. This line steps from
       row 0 to row 1 halfway, at x = -0.5, so the screen shows row 1. */
    memset(a, 0, sizeof a);
    rb_line_buffer(a, -2147483647 - 1, 0, 2147483647, 1);
    for (i = 0; i < RB_SCREEN_W; i++)
        if (a[i] != 2) { printf("FAIL the longest line is not all in row 1 (x = %d)\n", i); return 0; }
    memset(a, 0, sizeof a);
    rb_fill_rect(a, -2147483647 - 1, -2147483647 - 1, 2147483647, 2147483647, 1);
    rb_rect_buffer(a, 2147483647, 2147483647, 2147483647, 2147483647);
    for (i = 0; i < 1024; i++)
        if (a[i]) { printf("FAIL a fill or rect that ends before the screen drew\n"); return 0; }
    return 1;
}

/* At the end of the whole numbers, where pixels stop counting (spec,
   Built-ins: Shapes). Worked out by hand. */
static rb_shape shape(uint8_t kind, int32_t a, int32_t b, int32_t c, int32_t d)
{
    rb_shape s;
    s.kind = kind; s.a = a; s.b = b; s.c = c; s.d = d; s.img = 0; s.frame = 0;
    return s;
}

static int edges(void)
{
    static const uint8_t late[] = { 2, 1, 0, 1 };   /* 2 x 1, left pixel unlit */
    rb_shape r = shape(RB_SH_RECT, 2147483640, 0, 100, 3);
    rb_shape f = shape(RB_SH_FILL, 2147483640, 0, 100, 3);
    rb_shape p = shape(RB_SH_PIXEL, 2147483647, 1, 0, 0);
    rb_shape d = shape(RB_SH_DISC, 2147483647, 0, 5, 0);
    rb_shape g = shape(RB_SH_FILL, 2147483647, -1, 1, 3);
    rb_shape tall = shape(RB_SH_RECT, 2147483640, -5, 9, 20);
    rb_shape c = shape(RB_SH_CIRCLE, 2147483647, 1, 1, 0);
    rb_shape s = shape(RB_SH_DRAW, 2147483647, 0, 0, 0);
    s.img = late;
    if (rb_touches(&r, &p) || !rb_touches(&f, &p) || !rb_touches(&d, &g) ||
        rb_touches(&tall, &c) || !rb_onscreen(&s)) {
        printf("FAIL at the end of the whole numbers\n");
        return 0;
    }
    return 1;
}

int main(void)
{
    if (!edges()) return 1;
    make_sprites();
    if (!pairs(30000, 20)) return 1;
    if (!pairs(30000, 80)) return 1;
    if (!pairs(3000, 300)) return 1;
    if (!drawing(6000)) return 1;
    printf("rb_shapes: 63000 pairs of shapes and 6000 drawings match Arduboy2.\n");
    return 0;
}
