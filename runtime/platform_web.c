/* Ruleboy web platform: the generated sketch in a browser, as WebAssembly.

   Plan: docs/implementation.md, "Web (platform_web.c, web_runner.html)".
   Built by `ruleboy web` with -DRB_PLATFORM_WEB -DRB_TRACE for wasm32,
   freestanding: no C library.

   The screen is a 1024-byte buffer in the Arduboy2 layout, and every
   drawing action reproduces Arduboy2's pixels exactly: the same clipping
   (rb_draw.h), fills (rb_fill.h), Bresenham lines, self-masked sprites
   and the 5x7 font in a 6x8 cell whose unlit pixels are cleared. The page
   copies the buffer to a canvas after each frame.

   The trace functions and rb_sound are not defined here: wasm-ld turns
   them into imports, which the page implements (rb_trace.js). */

#ifdef RB_PLATFORM_WEB

#include "rb_platform.h"
#include "rb_fill.h"
#include "rb_draw.h"
#include "rb_font.h"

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

/* ---- Platform: the screen ---- */

void rb_plat_init(uint8_t fps) { (void)fps; }
bool rb_plat_frame_ready(void) { return true; }
uint8_t rb_plat_buttons(void) { return 0; }
uint16_t rb_plat_seed(void) { return 1; }

void rb_plat_clear(void)
{
    memset(screen, 0, sizeof screen);
}

void rb_plat_display(void) {}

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
    if (rb_clip_rect(&x, &y, &w, &h))
        rb_fill_buffer(screen, (uint8_t)x, (uint8_t)y, (uint8_t)(x + w), (uint8_t)(y + h), 1);
}

void rb_erase(int32_t x, int32_t y, int32_t w, int32_t h)
{
    if (rb_clip_rect(&x, &y, &w, &h))
        rb_fill_buffer(screen, (uint8_t)x, (uint8_t)y, (uint8_t)(x + w), (uint8_t)(y + h), 0);
}

/* Arduboy2Base::drawLine, Bresenham, on already clipped coordinates. */
static void line(int16_t x0, int16_t y0, int16_t x1, int16_t y1)
{
    int16_t dx, dy, err, t;
    int8_t ystep;
    bool steep = (y1 > y0 ? y1 - y0 : y0 - y1) > (x1 > x0 ? x1 - x0 : x0 - x1);
    if (steep) { t = x0; x0 = y0; y0 = t; t = x1; x1 = y1; y1 = t; }
    if (x0 > x1) { t = x0; x0 = x1; x1 = t; t = y0; y0 = y1; y1 = t; }
    dx = (int16_t)(x1 - x0);
    dy = (int16_t)(y1 > y0 ? y1 - y0 : y0 - y1);
    err = (int16_t)(dx / 2);
    ystep = y0 < y1 ? 1 : -1;
    for (; x0 <= x1; x0++) {
        if (steep) pixel(y0, x0, 1); else pixel(x0, y0, 1);
        err = (int16_t)(err - dy);
        if (err < 0) { y0 = (int16_t)(y0 + ystep); err = (int16_t)(err + dx); }
    }
}

void rb_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2)
{
    if (rb_clip_line(&x1, &y1, &x2, &y2))
        line((int16_t)x1, (int16_t)y1, (int16_t)x2, (int16_t)y2);
}

void rb_rect(int32_t x, int32_t y, int32_t w, int32_t h)
{
    int32_t r, b;
    if (!rb_rect_corners(&x, &y, w, h, &r, &b)) return;
    rb_line(x, y, r, y);
    rb_line(x, b, r, b);
    rb_line(x, y, x, b);
    rb_line(r, y, r, b);
}

void rb_pixel(int32_t x, int32_t y)
{
    pixel(x, y, 1);
}

/* ---- Text: Arduboy2::write and drawChar, text size 1 ---- */

static int16_t cursor_x, cursor_y;

static void put_char(uint8_t c)
{
    int16_t i, j;
    if (c == '\r') return;
    if (c == '\n') {
        cursor_x = 0;
        cursor_y = (int16_t)(cursor_y + 8);
        return;
    }
    for (i = 0; i < 6; i++) {
        uint8_t column = i < 5 ? rb_font5x7[c * 5 + i] : 0;
        for (j = 0; j < 7; j++) {       /* characterHeight 7 */
            pixel(cursor_x + i, cursor_y + j, column & 1);
            column >>= 1;
        }
        pixel(cursor_x + i, cursor_y + 7, 0);   /* the spacing row */
    }
    cursor_x = (int16_t)(cursor_x + 6);
}

void rb_text(int32_t x, int32_t y, const char *pstr)
{
    cursor_x = rb_near16(x);
    cursor_y = rb_near16(y);
    while (*pstr) put_char((uint8_t)*pstr++);
}

/* Print::print(long): a minus sign, then the digits. */
void rb_number(int32_t x, int32_t y, int32_t v)
{
    char digits[10];
    int n = 0;
    uint32_t u = (uint32_t)v;
    cursor_x = rb_near16(x);
    cursor_y = rb_near16(y);
    if (v < 0) { put_char('-'); u = 0u - u; }
    do { digits[n++] = (char)('0' + u % 10); u /= 10; } while (u);
    while (n) put_char((uint8_t)digits[--n]);
}

#endif
