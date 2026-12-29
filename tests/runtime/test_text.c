/* rb_text.h against a copy of Arduboy2's text drawing.

   The reference is Arduboy2::write, drawChar and drawPixel (Arduboy2
   6.0.0) at their defaults: size 1, white on black, no wrap. Strings of
   random characters (including '\n', '\r' and codes above 127) are drawn
   with a random font over a random background, at every start position
   from well off the screen to past its edges, then random numbers. Then
   the same with fonts of only some characters, as a sketch carries
   (codegen.pl): each must be found, and the others draw blank. Run by
   `make difftest`; exits 1 at the first difference. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../runtime/rb_text.h"

/* ---- Reference: Arduboy2 ---- */

static uint8_t *ref_buf;
static const uint8_t *ref_font;
static int16_t cursor_x, cursor_y;

static void draw_pixel(int16_t x, int16_t y, uint8_t color)
{
    uint8_t row;
    if (x < 0 || x > RB_SCREEN_W - 1 || y < 0 || y > RB_SCREEN_H - 1) return;
    row = (uint8_t)y / 8;
    if (color) ref_buf[(row * RB_SCREEN_W) + (uint8_t)x] |= (uint8_t)(1 << ((uint8_t)y % 8));
    else ref_buf[(row * RB_SCREEN_W) + (uint8_t)x] &= (uint8_t)~(1 << ((uint8_t)y % 8));
}

static void draw_char(int16_t x, int16_t y, uint8_t c)
{
    const uint8_t *bitmap = &ref_font[c * 5];
    uint8_t i, j;
    for (i = 0; i < 6; i++) {
        uint8_t column = (i < 5) ? *bitmap++ : 0;
        for (j = 0; j < 7; j++) {
            uint8_t set = column & 0x01;
            draw_pixel((int16_t)(x + i), (int16_t)(y + j), set ? 1 : 0);
            column >>= 1;
        }
        draw_pixel((int16_t)(x + i), (int16_t)(y + 7), 0);
    }
}

static void ref_write(uint8_t c)
{
    if (c == '\r') return;
    if (c == '\n') {
        cursor_x = 0;
        cursor_y = (int16_t)(cursor_y + 8);
        return;
    }
    draw_char(cursor_x, cursor_y, c);
    cursor_x = (int16_t)(cursor_x + 6);
}

/* Print::print(long) */
static void ref_number(int32_t v)
{
    char digits[10];
    int n = 0;
    unsigned long u = (unsigned long)(uint32_t)v;
    if (v < 0) { ref_write('-'); u = (uint32_t)(0u - (uint32_t)v); }
    do { digits[n++] = (char)('0' + u % 10); u /= 10; } while (u);
    while (n) ref_write((uint8_t)digits[--n]);
}

/* ---- Test ---- */

static unsigned long rng = 4242;

static unsigned next(void)
{
    rng = rng * 1103515245ul + 12345ul;
    return (unsigned)(rng >> 16) & 0x7FFF;
}

/* The reference's font: all 256 characters, 5 bytes each. */
static uint8_t font[1280];

/* rb_text.h's font: only some characters (codes, ascending) and their
   glyphs, as the sketch has them. Drawn with the reference font, a
   character it lacks must look like a blank glyph. */
static uint8_t codes[256], glyphs[1280];
static uint16_t count;

/* All characters: the reference font itself. */
static void full_font(void)
{
    int i;
    for (i = 0; i < 256; i++) codes[i] = (uint8_t)i;
    memcpy(glyphs, font, sizeof glyphs);
    count = 256;
}

/* Some characters: ref is the font with the others blanked. */
static void some_font(uint8_t *ref, unsigned keep_one_in)
{
    int i, k;
    count = 0;
    for (i = 0; i < 256; i++)
        if (next() % keep_one_in == 0) {
            codes[count] = (uint8_t)i;
            for (k = 0; k < 5; k++) glyphs[count * 5 + k] = font[i * 5 + k];
            count++;
        } else {
            for (k = 0; k < 5; k++) ref[i * 5 + k] = 0;
        }
}

