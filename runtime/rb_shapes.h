/* Shapes: touches and onscreen (spec, Built-ins: Shapes). Included once,
   by rb_common.c.

   Pixels count as far as whole numbers go, -2^31 .. 2^31 - 1 in each
   direction, so every coordinate here is an int32_t. A shape is prepared
   into its bounding box, cut to that range, and what its kind needs.
   Each kind can say at once whether it has a given pixel (sh_has).
   touches then picks, for the pair of kinds, a way that visits few
   pixels:
   - a fill (or one edge of a rect) against anything: does the other
     shape have a pixel in the box? (sh_in_box);
   - a line against a pixel, circle, disc or sprite: walk the line inside
     the other's box, at most 511 steps;
   - circles, discs and sprites: walk the circle outline, or the
     sprite's pixels, and ask the other shape. Two discs meet exactly
     when one's outline meets the other disc or one holds the other's
     centre, because a disc's outline holds all of its edge pixels;
   - two lines: halve one while the other still reaches the box of its
     pixels there (sh_lines). This is the one case without a fixed
     bound: lines running side by side for a long way take long.
   tests/runtime/test_shapes.c checks all of it against pixels drawn by
   copies of Arduboy2's routines. The interpreter's version is
   interp/shapes.pl.

   The helpers are kept out of line (RB_SH): 32-bit code is large on the
   AVR, and inlining them would copy it. And ruleboy build writes
   RB_SH_KINDS, a bit for each kind of shape the game uses, into
   rb_config.h: the code for the other kinds is left out (RB_SH_USES is
   a constant, so the compiler drops those branches). */

#ifndef RB_SHAPES_H
#define RB_SHAPES_H

#include "rb_platform.h"
#include "rb_draw.h"

#ifndef RB_SH_KINDS
#define RB_SH_KINDS 0x7F        /* every kind, for the tests and editors */
#endif
#define RB_SH_USES(k) ((RB_SH_KINDS >> (k)) & 1)
#define RB_SH_ROUND (RB_SH_USES(RB_SH_CIRCLE) || RB_SH_USES(RB_SH_DISC))

#define RB_SH static __attribute__((noinline))

typedef struct { int32_t x0, y0, x1, y1; } sh_box;   /* inclusive */

typedef struct {
    uint8_t kind;
    sh_box box;                 /* x0 > x1 when the shape has no pixels */
    union {
        rb_line_t line;
        struct { int32_t x, y; int16_t r; } c;            /* circle, disc */
        struct { const uint8_t *img; uint8_t w, h, pages, frame; } s;
        struct { uint8_t right, bottom; } e;  /* rect: are those edges in range? */
    } u;
} sh;

/* v + d, and whether it is in the int32_t range. */
static bool sh_add(int32_t v, int32_t d, int32_t *out)
{
    return !__builtin_add_overflow(v, d, out);
}

/* The last of n >= 1 pixels from v, cut to the range. */
static int32_t sh_last(int32_t v, int32_t n, bool *whole)
{
    int32_t r;
    *whole = sh_add(v, n - 1, &r);
    return *whole ? r : INT32_MAX;
}

static int32_t sh_from(int32_t v, int16_t r)   /* v - r, cut to the range */
{
    int32_t out;
    return sh_add(v, -r, &out) ? out : INT32_MIN;
}

static int32_t sh_to(int32_t v, int16_t r)     /* v + r, cut to the range */
{
    int32_t out;
    return sh_add(v, r, &out) ? out : INT32_MAX;
}

