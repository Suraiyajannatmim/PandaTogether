#pragma once
#include <stdint.h>
enum Gesture : uint8_t { G_NONE, G_TAP1, G_TAP2, G_TAP3, G_HOLD, G_PORTAL, G_ACK };
struct GestureEngine {
  // Timing (ms)
  static const uint32_t DEBOUNCE = 30, TAP_MAX = 500, TAP_GAP = 420, HOLD_MIN = 1800, HOLD_MAX = 6000,
                        PORTAL_MS = 10000, ACK_MAX = 6000, LOCKOUT = 900;
  enum State : uint8_t { IDLE, PRESSED, WAIT_NEXT };
  State state = IDLE;
  bool raw = false, stable = false;
  uint32_t rawSince = 0, pressAt = 0, releaseAt = 0, lockUntil = 0;
  uint8_t taps = 0;
  bool portalFired = false;
  bool ackMode = false;        // true while an unread message is on screen

  bool pressed() const { return stable; }
  uint32_t heldFor(uint32_t now) const { return (state == PRESSED) ? now - pressAt : 0; }
  bool waiting() const { return state == WAIT_NEXT; }

  // Feed the current pin level; returns at most one gesture per call.
  Gesture update(bool level, uint32_t now) {
    if (level != raw) { raw = level; rawSince = now; }
    if (raw != stable && now - rawSince >= DEBOUNCE) {
      stable = raw;
      return stable ? onPress(now) : onRelease(now);
    }
    if (state == PRESSED && !portalFired && now - pressAt >= PORTAL_MS) { portalFired = true; return G_PORTAL; }
    // A message appeared in the middle of a tap sequence: cancel it and swallow the
    // remaining taps, so nothing is sent and nothing unseen is acknowledged.
    if (state == WAIT_NEXT && ackMode) { reset(); lockUntil = now + LOCKOUT; return G_NONE; }
    if (state == WAIT_NEXT && now - releaseAt > TAP_GAP) {
      uint8_t n = taps; reset();
      lockUntil = now + LOCKOUT;
      return n == 1 ? G_TAP1 : n == 2 ? G_TAP2 : n == 3 ? G_TAP3 : G_NONE;  // 4+ taps: ignored
    }
    return G_NONE;
  }
  void reset() { state = IDLE; taps = 0; portalFired = false; }

 private:
  Gesture onPress(uint32_t now) {
    if (state == IDLE) taps = 0;
    state = PRESSED; pressAt = now; portalFired = false;
    return G_NONE;
  }
  Gesture onRelease(uint32_t now) {
    if (state != PRESSED) { reset(); return G_NONE; }
    uint32_t d = now - pressAt;
    if (portalFired) { reset(); return G_NONE; }                   // 10 s press never becomes a hug
    if ((int32_t)(now - lockUntil) < 0) { reset(); return G_NONE; } // one gesture → one action
    if (ackMode) {                                                 // tap acknowledges immediately
      reset();
      if (d < ACK_MAX) { lockUntil = now + LOCKOUT; return G_ACK; }
      return G_NONE;
    }
    if (d <= TAP_MAX) { taps++; state = WAIT_NEXT; releaseAt = now; return G_NONE; }
    if (d >= HOLD_MIN && d < HOLD_MAX && taps == 0) { reset(); lockUntil = now + LOCKOUT; return G_HOLD; }
    reset();                                                       // ambiguous length: ignore
    return G_NONE;
  }
};
