#include "probe.h"
static int token(int slot) {
  static int t[IZ_SAYI]; static bool ok[IZ_SAYI];
  if (!ok[slot]) {
    char n[64]; snprintf(n, sizeof n, "com.solen.probe.iz.%d", slot);
    if (notify_register_check(n, &t[slot])) return -1;
    ok[slot] = true;
  }
  return t[slot];
}
void iz_yaz(int slot, uint64_t v) { int t = token(slot); if (t >= 0) notify_set_state(t, v); }
uint64_t iz_oku(int slot) { uint64_t v = 0; int t = token(slot); if (t >= 0) notify_get_state(t, &v); return v; }
void iz_metin(const char *s) {  // Her durum 8 bayt taşır; toplam 192 bayt metin.
  for (int i = IZ_METIN; i < IZ_SAYI; i++) {
    uint64_t v = 0;
    for (int b = 0; b < 8 && *s; b++) v |= (uint64_t)(uint8_t)*s++ << (8 * b);
    iz_yaz(i, v);
  }
}
