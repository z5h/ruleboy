/* Text into a page-ordered screen buffer, a byte per column.

   Plan: docs/implementation.md, "Arduboy" (drawing). Arduboy2's write()
   and drawChar() draw text pixel by pixel; this writes the same pixels
   with at most two masked byte writes per column, which matters because
   text was the largest drawing cost on the device.

   The pixels are exactly Arduboy2's at text size 1, white on black,
   without wrapping (its defaults): each character is a 6x8 cell whose
   unlit pixels are cleared, rows 0-6 from the 5x7 font, row 7 and
   column 5 blank. '\n' moves to x = 0 and 8 pixels down, '\r' is
   ignored. Pixels off the screen are dropped.
   tests/runtime/test_text.c checks this against a copy of drawChar.

   font is a 1280-byte 5x7 font (5 bytes per character, bit 0 at the
   top) and str a string, both read with pgm_read_byte, so on the device
   both may live in flash. */

#ifndef RB_TEXT_H
#define RB_TEXT_H

#include <stdint.h>
#include "rb_fill.h"

#ifndef pgm_read_byte
#define pgm_read_byte(p) (*(const uint8_t *)(p))
#endif

typedef struct {
    uint8_t *buf;
    const uint8_t *font;
    int16_t x, y;
} rb_cursor;

/* One 8-pixel column v at (x, y): overwrite those 8 pixels. */
static inline void rb_text_column(uint8_t *buf, int16_t x, int16_t y, uint8_t v)
{
    int16_t page;
    uint8_t s;
    if (x < 0 || x >= RB_SCREEN_W || y <= -8 || y >= RB_SCREEN_H) return;
    page = (int16_t)(y >> 3);            /* floor, also for y < 0 */
    s = (uint8_t)(y & 7);
    if (s == 0) {
        buf[page * RB_SCREEN_W + x] = v;
        return;
    }
    if (page >= 0) {
        uint8_t *p = buf + page * RB_SCREEN_W + x;
        *p = (uint8_t)((*p & (uint8_t)(0xFFu >> (8 - s))) | (uint8_t)(v << s));
    }
    if (page + 1 < RB_SCREEN_H / 8) {
        uint8_t *p = buf + (page + 1) * RB_SCREEN_W + x;
        *p = (uint8_t)((*p & (uint8_t)(0xFFu << s)) | (uint8_t)(v >> (8 - s)));
    }
}

static inline void rb_text_char(rb_cursor *c, uint8_t ch)
{
    uint8_t i;
    const uint8_t *glyph;
    if (ch == '\r') return;
    if (ch == '\n') {
        c->x = 0;
        c->y = (int16_t)(c->y + 8);
        return;
    }
    if (c->x > -6 && c->x < RB_SCREEN_W && c->y > -8 && c->y < RB_SCREEN_H) {
        glyph = c->font + (uint16_t)ch * 5;
        for (i = 0; i < 5; i++)
            rb_text_column(c->buf, (int16_t)(c->x + i), c->y,
                           (uint8_t)(pgm_read_byte(glyph + i) & 0x7F));
        rb_text_column(c->buf, (int16_t)(c->x + 5), c->y, 0);
    }
    c->x = (int16_t)(c->x + 6);
}

static inline void rb_text_string(rb_cursor *c, const char *str)
{
    uint8_t ch;
    while ((ch = pgm_read_byte(str)) != 0) {
        rb_text_char(c, ch);
        str++;
    }
}

/* Print::print(long): a minus sign, then the digits. */
static inline void rb_text_number(rb_cursor *c, int32_t v)
{
    char digits[10];
    uint8_t n = 0;
    uint32_t u = (uint32_t)v;
    if (v < 0) {
        rb_text_char(c, '-');
        u = 0u - u;
    }
    do {
        digits[n++] = (char)('0' + u % 10);
        u /= 10;
    } while (u);
    while (n) rb_text_char(c, (uint8_t)digits[--n]);
}

#endif
