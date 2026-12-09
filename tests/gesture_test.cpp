// Host test for the firmware gesture engine. Run: npm run test:gestures
// The GestureEngine block is extracted verbatim from the firmware template.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "gesture_extracted.h"

static int failures = 0;
struct Ev { uint32_t at; bool level; };

// Simulates a touch trace sampled every 5 ms; returns gestures with timestamps.
static std::vector<std::pair<Gesture, uint32_t>> run(std::vector<Ev> trace, uint32_t until, bool ackMode = false, uint32_t ackFrom = 0) {
  GestureEngine g; std::vector<std::pair<Gesture, uint32_t>> out; bool level = false; size_t i = 0;
  for (uint32_t t = 1000; t <= until; t += 5) {
    while (i < trace.size() && trace[i].at <= t) level = trace[i++].level;
    g.ackMode = ackMode && t >= ackFrom;
    Gesture r = g.update(level, t);
    if (r != G_NONE) out.push_back({r, t});
  }
  return out;
}
static std::vector<Ev> taps(uint32_t start, int n, uint32_t down = 120, uint32_t gap = 180) {
  std::vector<Ev> v; uint32_t t = start;
  for (int k = 0; k < n; k++) { v.push_back({t, true}); v.push_back({t + down, false}); t += down + gap; }
  return v;
}
static void expect(const char* name, std::vector<std::pair<Gesture, uint32_t>> got, std::vector<Gesture> want) {
  bool ok = got.size() == want.size();
  for (size_t k = 0; ok && k < got.size(); k++) ok = got[k].first == want[k];
  printf("%s - %s (got:", ok ? "ok  " : "FAIL", name);
  for (auto& g : got) printf(" %d@%u", g.first, g.second);
  printf(")\n");
  if (!ok) failures++;
}
static std::vector<Ev> hold(uint32_t start, uint32_t ms) { return {{start, true}, {start + ms, false}}; }

int main() {
  expect("single tap -> TAP1", run(taps(1100, 1), 3000), {G_TAP1});
  expect("double tap -> TAP2", run(taps(1100, 2), 3000), {G_TAP2});
  expect("triple tap -> TAP3", run(taps(1100, 3), 4000), {G_TAP3});
  expect("four taps -> nothing", run(taps(1100, 4), 4000), {});
  expect("hold 2.5 s -> HOLD", run(hold(1100, 2500), 6000), {G_HOLD});
  expect("hold 3.0 s -> HOLD", run(hold(1100, 3000), 6000), {G_HOLD});
  expect("hold 1.0 s (ambiguous) -> nothing", run(hold(1100, 1000), 4000), {});
  expect("hold 8 s (between) -> nothing", run(hold(1100, 8000), 12000), {});
  expect("hold 10.5 s -> PORTAL only, never HOLD", run(hold(1100, 10500), 14000), {G_PORTAL});
  expect("hold 20 s -> exactly one PORTAL", run(hold(1100, 20000), 24000), {G_PORTAL});
  // Contact bounce: 10 ms glitches around a single tap must not add taps.
  std::vector<Ev> bouncy = {{1100, true}, {1110, false}, {1115, true}, {1240, false}, {1248, true}, {1252, false}};
  expect("bouncy single tap -> TAP1", run(bouncy, 3000), {G_TAP1});
  // 15 ms spike (shorter than debounce) -> nothing
  expect("noise spike -> nothing", run({{1100, true}, {1115, false}}, 3000), {});
  // Unread message on screen: first tap acknowledges immediately, follow-up taps are swallowed.
  expect("ack mode: tap -> ACK", run(taps(1100, 1), 3000, true), {G_ACK});
  expect("ack mode: double tap -> one ACK only", run(taps(1100, 2), 3000, true), {G_ACK});
  expect("ack mode: 10 s hold -> PORTAL (no ACK)", run(hold(1100, 10500), 14000, true), {G_PORTAL});
  // Message arrives between taps of a sequence: nothing is sent.
  expect("message arrives mid-sequence -> nothing", run(taps(1100, 2), 3000, true, 1300), {});
  // Lockout: two separate single taps 600 ms apart -> second ignored (prevents double sends).
  auto twoTaps = taps(1100, 1); auto more = taps(1100 + 120 + 420 + 300, 1);  twoTaps.insert(twoTaps.end(), more.begin(), more.end());
  auto r = run(twoTaps, 4000);
  expect("tap during lockout -> ignored", r, {G_TAP1});
  // Two single taps 3 s apart -> two TAP1.
  auto spaced = taps(1100, 1); auto later = taps(4100, 1); spaced.insert(spaced.end(), later.begin(), later.end());
  expect("two taps 3 s apart -> TAP1, TAP1", run(spaced, 7000), {G_TAP1, G_TAP1});
  // After the last message is acknowledged, an immediate extra tap must not send LOVE.
  expect("ack then quick tap as screen returns to idle -> ACK only", run(taps(1100, 2), 3000, true, 0) , {G_ACK});
  // Slow deliberate taps on two queued messages acknowledge both, one at a time.
  auto twoAcks = taps(1100, 1); auto a2 = taps(2400, 1); twoAcks.insert(twoAcks.end(), a2.begin(), a2.end());
  expect("two messages, two deliberate taps -> ACK, ACK", run(twoAcks, 4000, true), {G_ACK, G_ACK});
  printf(failures ? "\n%d FAILED\n" : "\nall gesture tests passed\n", failures);
  return failures ? 1 : 0;
}
