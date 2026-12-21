/* Clipping shared by the platforms, so the device and the web runner
   clip every drawing action the same way (spec, Built-ins: Actions:
   anything off screen is clipped).

   Coordinates arrive as int32_t. rb_far keeps clipping arithmetic in
   int32_t (products of two coordinates) without 64-bit code, which is
   large on AVR; only geometry more than 16000 pixels off screen is
   distorted. */

#ifndef RB_DRAW_H
#define RB_DRAW_H

#include <stdint.h>
#ifndef __cplusplus
#include <stdbool.h>
#endif
#include "rb_fill.h"

/* A coordinate far enough off screen to stay off screen as an int16_t
   (sprites and text are at most 128 pixels wide). */
static inline int16_t rb_near16(int32_t v)
{
    return (int16_t)(v < -256 ? -256 : v > 384 ? 384 : v);
}

static inline int32_t rb_far(int32_t v)
{
    return v < -16384 ? -16384 : v > 16384 ? 16384 : v;
}

/* The rectangle (x, y, w, h) cut to the screen; false if nothing is left. */
static inline bool rb_clip_rect(int32_t *x, int32_t *y, int32_t *w, int32_t *h)
{
    int32_t x0 = rb_far(*x), y0 = rb_far(*y), x1, y1;
    if (*w <= 0 || *h <= 0) return false;
    x1 = x0 + rb_far(*w);
    y1 = y0 + rb_far(*h);
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > RB_SCREEN_W) x1 = RB_SCREEN_W;
    if (y1 > RB_SCREEN_H) y1 = RB_SCREEN_H;
    if (x0 >= x1 || y0 >= y1) return false;
    *x = x0; *y = y0; *w = x1 - x0; *h = y1 - y0;
    return true;
}

/* Cohen-Sutherland: the part of a line on screen; false if none. */
static inline uint8_t rb_outcode(int32_t x, int32_t y)
{
    uint8_t c = 0;
    if (x < 0) c |= 1; else if (x > RB_SCREEN_W - 1) c |= 2;
    if (y < 0) c |= 4; else if (y > RB_SCREEN_H - 1) c |= 8;
    return c;
}

static inline bool rb_clip_line(int32_t *x1, int32_t *y1, int32_t *x2, int32_t *y2)
{
    int32_t ax = rb_far(*x1), ay = rb_far(*y1), bx = rb_far(*x2), by = rb_far(*y2);
    uint8_t ca = rb_outcode(ax, ay), cb = rb_outcode(bx, by);
    for (;;) {
        uint8_t c;
        int32_t x, y;
        if (!(ca | cb)) break;
        if (ca & cb) return false;
        c = ca ? ca : cb;
        if (c & 8) { x = ax + (bx - ax) * (RB_SCREEN_H - 1 - ay) / (by - ay); y = RB_SCREEN_H - 1; }
        else if (c & 4) { x = ax + (bx - ax) * (0 - ay) / (by - ay); y = 0; }
        else if (c & 2) { y = ay + (by - ay) * (RB_SCREEN_W - 1 - ax) / (bx - ax); x = RB_SCREEN_W - 1; }
        else { y = ay + (by - ay) * (0 - ax) / (bx - ax); x = 0; }
        if (c == ca) { ax = x; ay = y; ca = rb_outcode(x, y); }
        else { bx = x; by = y; cb = rb_outcode(x, y); }
    }
    *x1 = ax; *y1 = ay; *x2 = bx; *y2 = by;
    return true;
}

/* The four corners of a rectangle outline, after rb_far; false if the
   rectangle is empty. Each edge is then drawn as a clipped line. */
static inline bool rb_rect_corners(int32_t *x, int32_t *y, int32_t w, int32_t h,
                                   int32_t *r, int32_t *b)
{
    if (w <= 0 || h <= 0) return false;
    *x = rb_far(*x); *y = rb_far(*y);
    *r = *x + rb_far(w) - 1;
    *b = *y + rb_far(h) - 1;
    return true;
}

#endif
