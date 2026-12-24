// Star catch, written by hand in C++ for the Arduboy, for comparison with
// the Ruleboy version in docs/tutorial/step5.rboy. Same game: move the
// basket with left and right, catch the falling stars; three missed stars
// end the game, and A starts a new one.

#include <Arduboy2.h>
#include <ArduboyTones.h>

Arduboy2 arduboy;
ArduboyTones sound(arduboy.audio.enabled);

// Sprites: width, height, then one byte per column, top row in bit 0.
const uint8_t basketPic[] PROGMEM = {
  12, 4,
  0x07, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x07,
};
const uint8_t starPic[] PROGMEM = { 3, 3, 0x02, 0x07, 0x02 };

const uint16_t blip[] PROGMEM = { 1500, 30, 2000, 50, TONES_END };
const uint16_t thud[] PROGMEM = { 200, 120, TONES_END };

const uint8_t maxStars = 3;
const uint8_t basketY = 60;
const uint8_t ground = 60;      // a star at this height is missed

struct Star {
  bool live;
  uint8_t x, y;
};

Star stars[maxStars];
uint8_t basketX;
uint16_t score;
uint8_t misses;
bool gameOver;
uint16_t frame;                 // frames since power-on

void newGame() {
  basketX = 58;
  score = 0;
  misses = 0;
  gameOver = false;
  for (Star &s : stars) s.live = false;
}

void setup() {
  arduboy.begin();
  arduboy.setFrameRate(30);
  arduboy.initRandomSeed();
  newGame();
}

// Once a second, a new star at the top, if fewer than three are falling.
void spawnStar() {
  if (frame % 30 != 0) return;
  for (Star &s : stars) {
    if (!s.live) {
      s.live = true;
      s.x = random(0, 125);
      s.y = 0;
      return;
    }
  }
}

void loop() {
  if (!arduboy.nextFrame()) return;
  arduboy.pollButtons();

  bool caught = false, missed = false;

  if (!gameOver) {
    // Move the basket; if both arrows are held, left wins.
    if (arduboy.pressed(LEFT_BUTTON) && basketX >= 2) basketX -= 2;
    else if (arduboy.pressed(RIGHT_BUTTON) && basketX <= 114) basketX += 2;

    spawnStar();

    // Every other frame, each star falls a pixel; at the ground it's missed.
    for (Star &s : stars) {
      if (!s.live) continue;
      if (s.y >= ground) {
        s.live = false;
        misses++;
        missed = true;
      } else if (frame % 2 == 0) {
        s.y++;
      }
    }

    // A star touching the basket is caught.
    for (Star &s : stars) {
      if (s.live && arduboy.collide(Rect(s.x, s.y, 3, 3), Rect(basketX, basketY, 12, 4))) {
        s.live = false;
        score++;
        caught = true;
      }
    }

    if (misses >= 3) gameOver = true;
  } else if (arduboy.justPressed(A_BUTTON)) {
    newGame();
  }

  arduboy.clear();
  Sprites::drawSelfMasked(basketX, basketY, basketPic, 0);
  for (Star &s : stars) {
    if (s.live) Sprites::drawSelfMasked(s.x, s.y, starPic, 0);
  }
  arduboy.setCursor(0, 0);
  arduboy.print(F("Score"));
  arduboy.setCursor(36, 0);
  arduboy.print(score);
  arduboy.setCursor(80, 0);
  arduboy.print(F("Miss"));
  arduboy.setCursor(110, 0);
  arduboy.print(misses);
  if (gameOver) {
    arduboy.fillRect(28, 22, 72, 20, BLACK);
    arduboy.setCursor(37, 24);
    arduboy.print(F("Game over"));
    arduboy.setCursor(37, 32);
    arduboy.print(F("A: again"));
  }
  if (caught) sound.tones(blip);
  if (missed) sound.tones(thud);
  arduboy.display();

  frame++;
}