static const uint8_t *ref_glyphs = font;

static void set_cursor(rb_cursor *c, uint8_t *buf, int16_t x, int16_t y)
{
    c->buf = buf; c->codes = codes; c->glyphs = glyphs; c->count = count;
    c->x = x; c->y = y;
}

static int check_string(int16_t x, int16_t y, const char *s)
{
    uint8_t a[1024], b[1024];
    rb_cursor c;
    int i;
    for (i = 0; i < 1024; i++) a[i] = b[i] = (uint8_t)next();
    set_cursor(&c, a, x, y);
    rb_text_string(&c, s);
    ref_buf = b; ref_font = ref_glyphs; cursor_x = x; cursor_y = y;
    for (i = 0; s[i]; i++) ref_write((uint8_t)s[i]);
    if (memcmp(a, b, sizeof a) != 0 || c.x != cursor_x || c.y != cursor_y) {
        printf("FAIL rb_text_string at %d,%d\n", x, y);
        return 0;
    }
    return 1;
}

static int check_number(int16_t x, int16_t y, int32_t v)
{
    uint8_t a[1024], b[1024];
    rb_cursor c;
    int i;
    for (i = 0; i < 1024; i++) a[i] = b[i] = (uint8_t)next();
    set_cursor(&c, a, x, y);
    rb_text_number(&c, v);
    ref_buf = b; ref_font = ref_glyphs; cursor_x = x; cursor_y = y;
    ref_number(v);
    if (memcmp(a, b, sizeof a) != 0) {
        printf("FAIL rb_text_number %ld at %d,%d\n", (long)v, x, y);
        return 0;
    }
    return 1;
}

int main(void)
{
    static const int32_t edge[] = { 0, 1, -1, 9, -9, 2147483647, (-2147483647 - 1), 65535, -32768 };
    char s[24];
    int x, y, i, k, n = 0;

    static uint8_t blanked[1280];
    unsigned keep;

    for (i = 0; i < 1280; i++) font[i] = (uint8_t)next();
    full_font();

    for (y = -20; y <= 72; y++)
        for (x = -20; x <= 136; x += 3) {
            int len = 1 + (int)(next() % 20);
            for (k = 0; k < len; k++) {
                unsigned r = next() % 40;
                s[k] = (char)(r == 0 ? '\n' : r == 1 ? '\r' : 1 + (int)(next() % 255));
            }
            s[len] = '\0';
            if (!check_string((int16_t)x, (int16_t)y, s)) return 1;
            n++;
        }
    for (i = 0; i < 20000; i++, n++) {
        int32_t v = i < 9 ? edge[i] : (int32_t)((next() << 17) ^ (next() << 2) ^ next());
        if (!check_number((int16_t)((int)(next() % 160) - 16), (int16_t)((int)(next() % 90) - 13), v))
            return 1;
    }

    /* Fonts of only some characters, as a sketch has (1 in 2 down to 1
       in 64, and none): the binary search finds every one, and the rest
       draw blank. */
    for (keep = 1; keep <= 512; keep *= 2)
        for (i = 0; i < 200; i++, n++) {
            int len = 1 + (int)(next() % 20);
            memcpy(blanked, font, sizeof blanked);
            if (keep == 512) { count = 0; for (k = 0; k < 1280; k++) blanked[k] = 0; }
            else some_font(blanked, keep);
            ref_glyphs = blanked;
            for (k = 0; k < len; k++) s[k] = (char)(1 + (int)(next() % 255));
            s[len] = '\0';
            if (!check_string((int16_t)((int)(next() % 140) - 6), (int16_t)((int)(next() % 70) - 4), s))
                return 1;
            if (!check_number((int16_t)((int)(next() % 140) - 6), (int16_t)((int)(next() % 70) - 4),
                              (int32_t)((next() << 17) ^ next())))
                return 1;
        }
    printf("rb_text: %d strings and numbers match Arduboy2.\n", n);
    return 0;
}
