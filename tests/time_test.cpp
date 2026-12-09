// Host test for the firmware's ISO-8601 timestamp parser. Run: npm run test:gestures
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cctype>
#include "timeparse_extracted.h"

static int failures = 0;
static void expect(const char* in, uint32_t want) {
  uint32_t got = parseIsoUtc(in);
  if (got != want) { failures++; printf("FAIL %-40s got %u want %u\n", in ? in : "(null)", got, want); }
  else printf("ok   %s\n", in ? in : "(null)");
}
int main() {
  expect("2026-12-09T15:41:02.123456+00:00", 1796830862u);
  expect("2026-12-09T15:41:02Z", 1796830862u);
  expect("2026-12-09 21:41:02+06:00", 1796830862u);       // Asia/Dhaka offset
  expect("2026-12-09T10:41:02.5-05:00", 1796830862u);
  expect("2024-02-29T00:00:00+00:00", 1709164800u);       // leap day
  expect("2027-01-01T00:00:00Z", 1798761600u);
  expect("", 0); expect(nullptr, 0); expect("not a date", 0); expect("2026-13-01T00:00:00Z", 0);
  printf(failures ? "%d timestamp test(s) failed\n" : "all timestamp tests passed\n", failures);
  return failures ? 1 : 0;
}
