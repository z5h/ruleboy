/* Songs: where a looping song is at a given time (spec, Built-ins:
   Actions, `song`). Pure, no Arduboy calls: platform_arduboy.cpp uses it
   to pick the song up again after a sound, and tests/runtime/test_song.c
   checks it.

   A song is an ArduboyTones array in PROGMEM: Hz, ms pairs ended by
   RB_TONES_END. The compiler leaves out tones of 0 ms (ArduboyTones would
   play those forever). */

#ifndef RB_SONG_H
#define RB_SONG_H

#include "rb_platform.h"

/* The song's length in ms: the sum of its tones' lengths. */
static uint32_t rb_song_length(const uint16_t *t)
{
    uint32_t n = 0;
    for (; pgm_read_word(t) != RB_TONES_END; t += 2) n += pgm_read_word(t + 1);
    return n;
}

/* The tone playing pos ms into the song (0 <= pos < length): its index,
   with *into set to how many ms of it have gone. */
static uint16_t rb_song_find(const uint16_t *t, uint32_t pos, uint16_t *into)
{
    uint16_t i = 0, d;
    for (;; i++) {
        d = pgm_read_word(t + 2 * i + 1);
        if (pos < d) break;
        pos -= d;
    }
    *into = (uint16_t)pos;
    return i;
}

#endif