RB_SH void sh_prep(const rb_shape *in, sh *o)
{
    bool right, bottom;
    o->kind = in->kind;
    o->box.x0 = in->a;
    o->box.y0 = in->b;
    switch (in->kind) {
    case RB_SH_PIXEL:
        o->box.x1 = in->a;
        o->box.y1 = in->b;
        return;
    case RB_SH_FILL:
    case RB_SH_RECT:
        if (!RB_SH_USES(RB_SH_FILL) && !RB_SH_USES(RB_SH_RECT)) return;
        if (in->c <= 0 || in->d <= 0) { o->box.x0 = 1; o->box.x1 = 0; return; }
        o->box.x1 = sh_last(in->a, in->c, &right);
        o->box.y1 = sh_last(in->b, in->d, &bottom);
        o->u.e.right = right;
        o->u.e.bottom = bottom;
        return;
    case RB_SH_LINE:
        if (!RB_SH_USES(RB_SH_LINE)) return;
        rb_line_init(&o->u.line, in->a, in->b, in->c, in->d);
        if (in->c < in->a) { o->box.x0 = in->c; o->box.x1 = in->a; } else o->box.x1 = in->c;
        if (in->d < in->b) { o->box.y0 = in->d; o->box.y1 = in->b; } else o->box.y1 = in->d;
        return;
    case RB_SH_CIRCLE:
    case RB_SH_DISC: {
        int16_t r = in->c > 255 ? 255 : (int16_t)in->c;
        if (!RB_SH_ROUND) return;
        if (in->c < 0) { o->box.x0 = 1; o->box.x1 = 0; return; }
        o->u.c.x = in->a; o->u.c.y = in->b; o->u.c.r = r;
        o->box.x0 = sh_from(in->a, r); o->box.x1 = sh_to(in->a, r);
        o->box.y0 = sh_from(in->b, r); o->box.y1 = sh_to(in->b, r);
        return;
    }
    default: {                  /* RB_SH_DRAW */
        uint8_t w, h;
        if (!RB_SH_USES(RB_SH_DRAW)) return;
        w = pgm_read_byte(in->img); h = pgm_read_byte(in->img + 1);
        o->u.s.img = in->img; o->u.s.w = w; o->u.s.h = h;
        o->u.s.pages = (uint8_t)((h + 7) / 8); o->u.s.frame = in->frame;
        o->box.x1 = sh_last(in->a, w, &right);
        o->box.y1 = sh_last(in->b, h, &bottom);
        return;
    }
    }
}

static bool sh_empty(const sh *s) { return s->box.x0 > s->box.x1 || s->box.y0 > s->box.y1; }

RB_SH bool sh_in(const sh_box *b, int32_t x, int32_t y)
{
    return x >= b->x0 && x <= b->x1 && y >= b->y0 && y <= b->y1;
}

RB_SH bool sh_meet(const sh_box *p, const sh_box *q, sh_box *out)
{
    out->x0 = p->x0 > q->x0 ? p->x0 : q->x0;
    out->y0 = p->y0 > q->y0 ? p->y0 : q->y0;
    out->x1 = p->x1 < q->x1 ? p->x1 : q->x1;
    out->y1 = p->y1 < q->y1 ? p->y1 : q->y1;
    return out->x0 <= out->x1 && out->y0 <= out->y1;
}

/* Sprite pixel (cx, cy), inside the sprite, lit in its frame? */
RB_SH bool sh_lit(const sh *s, uint8_t cx, uint8_t cy)
{
    const uint8_t *p = s->u.s.img + 2 +
        ((uint16_t)s->u.s.frame * s->u.s.pages + (cy >> 3)) * s->u.s.w + cx;
    return (pgm_read_byte(p) >> (cy & 7)) & 1;
}

/* Is the column a, row b (|a|, |b| <= r) on the midpoint circle of
   radius r >= 1? drawCircle's pixel in column a, where it walks by
   columns, is the b with b(b - 1) < r² - a² <= b(b + 1), and it walks
   column a only if a == 0 or (a - 1)² + a(a - 1) < r²; the other octants
   are the same with a and b swapped. Checked for every radius. */
static bool sh_octant(int32_t a, int32_t b, int32_t rr)
{
    int32_t rest = rr - a * a;
    return (a == 0 || (a - 1) * (a - 1) + a * (a - 1) < rr) &&
           b * (b - 1) < rest && rest <= b * (b + 1);
}

