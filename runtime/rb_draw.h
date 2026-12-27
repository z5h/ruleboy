/* Clipping and lines, shared by the platforms, so the device and the web
   runner light exactly the same pixels: those of each shape (spec,
   Built-ins: Shapes) that are on the screen.

   Coordinates arrive as int32_t and are used exactly, however far off
   the screen. A line is set up once (rb_line_init, also used by the
   shape tests in rb_common.c), and then only its columns or rows on the
   screen are visited, so a long line costs no more than a short one. */

#ifndef RB_DRAW_H
#define RB_DRAW_H

#include <stdint.h>
#ifndef __cplusplus
#include <stdbool.h>
#endif
#include "rb_fill.h"

/* A coordinate far enough off screen to stay off screen as an int16_t
   (sprites and text are at most 128 pixels wide, circles 511). */
static inline int16_t rb_near16(int32_t v)
{
    return (int16_t)(v < -256 ? -256 : v > 384 ? 384 : v);
}

/* One axis of a rectangle, start v and length n > 0, cut to 0 .. size:
   false if nothing is left. Exact, without 64-bit arithmetic: when
   v < size, size - v fits in a uint32_t. */
static inline bool rb_clip_axis(int32_t v, int32_t n, int32_t size,
                                int32_t *lo, int32_t *hi)
{
    uint32_t room;
    if (v >= size) return false;
    room = (uint32_t)size - (uint32_t)v;
    *hi = (uint32_t)n >= room ? size : v + n;
    if (*hi <= 0) return false;
    *lo = v < 0 ? 0 : v;
    return true;
}

/* fill(x, y, w, h) on the screen: set (white) or clear its pixels. */
static inline void rb_fill_rect(uint8_t *buf, int32_t x, int32_t y,
                                int32_t w, int32_t h, uint8_t white)
{
    int32_t x0, x1, y0, y1;
    if (w <= 0 || h <= 0) return;
    if (!rb_clip_axis(x, w, RB_SCREEN_W, &x0, &x1)) return;
    if (!rb_clip_axis(y, h, RB_SCREEN_H, &y0, &y1)) return;
    rb_fill_buffer(buf, (uint8_t)x0, (uint8_t)y0, (uint8_t)x1, (uint8_t)y1, white);
}

/* rect(x, y, w, h): the four edges of the filled rectangle, each a fill
   one pixel thick. An edge past the int32_t range is off screen. */
static inline void rb_rect_buffer(uint8_t *buf, int32_t x, int32_t y, int32_t w, int32_t h)
{
    if (w <= 0 || h <= 0) return;
    rb_fill_rect(buf, x, y, w, 1, 1);
    rb_fill_rect(buf, x, y, 1, h, 1);
    if (h > 1 && y <= INT32_MAX - (h - 1)) rb_fill_rect(buf, x, y + h - 1, w, 1, 1);
    if (w > 1 && x <= INT32_MAX - (w - 1)) rb_fill_rect(buf, x + w - 1, y, 1, h, 1);
}

/* A line as Arduboy2's drawLine walks it: along its main axis (x, or y
   for a steep line) from the end with the smaller main coordinate m0 to
   m1, with the minor coordinate starting at n0 and moving by s.

   The ends are int32_t and every point of the line lies between them,
   so only differences need more: they fit in a uint32_t, and only the
   product i * dn in rb_line_k needs 64 bits (64-bit code is large on
   the AVR). */
typedef struct {
    int32_t m0, m1, n0;
    uint32_t dm, dn;    /* m1 - m0, and how far the minor coordinate moves */
    int8_t s;
    uint8_t steep;
} rb_line_t;

static inline uint32_t rb_gap(int32_t a, int32_t b)   /* |a - b|, exactly */
{
    return a > b ? (uint32_t)a - (uint32_t)b : (uint32_t)b - (uint32_t)a;
}

