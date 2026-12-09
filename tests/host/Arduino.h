// Minimal Arduino shim so Adafruit_GFX canvases and the firmware's drawing code
// compile on a desktop for preview rendering. Not used on the device.
#pragma once
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <ctime>
#include <algorithm>
#include <string>
#include "Print.h"
// Tiny String stand-in (only what Adafruit_GFX's getTextBounds(String) needs).
class String : public std::string { public: using std::string::string; String(const std::string& s) : std::string(s) {} unsigned int length() const { return size(); } };
#define radians(d) ((d) * 0.017453292519943295f)
using std::min; using std::max;
typedef bool boolean; typedef uint8_t byte;
#define PROGMEM
#define pgm_read_byte(a) (*(const uint8_t*)(a))
#define pgm_read_word(a) (*(const uint16_t*)(a))
#define pgm_read_dword(a) (*(const uint32_t*)(a))
#define pgm_read_pointer(a) (*(void* const*)(a))
#ifndef PI
#define PI 3.14159265358979f
#endif
extern uint32_t g_fake_millis;
inline uint32_t millis() { return g_fake_millis; }
inline uint32_t esp_random() { return (uint32_t)rand(); }
inline void delay(uint32_t) {}
