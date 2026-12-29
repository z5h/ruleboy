/* Ruleboy web platform: the generated sketch in a browser, as WebAssembly.

   Plan: docs/implementation.md, "Web (platform_web.c, web_runner.html)".
   Built by `ruleboy web` with -DRB_PLATFORM_WEB -DRB_TRACE for wasm32,
   freestanding: no C library.

   The screen is a 1024-byte buffer in the Arduboy2 layout, and every
   drawing action lights the same pixels as on the device: the rects and
   whole Bresenham lines of rb_draw.h, fills (rb_fill.h), self-masked sprites
   and the 5x7 font (the sketch's glyphs, as on the device) in a 6x8 cell
   whose unlit pixels are cleared. The page
   copies the buffer to a canvas after each frame.

   The trace functions, rb_sound and rb_plat_song are not defined here:
   wasm-ld turns them into imports, which the page implements
   (rb_trace.js). */

#ifdef RB_PLATFORM_WEB

#include "rb_platform.h"
#include "rb_fill.h"
#include "rb_draw.h"
#include "rb_text.h"
#include "rb_circle.h"

static uint8_t screen[RB_SCREEN_W * RB_SCREEN_H / 8];

/* ---- The few library functions the compiler may call ---- */

void *memset(void *d, int c, __SIZE_TYPE__ n)
{
    uint8_t *p = (uint8_t *)d;
    while (n--) *p++ = (uint8_t)c;
    return d;
}

void *memcpy(void *d, const void *s, __SIZE_TYPE__ n)
{
    uint8_t *p = (uint8_t *)d;
    const uint8_t *q = (const uint8_t *)s;
    while (n--) *p++ = *q++;
    return d;
}

void *memmove(void *d, const void *s, __SIZE_TYPE__ n)
{
    uint8_t *p = (uint8_t *)d;
    const uint8_t *q = (const uint8_t *)s;
    if (p < q) while (n--) *p++ = *q++;
    else { p += n; q += n; while (n--) *--p = *--q; }
    return d;
}

int memcmp(const void *a, const void *b, __SIZE_TYPE__ n)
{
    const uint8_t *p = (const uint8_t *)a, *q = (const uint8_t *)b;
    for (; n--; p++, q++) if (*p != *q) return *p < *q ? -1 : 1;
    return 0;
}

/* ---- Exports for the page ---- */

void rb_web_start(uint32_t seed)
{
    rb_seed((uint16_t)(seed & 0xFFFF));
    rb_power_on();
}

uint8_t *rb_web_screen(void) { return screen; }
uint32_t rb_web_fps(void) { return rb_fps; }
uint32_t rb_web_error_flag(void) { return rb_error_flag; }
uint32_t rb_web_frames(void) { return rb_frames; }

/* 0 stops the dump (and so the page's panels and error log); errors
   still set the error flag. */
void rb_web_trace(uint32_t on) { rb_trace_on = on ? 1 : 0; }

/* ---- Platform: the screen ---- */

void rb_plat_init(uint8_t fps) { (void)fps; }
bool rb_plat_frame_ready(void) { return true; }
uint8_t rb_plat_buttons(void) { return 0; }
uint16_t rb_plat_seed(void) { return 1; }

void rb_plat_clear(void)
{
    memset(screen, 0, sizeof screen);
}

/* The page draws the screen after rb_run_frame returns, so it asks
   whether the frame just shown was inverted. */
static uint8_t shown_inverted;

void rb_plat_display(uint8_t invert) { shown_inverted = invert; }

uint32_t rb_web_inverted(void) { return shown_inverted; }

/* Arduboy2's drawPixel: off-screen pixels are ignored. */
static void pixel(int32_t x, int32_t y, uint8_t white)
{
    uint8_t *p, bit;
    if (x < 0 || x >= RB_SCREEN_W || y < 0 || y >= RB_SCREEN_H) return;
    p = screen + (y >> 3) * RB_SCREEN_W + x;
    bit = (uint8_t)(1u << (y & 7));
    if (white) *p |= bit; else *p &= (uint8_t)~bit;
}

/* Sprites::drawSelfMasked: lit pixels white, unlit ones unchanged. */
void rb_draw_sprite(const uint8_t *img, uint8_t frame, int32_t x, int32_t y)
{
    int32_t w = img[0], h = img[1], pages = (h + 7) / 8, c, p, b;
    const uint8_t *data = img + 2 + (int32_t)frame * w * pages;
    int32_t x0 = rb_near16(x), y0 = rb_near16(y);
    for (p = 0; p < pages; p++)
        for (c = 0; c < w; c++) {
            uint8_t byte = data[p * w + c];
            for (b = 0; b < 8; b++)
                if (byte & (1u << b)) pixel(x0 + c, y0 + p * 8 + b, 1);
        }
}

void rb_fill(int32_t x, int32_t y, int32_t w, int32_t h)
{
    rb_fill_rect(screen, x, y, w, h, 1);
}

void rb_erase(int32_t x, int32_t y, int32_t w, int32_t h)
{
    rb_fill_rect(screen, x, y, w, h, 0);
}

/* Arduboy2's drawLine pixels for the whole line, on screen only. */
void rb_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    rb_line_buffer(screen, x1, y1, x2, y2);
}

void rb_rect(int32_t x, int32_t y, int32_t w, int32_t h)
{
    rb_rect_buffer(screen, x, y, w, h);
}

void rb_pixel(int32_t x, int32_t y)
{
    pixel(x, y, 1);
}

void rb_circle(int32_t x, int32_t y, int32_t r)
{
    rb_circle_buffer(screen, rb_near16(x), rb_near16(y), rb_radius(r));
}

void rb_disc(int32_t x, int32_t y, int32_t r)
{
    rb_disc_buffer(screen, rb_near16(x), rb_near16(y), rb_radius(r));
}

/* ---- Text: the device's routine (rb_text.h) ---- */

static rb_cursor text_cursor(int32_t x, int32_t y)
{
    rb_cursor c;
    c.buf = screen;
    c.codes = rb_glyph_codes;
    c.glyphs = rb_glyphs;
    c.count = rb_glyph_count;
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

#endif