RB_SH bool sh_has(const sh *s, int32_t x, int32_t y)
{
    if (!sh_in(&s->box, x, y)) return false;
    switch (s->kind) {
    case RB_SH_PIXEL:
    case RB_SH_FILL:
        return true;
    case RB_SH_RECT:
        return RB_SH_USES(RB_SH_RECT) &&
               (x == s->box.x0 || y == s->box.y0 ||
                (s->u.e.right && x == s->box.x1) || (s->u.e.bottom && y == s->box.y1));
    case RB_SH_LINE: {
        const rb_line_t *l = &s->u.line;
        int32_t m = l->steep ? y : x, n = l->steep ? x : y;
        if (!RB_SH_USES(RB_SH_LINE)) return false;
        return n == rb_line_minor(l, (uint32_t)m - (uint32_t)l->m0);
    }
    case RB_SH_CIRCLE:
    case RB_SH_DISC: {
        /* inside the box, so these are at most 255 */
        int32_t a = (int32_t)rb_gap(x, s->u.c.x), b = (int32_t)rb_gap(y, s->u.c.y);
        int32_t r = s->u.c.r, rr = r * r;
        if (!RB_SH_ROUND) return false;
        if (r == 0) return true;
        if (s->kind == RB_SH_DISC) return a * a + b * b - (a > b ? a : b) < rr;
        return sh_octant(a, b, rr) || sh_octant(b, a, rr);
    }
    default:
        return RB_SH_USES(RB_SH_DRAW) &&
               sh_lit(s, (uint8_t)(x - s->box.x0), (uint8_t)(y - s->box.y0));
    }
}

/* Does pixel (x, y) of a walk count: inside box b and, unless other is
   0, a pixel of other too? */
static bool sh_counts(const sh_box *b, const sh *other, int32_t x, int32_t y)
{
    return sh_in(b, x, y) && (!other || sh_has(other, x, y));
}

/* Walk the pixels of s inside box b (s a line, circle, disc outline or
   sprite): true at the first one that counts. A disc is walked as its
   outline. */
RB_SH bool sh_walk(const sh *s, const sh_box *b, const sh *other)
{
    if (RB_SH_USES(RB_SH_LINE) && s->kind == RB_SH_LINE) {
        const rb_line_t *l = &s->u.line;
        int32_t bm0 = l->steep ? b->y0 : b->x0, bm1 = l->steep ? b->y1 : b->x1;
        int32_t lo = l->m0 > bm0 ? l->m0 : bm0, hi = l->m1 < bm1 ? l->m1 : bm1, m, n;
        uint32_t i, k, err;
        if (lo > hi) return false;
        i = (uint32_t)lo - (uint32_t)l->m0;
        k = rb_line_k(l, i);
        err = rb_line_err(l, i, k);
        n = rb_line_at(l, k);
        for (m = lo; ; m++) {
            if (sh_counts(b, other, l->steep ? n : m, l->steep ? m : n)) return true;
            if (m == hi) return false;
            rb_line_next(l, &err, &n);
        }
    }
    if (RB_SH_USES(RB_SH_DRAW) && s->kind == RB_SH_DRAW) {
        uint8_t cx, cy;
        uint8_t cx0 = (uint8_t)(b->x0 - s->box.x0), cx1 = (uint8_t)(b->x1 - s->box.x0);
        uint8_t cy0 = (uint8_t)(b->y0 - s->box.y0), cy1 = (uint8_t)(b->y1 - s->box.y0);
        for (cy = cy0; cy <= cy1; cy++)
            for (cx = cx0; cx <= cx1; cx++)
                if (sh_lit(s, cx, cy) &&
                    (!other || sh_has(other, s->box.x0 + cx, s->box.y0 + cy)))
                    return true;
        return false;
    }
    {   /* circle, or a disc's outline: drawCircle's walk, 8 octants */
        int16_t r = s->u.c.r, f = (int16_t)(1 - r), ddx = 1, ddy = (int16_t)(-2 * r), x = 0, y = r;
        uint8_t j;
        if (!RB_SH_ROUND) return false;
        for (;;) {
            for (j = 0; j < 8; j++) {
                int16_t u = j & 4 ? y : x, v = j & 4 ? x : y;
                int32_t px, py;
                if (j & 1) u = (int16_t)-u;
                if (j & 2) v = (int16_t)-v;
                if (sh_add(s->u.c.x, u, &px) && sh_add(s->u.c.y, v, &py) &&
                    sh_counts(b, other, px, py))
                    return true;
            }
            if (x >= y) return false;
            if (f >= 0) { y--; ddy = (int16_t)(ddy + 2); f = (int16_t)(f + ddy); }
            x++; ddx = (int16_t)(ddx + 2); f = (int16_t)(f + ddx);
        }
    }
}

