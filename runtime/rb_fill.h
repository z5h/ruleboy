/* Filled rectangles straight into a 128x64 screen buffer.

   The buffer has the Arduboy2 layout: byte (y / 8) * 128 + x holds the
   8 pixels of column x in page y / 8, the top one in bit 0. Drawing a
   rectangle pixel by pixel costs about 80 cycles a pixel on the device;
   this writes each byte once with a mask, whatever the alignment.

   Shared by the platforms that draw into such a buffer; the coordinates
   must already be clipped to the screen (0 <= x0 < x1 <= 128,
   0 <= y0 < y1 <= 64). tests/runtime/test_fill.c checks it against a
   pixel-by-pixel reference. */

#ifndef RB_FILL_H
#define RB_FILL_H

#include <stdint.h>

#define RB_SCREEN_W 128
#define RB_SCREEN_H 64

/* Sets (white) or clears the pixels x0 <= x < x1, y0 <= y < y1. */
static inline void rb_fill_buffer(uint8_t *buf, uint8_t x0, uint8_t y0,
                                  uint8_t x1, uint8_t y1, uint8_t white)
{
    uint8_t page = (uint8_t)(y0 >> 3), last = (uint8_t)((y1 - 1) >> 3);
    for (; page <= last; page++) {
        uint8_t mask = 0xFF;
        if (page == (y0 >> 3)) mask &= (uint8_t)(0xFF << (y0 & 7));
        if (page == last) mask &= (uint8_t)(0xFF >> (7 - ((y1 - 1) & 7)));
        uint8_t *p = buf + (uint16_t)page * RB_SCREEN_W + x0;
        uint8_t n = (uint8_t)(x1 - x0);
        if (white) {
            while (n--) *p++ |= mask;
        } else {
            mask = (uint8_t)~mask;
            while (n--) *p++ &= mask;
        }
    }
}

#endif
