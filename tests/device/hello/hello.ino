// Hand-written M0 smoke test. Not generated.
//
// Proves the toolchain builds a sketch that uses every Arduboy feature the
// generated code will need: Sprites (with a frame index), text and numbers,
// rectangles, ArduboyTones and buttons. It is shaped like the planned
// generated code: fixed arrays, one step function per phase, then a commit.
//
// Roughly the Ruleboy program:
//   state player(x: 0..15, y: 0..6) key().
//   state coin(x: 0..15, y: 0..6) key(x, y).
//   state score(n: u8) key().
//   phases input, collide, draw.
//   phase input:   pressed(left), -player(X, Y) => X > 0 | player(X - 1, Y).  ...
//   phase collide: player(X, Y), -coin(X, Y), -score(N) => score(N + 1), sound(blip).
//   phase draw:    ...

#include <Arduboy2.h>
#include <ArduboyTones.h>

Arduboy2 arduboy;
ArduboyTones tones(arduboy.audio.enabled);

static const uint8_t TILE = 8;
static const uint8_t FPS = 30;

// ---- assets (Sprites format: width, height, then column bytes per page) ----

const uint8_t PROGMEM hero_pic[] = {
  8, 8,
  0x3C, 0x42, 0x95, 0xA1, 0xA1, 0x95, 0x42, 0x3C,
};

// Two frames: each shows for max(1, FPS / 2) frames.
const uint8_t PROGMEM coin_pic[] = {
  4, 4,
  0x06, 0x0F, 0x0F, 0x06,
  0x00, 0x06, 0x06, 0x00,
};
static const uint8_t COIN_PIC_FRAMES = 2;

const uint16_t PROGMEM blip[] = { 1200, 40, 1800, 60, TONES_END };

// ---- store ----

// player: pool, cap 1 (key()).
static struct { int8_t x, y; } player[1];
static bool player_live[1], player_born[1];

// coin: set over 0..15 x 0..6 (domain 112), bit planes live and born.
static uint8_t coin_live[14], coin_born[14];

// score: pool, cap 1.
static uint8_t score_n[1];
static bool score_live[1], score_born[1];

static uint16_t frame_count = 0;

static inline bool bit_get(const uint8_t *p, uint16_t i) { return p[i >> 3] & (1 << (i & 7)); }
static inline void bit_set(uint8_t *p, uint16_t i) { p[i >> 3] |= (1 << (i & 7)); }
static inline void bit_clr(uint8_t *p, uint16_t i) { p[i >> 3] &= ~(1 << (i & 7)); }
static inline uint16_t coin_index(int32_t x, int32_t y) { return (uint16_t)(x * 7 + y); }

static void player_insert(int32_t x, int32_t y) {
  if (player_live[0] || player_born[0]) return;  // key conflict: dropped
  player[0].x = (int8_t)constrain(x, 0, 15);
  player[0].y = (int8_t)constrain(y, 0, 6);
  player_born[0] = true;
}

static void score_insert(int32_t n) {
  if (score_live[0] || score_born[0]) return;
  score_n[0] = (uint8_t)constrain(n, 0, 255);
  score_born[0] = true;
}

static void coin_insert(int32_t x, int32_t y) {
  bit_set(coin_born, coin_index(x, y));
}

static void commit() {
  if (player_born[0]) { player_live[0] = true; player_born[0] = false; }
  if (score_born[0]) { score_live[0] = true; score_born[0] = false; }
  for (uint8_t i = 0; i < sizeof coin_live; i++) {
    coin_live[i] |= coin_born[i];
    coin_born[i] = 0;
  }
}

// ---- phases ----

static void move(int8_t dx, int8_t dy, uint8_t button) {
  if (!arduboy.justPressed(button) || !player_live[0]) return;
  int32_t X = player[0].x, Y = player[0].y;
  int32_t NX = X + dx, NY = Y + dy;
  if (NX < 0 || NX > 15 || NY < 0 || NY > 6) return;
  player_live[0] = false;  // removed
  player_insert(NX, NY);
}

static void step_input() {
  move(-1, 0, LEFT_BUTTON);
  move(1, 0, RIGHT_BUTTON);
  move(0, -1, UP_BUTTON);
  move(0, 1, DOWN_BUTTON);
}

static void step_collide() {
  if (!player_live[0] || !score_live[0]) return;
  int32_t X = player[0].x, Y = player[0].y;
  uint16_t c = coin_index(X, Y);
  if (!bit_get(coin_live, c)) return;
  bit_clr(coin_live, c);
  score_live[0] = false;
  score_insert(score_n[0] + 1);
  tones.tones(blip);
}

static void step_draw() {
  uint8_t p = max(1, FPS / COIN_PIC_FRAMES);
  uint8_t coin_frame = (frame_count / p) % COIN_PIC_FRAMES;
  for (uint8_t x = 0; x < 16; x++)
    for (uint8_t y = 0; y < 7; y++)
      if (bit_get(coin_live, coin_index(x, y)))
        Sprites::drawSelfMasked(x * TILE + 2, y * TILE + 2, coin_pic, coin_frame);
  if (player_live[0])
    Sprites::drawSelfMasked(player[0].x * TILE, player[0].y * TILE, hero_pic, 0);
  arduboy.drawRect(0, 0, 128, 56);
  if (score_live[0]) {
    arduboy.setCursor(0, 56);
    arduboy.print(F("Score"));
    arduboy.setCursor(36, 56);
    arduboy.print(score_n[0]);
  }
}

// ---- main ----

static void init_facts() {
  player_insert(1, 1);
  score_insert(0);
  coin_insert(5, 1);
  coin_insert(10, 3);
  coin_insert(3, 5);
  commit();
}

void setup() {
  arduboy.begin();
  arduboy.setFrameRate(FPS);
  init_facts();
}

void loop() {
  if (!arduboy.nextFrame()) return;
  arduboy.pollButtons();
  arduboy.clear();
  step_input();   commit();
  step_collide(); commit();
  step_draw();    commit();
  arduboy.display();
  frame_count++;
}
