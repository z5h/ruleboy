/* Ruleboy platform interface: everything the generated code calls.

   Plan: docs/implementation.md, "Runtime and platform layers".

   rb_common.c holds the shared part (integers, PRNG, buttons, the error
   flag and the frame counter). Each platform implements the rest once:
   platform_arduboy.cpp (device), platform_web.c (browser, WebAssembly),
   platform_headless.c (tests). The generated sketch defines rb_power_on
   and rb_run_frame.

   Debugging aids: RB_DEBUG (ruleboy build --debug) blinks a marker
   while the error flag is set; RB_PROFILE (--profile) shows the longest
   frame time.

   Tracing (the canonical dump) is compiled only with -DRB_TRACE; wrap
   every trace call in RB_T(...) so the device build drops it, strings
   included. */

#ifndef RB_PLATFORM_H
#define RB_PLATFORM_H

#include "rb_config.h"   /* written by ruleboy build: RB_DEBUG */
#include <stdint.h>
#ifndef __cplusplus
#include <stdbool.h>
#endif

#if defined(ARDUINO)
#include <avr/pgmspace.h>
#else
#define PROGMEM
#define pgm_read_byte(p) (*(const uint8_t *)(p))
#define pgm_read_word(p) (*(const uint16_t *)(p))
#define pgm_read_dword(p) (*(const uint32_t *)(p))
#endif

#ifdef RB_TRACE
/* rb_trace_on (rb_common.c, 1 at start) lets the web page stop the dump
   while only the game is shown; the headless build never changes it. */
#define RB_T(x) do { if (rb_trace_on) { x; } } while (0)
#else
#define RB_T(x)
#endif

/* ArduboyTones' end marker, so sound data compiles without the library */
#define RB_TONES_END 0x8000

/* The `button` enum, in order: left right up down a b */
#define RB_BUTTONS 6

#ifdef __cplusplus
extern "C" {
#endif

/* ---- Shared (rb_common.c) ---- */

extern uint8_t rb_error_flag;     /* set by every runtime error */
extern uint32_t rb_frames;        /* frames run so far, not wrapped */
extern uint8_t rb_pressed_mask, rb_released_mask, rb_held_mask;
#ifdef RB_TRACE
extern uint8_t rb_trace_on;       /* 0: RB_T(...) does nothing */
#endif

void rb_seed(uint16_t seed);      /* 0 becomes 1 */
void rb_buttons(uint8_t now);     /* bit b = button b held; sets the masks */
int32_t rb_frame_value(void);     /* `frame`: rb_frames wrapped to u16 */

int32_t rb_add(int32_t a, int32_t b);
int32_t rb_sub(int32_t a, int32_t b);
int32_t rb_mul(int32_t a, int32_t b);
int32_t rb_div(int32_t a, int32_t b);
int32_t rb_rem(int32_t a, int32_t b);
int32_t rb_neg(int32_t a);
int32_t rb_abs(int32_t a);
int32_t rb_sat(int32_t v, int32_t lo, int32_t hi);
int32_t rb_random(int32_t lo, int32_t hi);
int32_t rb_every(int32_t n);

/* Shapes, for touches and onscreen (spec, Built-ins: Shapes): a drawing
   action's kind and arguments. For RB_SH_DRAW, a and b are x and y, and
   img and frame are what rb_draw_sprite would get. */
enum { RB_SH_PIXEL, RB_SH_LINE, RB_SH_RECT, RB_SH_FILL, RB_SH_CIRCLE,
       RB_SH_DISC, RB_SH_DRAW };
typedef struct {
    uint8_t kind;
    int32_t a, b, c, d;
    const uint8_t *img;     /* PROGMEM sprite data */
    uint8_t frame;
} rb_shape;

int32_t rb_touches(const rb_shape *s, const rb_shape *t);
int32_t rb_onscreen(const rb_shape *s);
int32_t rb_offscreen(const rb_shape *s);

/* Functions about distances and angles. */
int32_t rb_dx(int32_t len, int32_t a);
int32_t rb_dy(int32_t len, int32_t a);
int32_t rb_angle(int32_t x1, int32_t y1, int32_t x2, int32_t y2);
int32_t rb_distance(int32_t x1, int32_t y1, int32_t x2, int32_t y2);
int32_t rb_manhattan(int32_t x1, int32_t y1, int32_t x2, int32_t y2);

/* ---- Generated sketch ---- */

void rb_power_on(void);           /* run start, then restart */
void rb_run_frame(uint8_t buttons);
extern const uint8_t rb_fps;
/* The font: only the characters the game can print (rb_text.h). */
extern const uint8_t rb_glyph_codes[];  /* PROGMEM, ascending */
extern const uint8_t rb_glyphs[];       /* PROGMEM, 5 bytes each */
extern const uint16_t rb_glyph_count;

/* ---- Platform ---- */

void rb_plat_init(uint8_t fps);
bool rb_plat_frame_ready(void);
uint8_t rb_plat_buttons(void);
uint16_t rb_plat_seed(void);

void rb_plat_clear(void);
void rb_plat_display(uint8_t invert);   /* invert: show it black on white */
void rb_draw_sprite(const uint8_t *img, uint8_t frame, int32_t x, int32_t y);
void rb_fill(int32_t x, int32_t y, int32_t w, int32_t h);
void rb_erase(int32_t x, int32_t y, int32_t w, int32_t h);
void rb_rect(int32_t x, int32_t y, int32_t w, int32_t h);
void rb_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2);
void rb_pixel(int32_t x, int32_t y);
void rb_circle(int32_t x, int32_t y, int32_t r);
void rb_disc(int32_t x, int32_t y, int32_t r);
void rb_text(int32_t x, int32_t y, const char *pstr);   /* PROGMEM string */
void rb_number(int32_t x, int32_t y, int32_t v);
void rb_sound(const uint16_t *tones);                  /* PROGMEM tones */

/* Songs (RB_SONGS, set by ruleboy build when the game calls `song`).
   rb_plat_song is called at the end of every frame with the song this
   frame asked for, or 0 for none: a new song starts its clock, and the
   same song carries on. rb_plat_song_poll is called between frames too,
   so that a song picks up again soon after a sound or a part of the song
   ends. */
#ifndef RB_SONGS
#define RB_SONGS 0
#endif
void rb_plat_song(const uint16_t *tones);              /* PROGMEM tones, or 0 */
void rb_plat_song_poll(void);

/* Trace: one block per phase run (docs/implementation.md, Dump format).
   rb_trace_step opens a block and rb_trace_step_end writes it. Between
   them, rb_trace_begin starts a line: kind 'a' an action, 'f' a fact;
   rb_trace_int, rb_trace_name and rb_trace_str add values, and
   rb_trace_end finishes it. type and field may be 0. */
void rb_trace_step(uint32_t frame, const char *phase);
void rb_trace_rule(const char *rule);    /* about to try this rule; not dumped */
void rb_trace_fire(const char *rule);
void rb_trace_begin(char kind, const char *name);
void rb_trace_int(int32_t v);
void rb_trace_name(const char *name);
void rb_trace_str(const char *s);
void rb_trace_end(void);
void rb_trace_error(const char *code, const char *type, const char *field);
void rb_trace_step_end(void);

#ifdef __cplusplus
}
#endif

#endif