static inline void rb_line_init(rb_line_t *l, int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    int32_t t;
    l->steep = rb_gap(y1, y2) > rb_gap(x1, x2);
    if (l->steep) { t = x1; x1 = y1; y1 = t; t = x2; x2 = y2; y2 = t; }
    if (x1 > x2) { t = x1; x1 = x2; x2 = t; t = y1; y1 = y2; y2 = t; }
    l->m0 = x1;
    l->m1 = x2;
    l->n0 = y1;
    l->dm = rb_gap(x1, x2);
    l->dn = rb_gap(y1, y2);
    l->s = y1 < y2 ? 1 : -1;
}

/* How many steps the minor coordinate has moved at main index i
   (0 <= i <= dm): ceil((i * dn - dm / 2) / dm), or 0 if that is not
   positive. drawLine's error term starts at dm / 2 and loses dn per
   column, gaining dm at each step, which comes to this. */
static inline uint32_t rb_line_k(const rb_line_t *l, uint32_t i)
{
    uint64_t num = (uint64_t)i * l->dn;
    uint32_t hi = (uint32_t)(num >> 32), lo = (uint32_t)num, h = l->dm / 2, q = 0, r;
    uint8_t bit;
    if (hi == 0 && lo <= h) return 0;
    if (lo < h) hi--;
    lo -= h;
    /* (hi, lo) / dm by shifting and subtracting, in 32-bit steps. The
       quotient is at most dn, so hi < dm and it fits in 32 bits. */
    r = hi;
    for (bit = 0; bit < 32; bit++) {
        uint32_t top = r >> 31;
        r = r << 1 | lo >> 31;
        lo <<= 1;
        q <<= 1;
        if (top || r >= l->dm) { r -= l->dm; q |= 1; }
    }
    return q + (r != 0);
}

/* The minor coordinate after k steps. */
static inline int32_t rb_line_at(const rb_line_t *l, uint32_t k)
{
    return (int32_t)(l->s > 0 ? (uint32_t)l->n0 + k : (uint32_t)l->n0 - k);
}

static inline int32_t rb_line_minor(const rb_line_t *l, uint32_t i)
{
    return rb_line_at(l, rb_line_k(l, i));
}

/* The walk's error term at main index i, where k = rb_line_k(l, i):
   dm / 2 - i * dn + k * dm. It is always 0 .. dm - 1, so working modulo
   2^32 gives it exactly. */
static inline uint32_t rb_line_err(const rb_line_t *l, uint32_t i, uint32_t k)
{
    return l->dm / 2 + k * l->dm - i * l->dn;
}

/* One step along the main axis: drawLine's err -= dn, and if that is
   negative, a step of the minor coordinate n and err += dm. */
static inline void rb_line_next(const rb_line_t *l, uint32_t *err, int32_t *n)
{
    if (*err < l->dn) { *err += l->dm - l->dn; *n += l->s; }
    else *err -= l->dn;
}

/* line(x1, y1, x2, y2) on the screen: only the columns (rows, if steep)
   that are on the screen are visited. */
static inline void rb_line_buffer(uint8_t *buf, int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    rb_line_t l;
    int16_t m, lo, hi, mmax, nmax;
    int32_t n;
    uint32_t i, k, err;
    rb_line_init(&l, x1, y1, x2, y2);
    mmax = l.steep ? RB_SCREEN_H - 1 : RB_SCREEN_W - 1;
    nmax = l.steep ? RB_SCREEN_W - 1 : RB_SCREEN_H - 1;
    if (l.m1 < 0 || l.m0 > mmax) return;
    lo = (int16_t)(l.m0 < 0 ? 0 : l.m0);
    hi = (int16_t)(l.m1 > mmax ? mmax : l.m1);
    i = (uint32_t)lo - (uint32_t)l.m0;
    k = rb_line_k(&l, i);
    err = rb_line_err(&l, i, k);
    n = rb_line_at(&l, k);
    for (m = lo; ; m++) {
        if (n >= 0 && n <= nmax) {
            uint8_t x = (uint8_t)(l.steep ? n : m), y = (uint8_t)(l.steep ? m : n);
            buf[(y >> 3) * RB_SCREEN_W + x] |= (uint8_t)(1u << (y & 7));
        }
        if (m == hi) break;
        rb_line_next(&l, &err, &n);
    }
}

#endif