/* Does s have a pixel inside box b, which lies within s's box? */
RB_SH bool sh_in_box(const sh *s, const sh_box *b)
{
    switch (s->kind) {
    case RB_SH_PIXEL:
    case RB_SH_FILL:
        return true;
    case RB_SH_RECT:
        return RB_SH_USES(RB_SH_RECT) &&
               (b->x0 == s->box.x0 || b->y0 == s->box.y0 ||
                (s->u.e.right && b->x1 == s->box.x1) || (s->u.e.bottom && b->y1 == s->box.y1));
    case RB_SH_LINE: {
        /* The minor coordinate changes by at most 1 a step, so over the
           box's columns (rows) it takes every value between its ends. */
        const rb_line_t *l = &s->u.line;
        int32_t bm0 = l->steep ? b->y0 : b->x0, bm1 = l->steep ? b->y1 : b->x1;
        int32_t bn0 = l->steep ? b->x0 : b->y0, bn1 = l->steep ? b->x1 : b->y1;
        int32_t lo = l->m0 > bm0 ? l->m0 : bm0, hi = l->m1 < bm1 ? l->m1 : bm1, p, q;
        if (!RB_SH_USES(RB_SH_LINE) || lo > hi) return false;
        p = rb_line_minor(l, (uint32_t)lo - (uint32_t)l->m0);
        q = rb_line_minor(l, (uint32_t)hi - (uint32_t)l->m0);
        return (p < q ? p : q) <= bn1 && (p < q ? q : p) >= bn0;
    }
    case RB_SH_DISC: {
        /* A disc only grows towards its centre, so try the box's pixel
           nearest the centre. */
        int32_t x = s->u.c.x < b->x0 ? b->x0 : s->u.c.x > b->x1 ? b->x1 : s->u.c.x;
        int32_t y = s->u.c.y < b->y0 ? b->y0 : s->u.c.y > b->y1 ? b->y1 : s->u.c.y;
        return RB_SH_USES(RB_SH_DISC) && sh_has(s, x, y);
    }
    default:                    /* circle, sprite */
        return sh_walk(s, b, 0);
    }
}

/* Line s's pixels for main indices i0 .. i1: does t reach their box? */
RB_SH bool sh_part_hit(const sh *s, uint32_t i0, uint32_t i1, const sh *t, sh_box *both)
{
    const rb_line_t *l = &s->u.line;
    int32_t p = rb_line_minor(l, i0), q = rb_line_minor(l, i1);
    int32_t m0 = (int32_t)((uint32_t)l->m0 + i0), m1 = (int32_t)((uint32_t)l->m0 + i1);
    int32_t n0 = p < q ? p : q, n1 = p < q ? q : p;
    sh_box part;
    if (l->steep) { part.x0 = n0; part.x1 = n1; part.y0 = m0; part.y1 = m1; }
    else { part.x0 = m0; part.x1 = m1; part.y0 = n0; part.y1 = n1; }
    return sh_meet(&part, &t->box, both) && sh_in_box(t, both);
}

/* Two lines, within box b. Line s's main indices inside b are split in
   halves while line t still reaches the box of s's pixels there, down to
   16 pixels, which are walked. This walks an implicit binary tree
   without a stack: a part of 2^e indices starts at a multiple of 2^e. */
RB_SH bool sh_lines(const sh *s, const sh *t, const sh_box *b)
{
    const rb_line_t *l = &s->u.line;
    int32_t bm0 = l->steep ? b->y0 : b->x0, bm1 = l->steep ? b->y1 : b->x1;
    int32_t lo = l->m0 > bm0 ? l->m0 : bm0, hi = l->m1 < bm1 ? l->m1 : bm1;
    uint32_t base, last, pos = 0;
    uint8_t e, top = 0;
    if (lo > hi) return false;
    base = (uint32_t)lo - (uint32_t)l->m0;
    last = (uint32_t)hi - (uint32_t)lo;
    while (top < 32 && last >> top) top++;
    e = top;
    for (;;) {
        uint32_t span = e >= 32 ? 0xFFFFFFFFu : (1u << e) - 1;
        uint32_t end = span > last - pos ? last : pos + span;
        sh_box both;
        if (sh_part_hit(s, base + pos, base + end, t, &both)) {
            if (e > 4) { e--; continue; }
            if (sh_walk(s, &both, t)) return true;
        }
        if (end == last) return false;
        pos = end + 1;
        while (e < top && (pos & ((e + 1 >= 32) ? 0xFFFFFFFFu : (1u << (e + 1)) - 1)) == 0) e++;
    }
}

