/* Circles and discs into a page-ordered screen buffer.

   Spec: docs/spec.md, Built-ins (Actions). The pixels are those of
   Arduboy2's drawCircle and fillCircle (the midpoint algorithm), which
   this reproduces for every radius up to 255; Arduboy2's own routines
   break above 127, where 2r + 1 no longer fits their uint8_t height.
   A disc is drawn as vertical spans through rb_fill_buffer, a byte per
   page, instead of pixel by pixel.

   The caller clamps the centre to about +-384 (rb_near16) and the radius
   to 0..255 (rb_radius); with those, every coordinate fits in int16_t
   and a circle centred off screen stays off screen.
   tests/runtime/test_circle.c checks both against copies of Arduboy2. */

#ifndef RB_CIRCLE_H
#define RB_CIRCLE_H

#include <stdint.h>
#include "rb_fill.h"

/* The radius as the spec defines it: -1 for "draw nothing", else 0..255. */
static inline int16_t rb_radius(int32_t r)
{
    if (r < 0) return -1;
    return (int16_t)(r > 255 ? 255 : r);
}

static inline void rb_circle_pixel(uint8_t *buf, int16_t x, int16_t y)
{
    if (x < 0 || x >= RB_SCREEN_W || y < 0 || y >= RB_SCREEN_H) return;
    buf[(y >> 3) * RB_SCREEN_W + x] |= (uint8_t)(1u << (y & 7));
}

/* Column x, rows y .. y + h - 1, white. */
static inline void rb_circle_span(uint8_t *buf, int16_t x, int16_t y, int16_t h)
{
    int16_t y1 = (int16_t)(y + h);
    if (x < 0 || x >= RB_SCREEN_W) return;
    if (y < 0) y = 0;
    if (y1 > RB_SCREEN_H) y1 = RB_SCREEN_H;
    if (y < y1) rb_fill_buffer(buf, (uint8_t)x, (uint8_t)y, (uint8_t)(x + 1), (uint8_t)y1, 1);
}

static inline void rb_circle_buffer(uint8_t *buf, int16_t x0, int16_t y0, int16_t r)
{
    int16_t f, ddx = 1, ddy, x = 0, y = r;
    if (r < 0) return;
    f = (int16_t)(1 - r);
    ddy = (int16_t)(-2 * r);
    rb_circle_pixel(buf, x0, (int16_t)(y0 + r));
    rb_circle_pixel(buf, x0, (int16_t)(y0 - r));
    rb_circle_pixel(buf, (int16_t)(x0 + r), y0);
    rb_circle_pixel(buf, (int16_t)(x0 - r), y0);
    while (x < y) {
        if (f >= 0) { y--; ddy = (int16_t)(ddy + 2); f = (int16_t)(f + ddy); }
        x++; ddx = (int16_t)(ddx + 2); f = (int16_t)(f + ddx);
        rb_circle_pixel(buf, (int16_t)(x0 + x), (int16_t)(y0 + y));
        rb_circle_pixel(buf, (int16_t)(x0 - x), (int16_t)(y0 + y));
        rb_circle_pixel(buf, (int16_t)(x0 + x), (int16_t)(y0 - y));
        rb_circle_pixel(buf, (int16_t)(x0 - x), (int16_t)(y0 - y));
        rb_circle_pixel(buf, (int16_t)(x0 + y), (int16_t)(y0 + x));
        rb_circle_pixel(buf, (int16_t)(x0 - y), (int16_t)(y0 + x));
        rb_circle_pixel(buf, (int16_t)(x0 + y), (int16_t)(y0 - x));
        rb_circle_pixel(buf, (int16_t)(x0 - y), (int16_t)(y0 - x));
    }
}

static inline void rb_disc_buffer(uint8_t *buf, int16_t x0, int16_t y0, int16_t r)
{
    int16_t f, ddx = 1, ddy, x = 0, y = r;
    if (r < 0) return;
    f = (int16_t)(1 - r);
    ddy = (int16_t)(-2 * r);
    rb_circle_span(buf, x0, (int16_t)(y0 - r), (int16_t)(2 * r + 1));
    while (x < y) {
        if (f >= 0) { y--; ddy = (int16_t)(ddy + 2); f = (int16_t)(f + ddy); }
        x++; ddx = (int16_t)(ddx + 2); f = (int16_t)(f + ddx);
        rb_circle_span(buf, (int16_t)(x0 + x), (int16_t)(y0 - y), (int16_t)(2 * y + 1));
        rb_circle_span(buf, (int16_t)(x0 + y), (int16_t)(y0 - x), (int16_t)(2 * x + 1));
        rb_circle_span(buf, (int16_t)(x0 - x), (int16_t)(y0 - y), (int16_t)(2 * y + 1));
        rb_circle_span(buf, (int16_t)(x0 - y), (int16_t)(y0 - x), (int16_t)(2 * x + 1));
    }
}

#endif
