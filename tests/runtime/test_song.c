/* rb_song_length and rb_song_find (runtime/rb_song.h), which the Arduboy
   uses to pick a song up where its clock says it is after a sound (spec,
   Built-ins: Actions, `song`). Every position of a few songs is checked
   against a walk through the song one ms at a time. Run by
   `make difftest`; exits 1 at the first difference. */

#include <stdio.h>
#include "../../runtime/rb_song.h"

static const uint16_t one[] = { 440, 300, RB_TONES_END };
static const uint16_t tune[] = { 262, 200, 0, 50, 7100, 1, 9300, 1, 440, 1000,
                                 RB_TONES_END };
static const uint16_t ones[] = { 100, 1, 200, 1, 300, 1, RB_TONES_END };

static int check(const char *name, const uint16_t *t, uint32_t want_len)
{
    uint32_t len = rb_song_length(t), pos;
    if (len != want_len) {
        printf("test_song: %s: length %lu, want %lu\n", name,
               (unsigned long)len, (unsigned long)want_len);
        return 1;
    }
    uint16_t want_i = 0, want_into = 0;
    for (pos = 0; pos < len; pos++) {
        uint16_t into, i = rb_song_find(t, pos, &into);
        if (i != want_i || into != want_into) {
            printf("test_song: %s at %lu ms: tone %u, %u ms in; want tone %u, %u ms in\n",
                   name, (unsigned long)pos, i, into, want_i, want_into);
            return 1;
        }
        if (++want_into == t[2 * want_i + 1]) { want_i++; want_into = 0; }
    }
    return 0;
}

int main(void)
{
    if (check("one", one, 300)) return 1;
    if (check("tune", tune, 1252)) return 1;
    if (check("ones", ones, 3)) return 1;
    return 0;
}
