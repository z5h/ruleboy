/* Ruleboy headless platform: scripted input, canonical dump on stdout.

   Plan: docs/implementation.md, "Headless" and "Dump format". Build with
   -DRB_PLATFORM_HEADLESS -DRB_TRACE (tools/difftest.pl does this).

   usage: game script.txt [--seed N] [--frames N]

   The script format is the interpreter's (interp/inputs.pl): optional
   `seed N` and `frames N` header lines, then one line per frame listing
   the buttons held (L R U D A B, or - for none). Blank lines and lines
   starting with # are ignored. The output must match `ruleboy interp`
   byte for byte. */

#ifdef RB_PLATFORM_HEADLESS

#include "rb_platform.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- Text buffers for one dump block ---- */

typedef struct { char *s; size_t len, cap; } buf;

static buf b_fires, b_actions, b_facts, b_errors;
static buf *b_line;          /* the buffer the current line goes to */
static uint32_t step_no;
static uint32_t step_frame;
static const char *step_phase;

static void put(buf *b, const char *s)
{
    size_t n = strlen(s);
    if (b->len + n + 1 > b->cap) {
        b->cap = (b->len + n + 1) * 2;
        b->s = (char *)realloc(b->s, b->cap);
        if (!b->s) { fputs("out of memory\n", stderr); exit(3); }
    }
    memcpy(b->s + b->len, s, n + 1);
    b->len += n;
}

static void flush(buf *b)
{
    if (b->len) fwrite(b->s, 1, b->len, stdout);
    b->len = 0;
}

void rb_trace_step(uint32_t frame, const char *phase)
{
    step_frame = frame;
    step_phase = phase;
}

void rb_trace_rule(const char *rule)
{
    (void)rule;
}

void rb_trace_fire(const char *rule)
{
    put(&b_fires, "fire ");
    put(&b_fires, rule);
    put(&b_fires, "\n");
}

void rb_trace_begin(char kind, const char *name)
{
    b_line = kind == 'f' ? &b_facts : &b_actions;
    put(b_line, kind == 'f' ? "fact " : "action ");
    put(b_line, name);
}

void rb_trace_int(int32_t v)
{
    char s[16];
    snprintf(s, sizeof s, " %ld", (long)v);
    put(b_line, s);
}

void rb_trace_name(const char *name)
{
    put(b_line, " ");
    put(b_line, name);
}

void rb_trace_str(const char *s)
{
    put(b_line, " ");
    put(b_line, s);
}

void rb_trace_end(void)
{
    put(b_line, "\n");
}

void rb_trace_error(const char *code, const char *type, const char *field)
{
    put(&b_errors, "error ");
    put(&b_errors, code);
    if (type) { put(&b_errors, " "); put(&b_errors, type); }
    if (field) { put(&b_errors, " "); put(&b_errors, field); }
    put(&b_errors, "\n");
}

void rb_trace_step_end(void)
{
    printf("step %lu frame %lu phase %s\n",
           (unsigned long)step_no, (unsigned long)step_frame, step_phase);
    flush(&b_fires);
    flush(&b_actions);
    flush(&b_facts);
    flush(&b_errors);
    step_no++;
}

/* ---- No screen, no sound ---- */

void rb_plat_init(uint8_t fps) { (void)fps; }
bool rb_plat_frame_ready(void) { return true; }
uint8_t rb_plat_buttons(void) { return 0; }
uint16_t rb_plat_seed(void) { return 1; }
void rb_plat_clear(void) {}
void rb_plat_display(uint8_t invert) { (void)invert; }
void rb_draw_sprite(const uint8_t *img, uint8_t frame, int32_t x, int32_t y)
{ (void)img; (void)frame; (void)x; (void)y; }
void rb_fill(int32_t x, int32_t y, int32_t w, int32_t h) { (void)x; (void)y; (void)w; (void)h; }
void rb_erase(int32_t x, int32_t y, int32_t w, int32_t h) { (void)x; (void)y; (void)w; (void)h; }
void rb_rect(int32_t x, int32_t y, int32_t w, int32_t h) { (void)x; (void)y; (void)w; (void)h; }
void rb_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2) { (void)x1; (void)y1; (void)x2; (void)y2; }
void rb_pixel(int32_t x, int32_t y) { (void)x; (void)y; }
void rb_circle(int32_t x, int32_t y, int32_t r) { (void)x; (void)y; (void)r; }
void rb_disc(int32_t x, int32_t y, int32_t r) { (void)x; (void)y; (void)r; }
void rb_text(int32_t x, int32_t y, const char *pstr) { (void)x; (void)y; (void)pstr; }
void rb_number(int32_t x, int32_t y, int32_t v) { (void)x; (void)y; (void)v; }
void rb_sound(const uint16_t *tones) { (void)tones; }
void rb_plat_song(const uint16_t *tones) { (void)tones; }
void rb_plat_song_poll(void) {}