/* The order of kinds: each pair is handled by the lower one. */
static uint8_t sh_rank(uint8_t kind)
{
    /* fill, rect, pixel, line, circle, disc, sprite */
    return kind == RB_SH_FILL ? 0 : kind == RB_SH_RECT ? 1 : kind == RB_SH_PIXEL ? 2 :
           kind == RB_SH_LINE ? 3 : kind;   /* circle 4, disc 5, sprite 6 already */
}

RB_SH bool sh_touch(const sh *s, const sh *t)
{
    sh_box b;
    if (sh_empty(s) || sh_empty(t) || !sh_meet(&s->box, &t->box, &b)) return false;
    if (sh_rank(s->kind) > sh_rank(t->kind)) { const sh *u = s; s = t; t = u; }
    switch (s->kind) {
    case RB_SH_FILL:
        return RB_SH_USES(RB_SH_FILL) && sh_in_box(t, &b);
    case RB_SH_RECT: {
        /* its edges in range, each a fill */
        sh_box e, m;
        uint8_t j;
        if (!RB_SH_USES(RB_SH_RECT)) return false;
        for (j = 0; j < 4; j++) {
            e = s->box;
            if (j == 0) e.y1 = s->box.y0;
            else if (j == 1) e.x1 = s->box.x0;
            else if (j == 2) { if (!s->u.e.bottom) continue; e.y0 = s->box.y1; }
            else { if (!s->u.e.right) continue; e.x0 = s->box.x1; }
            if (sh_meet(&e, &b, &m) && sh_in_box(t, &m)) return true;
        }
        return false;
    }
    case RB_SH_PIXEL:
        return RB_SH_USES(RB_SH_PIXEL) && sh_has(t, s->box.x0, s->box.y0);
    case RB_SH_LINE:
        if (!RB_SH_USES(RB_SH_LINE)) return false;
        return t->kind == RB_SH_LINE ? sh_lines(s, t, &b) : sh_walk(s, &b, t);
    case RB_SH_DISC:
        if (!RB_SH_USES(RB_SH_DISC)) return false;
        if (t->kind == RB_SH_DISC)
            return sh_walk(s, &b, t) || sh_has(s, t->u.c.x, t->u.c.y);
        return sh_walk(t, &b, s);           /* t is a sprite */
    default:                                /* circle, sprite */
        return sh_walk(s, &b, t);
    }
}

int32_t rb_touches(const rb_shape *s, const rb_shape *t)
{
    sh a, b;
    sh_prep(s, &a);
    sh_prep(t, &b);
    return sh_touch(&a, &b);
}

int32_t rb_onscreen(const rb_shape *s)
{
    sh_box screen, in;          /* set field by field: a table would take RAM on the AVR */
    sh a;
    screen.x0 = 0; screen.y0 = 0; screen.x1 = RB_SCREEN_W - 1; screen.y1 = RB_SCREEN_H - 1;
    sh_prep(s, &a);
    if (sh_empty(&a)) return 1;
    if (sh_meet(&a.box, &screen, &in) && in.x0 == a.box.x0 && in.y0 == a.box.y0 &&
        in.x1 == a.box.x1 && in.y1 == a.box.y1)
        return 1;
    if (!RB_SH_USES(RB_SH_DRAW) || a.kind != RB_SH_DRAW) return 0;   /* the box's edges are its pixels */
    {   /* a sprite: any lit pixel (in range, so inside its box) off the screen? */
        uint8_t cx, cy, w = (uint8_t)(a.box.x1 - a.box.x0), h = (uint8_t)(a.box.y1 - a.box.y0);
        for (cy = 0; cy <= h; cy++)
            for (cx = 0; cx <= w; cx++)
                if (sh_lit(&a, cx, cy) && !sh_in(&screen, a.box.x0 + cx, a.box.y0 + cy))
                    return 0;
        return 1;
    }
}

/* No pixel of s on the screen: none inside the part of its box that is
   on the screen. A shape with no pixels is both onscreen and offscreen. */
int32_t rb_offscreen(const rb_shape *s)
{
    sh_box screen, in;
    sh a;
    screen.x0 = 0; screen.y0 = 0; screen.x1 = RB_SCREEN_W - 1; screen.y1 = RB_SCREEN_H - 1;
    sh_prep(s, &a);
    if (sh_empty(&a) || !sh_meet(&a.box, &screen, &in)) return 1;
    return !sh_in_box(&a, &in);
}

#endif
