/* Ruleboy Arduboy platform: Arduboy2, Sprites and ArduboyTones.

   Plan: docs/implementation.md, "Arduboy (platform_arduboy.cpp)".
   Compiled only for the device (ARDUINO). Coordinates arrive as int32_t;
   anything off screen is clipped here (spec, Built-ins: Actions), so the
   library calls always get values in their own ranges.

   With RB_DEBUG (ruleboy build --debug), a set error flag blinks a 3x3
   marker in the top-right corner. With RB_PROFILE (ruleboy build
   --profile), the top-left corner shows the longest frame so far in
   microseconds, measured from the frame tick to just before display. */

#if defined(ARDUINO) && !defined(RB_PLATFORM_HEADLESS)

#include <Arduboy2.h>
#include <ArduboyTones.h>
#include "rb_platform.h"
#include "rb_fill.h"

static Arduboy2 arduboy;
static ArduboyTones tones(arduboy.audio.enabled);

void rb_plat_init(uint8_t fps)
{
    arduboy.begin();
    arduboy.setFrameRate(fps);
}

#ifdef RB_PROFILE
static uint32_t frame_start;    /* micros() when the frame began */
static uint32_t frame_worst;    /* the longest frame so far, before display */
#endif

bool rb_plat_frame_ready(void)
{
    if (!arduboy.nextFrame()) return false;
#ifdef RB_PROFILE
    frame_start = micros();
#endif
    return true;
}

/* Bit b is button b of the `button` enum: left right up down a b. */
uint8_t rb_plat_buttons(void)
{
    uint8_t s = arduboy.buttonsState(), m = 0;
    if (s & LEFT_BUTTON) m |= 1 << 0;
    if (s & RIGHT_BUTTON) m |= 1 << 1;
    if (s & UP_BUTTON) m |= 1 << 2;
    if (s & DOWN_BUTTON) m |= 1 << 3;
    if (s & A_BUTTON) m |= 1 << 4;
    if (s & B_BUTTON) m |= 1 << 5;
    return m;
}

uint16_t rb_plat_seed(void)
{
    return (uint16_t)arduboy.generateRandomSeed();
}

void rb_plat_clear(void)
{
    arduboy.clear();
}

void rb_plat_display(void)
{
#ifdef RB_PROFILE
    /* The frame's work so far: input events, every phase, all drawing.
       Compare it with the frame time, 1000000 / fps microseconds. */
    uint32_t busy = micros() - frame_start;
    if (busy > frame_worst) frame_worst = busy;
    arduboy.fillRect(0, 0, 31, 8, BLACK);
    arduboy.setCursor(0, 0);
    arduboy.print(frame_worst);
#endif
#ifdef RB_DEBUG
    if (rb_error_flag && (rb_frames / 8) % 2 == 0)
        arduboy.fillRect(WIDTH - 3, 0, 3, 3, WHITE);
#endif
    arduboy.display();
}

/* ---- Clipping ---- */

/* A coordinate far enough off screen to stay off screen as an int16_t. */
static int16_t near16(int32_t v)
{
    return (int16_t)(v < -256 ? -256 : v > 384 ? 384 : v);
}

/* Coordinates for clipping arithmetic: products of two stay in int32_t.
   Only geometry more than 16000 pixels off screen is distorted. */
static int32_t far(int32_t v)
{
    return v < -16384 ? -16384 : v > 16384 ? 16384 : v;
}

/* The rectangle (x, y, w, h) cut to the screen; false if nothing is left. */
static bool clip_rect(int32_t *x, int32_t *y, int32_t *w, int32_t *h)
{
    int32_t x0 = far(*x), y0 = far(*y), x1, y1;
    if (*w <= 0 || *h <= 0) return false;
    x1 = x0 + far(*w);
    y1 = y0 + far(*h);
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > WIDTH) x1 = WIDTH;
    if (y1 > HEIGHT) y1 = HEIGHT;
    if (x0 >= x1 || y0 >= y1) return false;
    *x = x0; *y = y0; *w = x1 - x0; *h = y1 - y0;
    return true;
}

/* Cohen-Sutherland: the part of a line on screen; false if none. */
static uint8_t outcode(int32_t x, int32_t y)
{
    uint8_t c = 0;
    if (x < 0) c |= 1; else if (x > WIDTH - 1) c |= 2;
    if (y < 0) c |= 4; else if (y > HEIGHT - 1) c |= 8;
    return c;
}