/* ---- Input script ---- */

static void die(const char *what, const char *detail)
{
    fprintf(stderr, "headless: %s%s%s\n", what, detail ? ": " : "", detail ? detail : "");
    exit(2);
}

/* A whole number as SWI-Prolog's number_string/2 would read it (digits,
   optional sign). */
static int whole(const char *s, long *v)
{
    char *end;
    if (!*s) return 0;
    *v = strtol(s, &end, 10);
    return *end == '\0';
}

static uint8_t buttons_line(const char *s)
{
    uint8_t m = 0;
    if (strcmp(s, "-") == 0) return 0;
    for (; *s; s++) {
        const char *p = strchr("LRUDAB", *s);
        if (!p || !*s) die("not a button letter in the script", s);
        m |= (uint8_t)(1u << (p - "LRUDAB"));
    }
    return m;
}

static char *trim(char *s)
{
    char *e;
    while (*s == ' ' || *s == '\t' || *s == '\r') s++;
    e = s + strlen(s);
    while (e > s && (e[-1] == ' ' || e[-1] == '\t' || e[-1] == '\r')) *--e = '\0';
    return s;
}

int main(int argc, char **argv)
{
    const char *path = 0;
    long seed = -1, frames = -1, opt_seed = -1, opt_frames = -1;
    uint8_t *lines = 0;
    size_t nlines = 0, cap = 0;
    int header = 1;
    FILE *f;
    char raw[4096];
    long i;

    for (i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--seed") == 0 && i + 1 < argc) opt_seed = atol(argv[++i]);
        else if (strcmp(argv[i], "--frames") == 0 && i + 1 < argc) opt_frames = atol(argv[++i]);
        else if (!path) path = argv[i];
        else die("unexpected argument", argv[i]);
    }

    if (path) {
        f = fopen(path, "r");
        if (!f) die("cannot open the input script", path);
        while (fgets(raw, sizeof raw, f)) {
            char *s = trim(raw), *sp;
            long n;
            size_t len = strlen(s);
            if (len && s[len - 1] == '\n') s[--len] = '\0';
            s = trim(s);
            if (!*s || *s == '#') continue;
            sp = strchr(s, ' ');
            if (header && sp && !strchr(sp + 1, ' ') && whole(sp + 1, &n)) {
                *sp = '\0';
                if (strcmp(s, "seed") == 0) seed = n;
                else if (strcmp(s, "frames") == 0) frames = n;
                else die("bad header line in the script", s);
                continue;
            }
            header = 0;
            if (nlines == cap) {
                cap = cap ? cap * 2 : 256;
                lines = (uint8_t *)realloc(lines, cap);
                if (!lines) die("out of memory", 0);
            }
            lines[nlines++] = buttons_line(s);
        }
        fclose(f);
    }

    if (opt_seed >= 0) seed = opt_seed;
    if (seed < 0) seed = 1;
    if (opt_frames >= 0) frames = opt_frames;
    if (frames < 0) frames = (long)nlines;

    rb_seed((uint16_t)(seed & 0xFFFF));
    rb_power_on();
    for (i = 0; i < frames; i++)
        rb_run_frame((size_t)i < nlines ? lines[i] : 0);
    free(lines);
    return 0;
}

#endif
