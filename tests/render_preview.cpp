// Renders the firmware's real LCD drawing code to PPM frames on a desktop.
// Build/run: npm run preview:lcd   (writes previews/lcd/*.png)
#include "Arduino.h"
#include <Adafruit_GFX.h>
#include <cstdio>
#include <string>
uint32_t g_fake_millis = 0;

// Pink identity for previews.
#define DEVICE_ID "PANDA_01"
#define PANDA_OWNER "Mim"
#define PANDA_PARTNER "Ashraful"
#define PANDA_TITLE "MIM'S PANDA"
#define PANDA_SETUP_AP "PinkPanda-Setup"
#ifndef PANDA_CHEEK
#define PANDA_CHEEK 0xFBB6
#define PANDA_HEART 0xFA8A
#endif
#include <Fonts/FreeSansBold9pt7b.h>
#include <Fonts/FreeSansBold12pt7b.h>
#include <Fonts/FreeSansBold24pt7b.h>
#define BLACK 0x0000
#define WHITE 0xFFFF
#define GREEN 0x07E0
#define RED 0xF800
#define YELLOW 0xFFE0
#define TEAR 0x65FF
#define GREY 0x8410
#define DIMGREY 0x39E7
#define NIGHTW 0x5AEB
#define GOLD 0xFEA0
#define ORANGE 0xFC60
#define MINT 0x87F0
#include "hostable_extracted.h"
struct { bool wifi = true, mqtt = true, apiOk = true; uint32_t lastApiOk = 0; int rssi = -58; } net;
#include "gesture_extracted.h"
inline bool timeValid() { return true; }
#include "render_extracted.h"

static uint16_t fb[240 * 240];
static bool showDot = true;
static void frame(void (*draw)(uint32_t), uint32_t now) {
  g_fake_millis = now; net.lastApiOk = now;
  for (bandY = 0; bandY < 240; bandY += BAND_H) {
    band->fillScreen(BLACK); draw(now);
    if (bandY == 0 && showDot) fillCircle(226, 14, 5, GREEN);
    memcpy(&fb[bandY * 240], band->getBuffer(), 240 * BAND_H * 2);
  }
}
static void save(const std::string& name) {
  FILE* f = fopen(("previews/lcd/" + name + ".ppm").c_str(), "wb");
  fprintf(f, "P6 240 240 255\n");
  for (int i = 0; i < 240 * 240; i++) { uint16_t c = fb[i]; uint8_t rgb[3] = {(uint8_t)((c >> 11) << 3), (uint8_t)(((c >> 5) & 63) << 2), (uint8_t)((c & 31) << 3)}; fwrite(rgb, 1, 3, f); }
  fclose(f);
}
static uint8_t curExpr;
static void drawExpr(uint32_t now) { Face f; drawExpression(curExpr, now, f); if (bandHits(170, 240)) text(EXPRESSIONS[curExpr].caption, 120, 208, 2, WHITE); }

int main(int argc, char** argv) {
  band = new GFXcanvas16(240, BAND_H);
  memset(&ui, 0, sizeof(ui)); ui.cheek = PANDA_CHEEK; strcpy(ui.face, "smile"); strcpy(ui.idle, "face"); strcpy(ui.anim, "lively");
  ui.dotAlways = true; strcpy(ui.g1, "LOVE"); strcpy(ui.gH, "HUG"); strcpy(ui.start, "2023-02-14"); strcpy(ui.anniv, "2023-02-14");
  setenv("TZ", "<+06>-6", 1); tzset();
  bool frames = argc > 1;   // with an argument: 12 frames per expression for GIFs
  for (uint8_t e = 0; e < X_COUNT; e++) {
    curExpr = e;
    if (frames) for (int k = 0; k < 12; k++) { frame(drawExpr, 10000 + k * 120); save(std::string(EXPRESSIONS[e].code) + "_" + (k < 10 ? "0" : "") + std::to_string(k)); }
    else { frame(drawExpr, 10450); save(EXPRESSIONS[e].code); }
  }
  // Idle screens
  const char* idles[] = {"face", "clock", "days", "anniversary", "sleep"};
  for (const char* m : idles) { strcpy(ui.idle, m); showDot = strcmp(m, "clock") != 0; frame(drawIdle, 50000); save(std::string("idle_") + m); }
  showDot = false; strcpy(ui.idle, "clock");
  ui.clock24 = true; frame(drawIdle, 50000); save("idle_clock_24h"); ui.clock24 = false;
  net.mqtt = false; frame(drawIdle, 50000); save("idle_clock_wifi_only"); net.mqtt = true;
  net.wifi = false; frame(drawIdle, 50000); save("idle_clock_offline"); net.wifi = true;
  ui.cheek = 0x7E5F; frame(drawIdle, 50000); save("idle_clock_blue"); ui.cheek = PANDA_CHEEK;
  showDot = true;
  strcpy(ui.idle, "face"); strcpy(ui.face, "shy"); frame(drawIdle, 50000); save("idle_face_shy");
  strcpy(ui.face, "smile"); blinker.next = 0; frame(drawIdle, 60050); save("idle_blink");
  frame(drawBoot, 1000); save("boot");
  // Text message on screen
  inboxCount = 2; strcpy(inbox[0].id, "x"); strcpy(inbox[0].payload, "TEXT:Dinner at 8? I booked our favourite place :)");
  inbox[0].at = (uint32_t)time(nullptr) - 600;
  sceneAt = 0; frame(drawMessage, 900); save("message_text");
  strcpy(inbox[0].payload, "HUG"); frame(drawMessage, 900); save("message_hug");
  inboxCount = 1; inbox[0].at = (uint32_t)time(nullptr) - 3 * 86400; strcpy(inbox[0].payload, "LOVE"); frame(drawMessage, 900); save("message_love_older");
  // Every expression as a received message, to check nothing collides with the header
  inboxCount = 1; inbox[0].at = (uint32_t)time(nullptr) - 120;
  for (uint8_t e = 0; e < X_COUNT; e++) { strcpy(inbox[0].payload, EXPRESSIONS[e].code); frame(drawMessage, 900); save(std::string("msg_") + EXPRESSIONS[e].code); }
  // Hold progress
  gestures.state = GestureEngine::PRESSED; gestures.pressAt = 0; frame(drawHold, 2500); save("hold_hug"); frame(drawHold, 7500); save("hold_wifi");
  // Sent
  strcpy(sentPayload, "LOVE"); sentQueued = false; sceneAt = 0; frame(drawSent, 600); save("sent");
  sentQueued = true; frame(drawSent, 600); save("sent_offline");
  // Setup portal with a dummy QR pattern
  qrSize = 29; for (int y = 0; y < 29; y++) for (int x = 0; x < 29; x++) qrGrid[y][x] = ((x * 7 + y * 13) % 5) < 2 || (x < 7 && y < 7) || (x > 21 && y < 7) || (x < 7 && y > 21);
  sceneAt = 0; frame(drawPortal, 20000); save("wifi_setup");
  printf("rendered\n");
}