static bool clip_line(int32_t *x1, int32_t *y1, int32_t *x2, int32_t *y2)
{
    int32_t ax = far(*x1), ay = far(*y1), bx = far(*x2), by = far(*y2);
    uint8_t ca = outcode(ax, ay), cb = outcode(bx, by);
    for (;;) {
        if (!(ca | cb)) break;
        if (ca & cb) return false;
        uint8_t c = ca ? ca : cb;
        int32_t x, y;
        if (c & 8) { x = ax + (bx - ax) * (HEIGHT - 1 - ay) / (by - ay); y = HEIGHT - 1; }
        else if (c & 4) { x = ax + (bx - ax) * (0 - ay) / (by - ay); y = 0; }
        else if (c & 2) { y = ay + (by - ay) * (WIDTH - 1 - ax) / (bx - ax); x = WIDTH - 1; }
        else { y = ay + (by - ay) * (0 - ax) / (bx - ax); x = 0; }
        if (c == ca) { ax = x; ay = y; ca = outcode(x, y); }
        else { bx = x; by = y; cb = outcode(x, y); }
    }
    *x1 = ax; *y1 = ay; *x2 = bx; *y2 = by;
    return true;
}

/* ---- Drawing ---- */

void rb_draw_sprite(const uint8_t *img, uint8_t frame, int32_t x, int32_t y)
{
    Sprites::drawSelfMasked(near16(x), near16(y), img, frame);
}

/* Filled rectangles go straight into the screen buffer, a byte at a
   time (rb_fill.h): Arduboy2's fillRect draws pixel by pixel. */
void rb_fill(int32_t x, int32_t y, int32_t w, int32_t h)
{
    if (clip_rect(&x, &y, &w, &h))
        rb_fill_buffer(arduboy.getBuffer(), (uint8_t)x, (uint8_t)y,
                       (uint8_t)(x + w), (uint8_t)(y + h), 1);
}

void rb_erase(int32_t x, int32_t y, int32_t w, int32_t h)
{
    if (clip_rect(&x, &y, &w, &h))
        rb_fill_buffer(arduboy.getBuffer(), (uint8_t)x, (uint8_t)y,
                       (uint8_t)(x + w), (uint8_t)(y + h), 0);
}

/* The outline's four edges, each a clipped line. */
void rb_rect(int32_t x, int32_t y, int32_t w, int32_t h)
{
    if (w <= 0 || h <= 0) return;
    x = far(x); y = far(y);
    int32_t r = x + far(w) - 1, b = y + far(h) - 1;
    rb_line(x, y, r, y);
    rb_line(x, b, r, b);
    rb_line(x, y, x, b);
    rb_line(r, y, r, b);
}

void rb_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    if (clip_line(&x1, &y1, &x2, &y2))
        arduboy.drawLine((int16_t)x1, (int16_t)y1, (int16_t)x2, (int16_t)y2, WHITE);
}

void rb_pixel(int32_t x, int32_t y)
{
    if (x >= 0 && x < WIDTH && y >= 0 && y < HEIGHT)
        arduboy.drawPixel((int16_t)x, (int16_t)y, WHITE);
}

void rb_text(int32_t x, int32_t y, const char *pstr)
{
    arduboy.setCursor(near16(x), near16(y));
    arduboy.print(reinterpret_cast<const __FlashStringHelper *>(pstr));
}

void rb_number(int32_t x, int32_t y, int32_t v)
{
    arduboy.setCursor(near16(x), near16(y));
    arduboy.print((long)v);
}

void rb_sound(const uint16_t *tones_data)
{
    tones.tones(tones_data);
}

/* ---- Trace: nothing on the device ---- */

void rb_trace_step(uint32_t frame, const char *phase) { (void)frame; (void)phase; }
void rb_trace_fire(const char *rule) { (void)rule; }
void rb_trace_begin(char kind, const char *name) { (void)kind; (void)name; }
void rb_trace_int(int32_t v) { (void)v; }
void rb_trace_name(const char *name) { (void)name; }
void rb_trace_str(const char *s) { (void)s; }
void rb_trace_end(void) {}
void rb_trace_error(const char *code, const char *type, const char *field)
{ (void)code; (void)type; (void)field; }
void rb_trace_step_end(void) {}

#endif
