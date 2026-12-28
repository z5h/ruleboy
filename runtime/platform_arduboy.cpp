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
#include "rb_draw.h"
#include "rb_text.h"
#include "rb_circle.h"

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

/* `invert` uses the display's own invert switch: no drawing work, and a
   command is sent only when the setting changes. */
static uint8_t display_inverted;

void rb_plat_display(uint8_t invert)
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
    if (invert != display_inverted) {
        display_inverted = invert;
        arduboy.invert(invert != 0);
    }
}

/* ---- Drawing (clipping in rb_draw.h, shared with the web runner) ---- */

void rb_draw_sprite(const uint8_t *img, uint8_t frame, int32_t x, int32_t y)
{
    Sprites::drawSelfMasked(rb_near16(x), rb_near16(y), img, frame);
}

/* Filled rectangles go straight into the screen buffer, a byte at a
   time (rb_fill.h): Arduboy2's fillRect draws pixel by pixel. */
void rb_fill(int32_t x, int32_t y, int32_t w, int32_t h)
{
    rb_fill_rect(arduboy.getBuffer(), x, y, w, h, 1);
}

void rb_erase(int32_t x, int32_t y, int32_t w, int32_t h)
{
    rb_fill_rect(arduboy.getBuffer(), x, y, w, h, 0);
}

/* The outline's four edges, each a fill one pixel thick. */
void rb_rect(int32_t x, int32_t y, int32_t w, int32_t h)
{
    rb_rect_buffer(arduboy.getBuffer(), x, y, w, h);
}

/* drawLine's pixels for the whole line, but only its columns (or rows)
   on the screen are visited (rb_draw.h). */
void rb_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    rb_line_buffer(arduboy.getBuffer(), x1, y1, x2, y2);
}

void rb_pixel(int32_t x, int32_t y)
{
    if (x >= 0 && x < WIDTH && y >= 0 && y < HEIGHT)
        arduboy.drawPixel((int16_t)x, (int16_t)y, WHITE);
}

/* Circles and discs (rb_circle.h): Arduboy2's pixels, discs a byte per
   page. */
void rb_circle(int32_t x, int32_t y, int32_t r)
{
    rb_circle_buffer(arduboy.getBuffer(), rb_near16(x), rb_near16(y), rb_radius(r));
}

void rb_disc(int32_t x, int32_t y, int32_t r)
{
    rb_disc_buffer(arduboy.getBuffer(), rb_near16(x), rb_near16(y), rb_radius(r));
}

/* Text writes whole bytes (rb_text.h), with the same pixels as
   arduboy.print, which draws pixel by pixel. */
static rb_cursor text_cursor(int32_t x, int32_t y)
{
    rb_cursor c;
    c.buf = arduboy.getBuffer();
    c.font = Arduboy2::font5x7;
    c.x = rb_near16(x);
    c.y = rb_near16(y);
    return c;
}

void rb_text(int32_t x, int32_t y, const char *pstr)
{
    rb_cursor c = text_cursor(x, y);
    rb_text_string(&c, pstr);
}

void rb_number(int32_t x, int32_t y, int32_t v)
{
    rb_cursor c = text_cursor(x, y);
    rb_text_number(&c, v);
}

void rb_sound(const uint16_t *tones_data)
{
    tones.tones(tones_data);
}

/* ---- Trace: nothing on the device ---- */

void rb_trace_step(uint32_t frame, const char *phase) { (void)frame; (void)phase; }
void rb_trace_rule(const char *rule) { (void)rule; }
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
