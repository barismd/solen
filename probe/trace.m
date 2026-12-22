#include "probe.h"
static int token(int slot) {
  static int t[T_COUNT]; static bool ok[T_COUNT];
  if (!ok[slot]) {
    char n[64]; snprintf(n, sizeof n, "com.solen.probe.trace.%d", slot);
    if (notify_register_check(n, &t[slot])) return -1;
    ok[slot] = true;
  }
  return t[slot];
}
void trace_set(int slot, uint64_t v) { int t = token(slot); if (t >= 0) notify_set_state(t, v); }
uint64_t trace_get(int slot) { uint64_t v = 0; int t = token(slot); if (t >= 0) notify_get_state(t, &v); return v; }
void trace_text(const char *s) {  // Each state carries 8 bytes; 192 bytes of text in total.
  for (int i = T_TEXT; i < T_COUNT; i++) {
    uint64_t v = 0;
    for (int b = 0; b < 8 && *s; b++) v |= (uint64_t)(uint8_t)*s++ << (8 * b);
    trace_set(i, v);
  }
}
