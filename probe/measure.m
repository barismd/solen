// Measures the real limits of a process: memory quota, address space, entitlements, and whether the engine's layout fits. Never forces or crashes anything.
#include "probe.h"
#define GiB (1ull << 30)
#define TAG(t) ((int)((unsigned)(t) << 24))
void appendf(char *out, size_t cap, const char *fmt, ...) {
  size_t n = strlen(out);
  if (n + 1 >= cap) return;
  va_list a; va_start(a, fmt); vsnprintf(out + n, cap - n, fmt, a); va_end(a);
}
static void sys_str(const char *k, char *b, size_t n) {
  size_t l = n - 1; b[0] = 0;
  if (sysctlbyname(k, b, &l, 0, 0)) snprintf(b, n, "?"); else b[l] = 0;
}
// Asks the kernel for an aligned reservation (PROT_NONE). Returns kern_return_t: 0 success, 3 no space.
static int reserve(uint64_t size, uint64_t mask, int tag, uint64_t *at) {
  *at = 0;
  return mach_vm_map(mach_task_self_, at, size, mask, 1 /* ANYWHERE */ | TAG(tag), 0, 0, 0, 0, 7, 1);
}
static void release(uint64_t at, uint64_t size) { mach_vm_deallocate(mach_task_self_, at, size); }

// Held from before main(), exactly where the engine has to take V8's 4 GiB cage: before anything else can land there.
static uint64_t g_cage; static int g_cage_kr = -1;
__attribute__((constructor)) static void hold_cage(void) { g_cage_kr = reserve(4 * GiB, 4 * GiB - 1, 255, &g_cage); }

// Walks the kernel's region list; prints the limits once and the largest gaps.
static void gaps(char *o, size_t cap, bool limits, int count) {
  // task_vm_info rev2: 42 32-bit words; byte offsets phys_footprint@144, min_address@152, max_address@160.
  uint32_t ti[42] = {0}; unsigned n = 42;
  int kr = task_info(mach_task_self_, 22, ti, &n);
  uint64_t lo = ti[38] | (uint64_t)ti[39] << 32, hi = ti[40] | (uint64_t)ti[41] << 32;
  if (limits) appendf(o, cap, "address_limits kr=%d min=0x%llx max=0x%llx\n", kr, lo, hi);
  if (kr || n < 42 || hi <= lo) return;
  struct { uint64_t at, size; } gap[8] = {{0}};
  uint64_t pos = lo, total = 0;
  while (pos < hi) {
    uint64_t at = pos, size = 0; uint32_t info[9]; unsigned c = 9, port = 0;
    int last = mach_vm_region(mach_task_self_, &at, &size, 9, info, &c, &port);
    uint64_t end = last || at > hi ? hi : at;
    if (end > pos) {
      uint64_t g = end - pos; total += g;
      for (int i = 0; i < 8; i++) if (g > gap[i].size) {
        for (int j = 7; j > i; j--) gap[j] = gap[j - 1];
        gap[i].at = pos; gap[i].size = g; break;
      }
    }
    if (last || at >= hi || !size) break;
    pos = at + size;
  }
  appendf(o, cap, "free_MB=%llu gaps:", total >> 20);
  for (int i = 0; i < count && gap[i].size; i++) appendf(o, cap, " 0x%llx+%llu", gap[i].at, gap[i].size >> 20);
  appendf(o, cap, "\n");
}
extern id MTLCreateSystemDefaultDevice(void);
static uint64_t g_at[7]; static const uint64_t kMB[7] = {1024, 32, 32, 32, 32, 128, 512};
static void engine_layout(char *o, size_t cap) {
  appendf(o, cap, "early_cage kr=%d @0x%llx\n", g_cage_kr, g_cage);
  // The planned layout: two PartitionAlloc pools, V8's pointer tables, the Wasm code pointer table and one 512 MiB Wasm memory.
  static const char *const name[7] = {"pools", "table", "table", "table", "table", "wasm_table", "wasm_memory"};
  bool ok = !g_cage_kr;
  appendf(o, cap, "engine:");
  for (int i = 0; i < 7; i++) {
    int kr = reserve(kMB[i] << 20, i ? 0 : GiB - 1, i ? 255 : 254, &g_at[i]);
    if (kr) { ok = false; g_at[i] = 0; }
    if (kr || i == 0 || i > 4) appendf(o, cap, " %s=%s@0x%llx", name[i], kr ? "NO" : "ok", g_at[i]);
  }
  appendf(o, cap, " => %s\n", ok ? "FITS" : "DOES NOT FIT");
  appendf(o, cap, "left: "); gaps(o, cap, false, 3);
  static uint64_t w[64]; int workers = 0;  // Each further V8 isolate (web worker) needs four tables.
  while (workers < 64 && !reserve(128ull << 20, 0, 255, &w[workers])) workers++;
  for (int i = 0; i < workers; i++) release(w[i], 128ull << 20);
  appendf(o, cap, "extra_isolates=%d%s\n", workers, workers == 64 ? "+" : "");
}
static bool metal_works(char *o, size_t cap) {
  id dev = MTLCreateSystemDefaultDevice(), buf = [dev newBufferWithLength:64 << 20 options:0];
  if (buf) *(volatile int *)[buf contents] = 1;
  appendf(o, cap, "%s buffer_64MB=%s", dev ? [[dev name] UTF8String] : "NO", buf ? "ok" : "NO");
  [buf release];
  return buf != nil;
}
// Graphics must still work while the engine's ranges are held. If not, a second try without them tells a full address space from a
// refusing sandbox. Runs last because it is the one step that has never run on a device.
void solen_metal(char *o, size_t cap) {
  appendf(o, cap, "metal=");
  bool ok = metal_works(o, cap);
  for (int i = 0; i < 7; i++) if (g_at[i]) { release(g_at[i], kMB[i] << 20); g_at[i] = 0; }
  if (!ok) { appendf(o, cap, " after_release="); metal_works(o, cap); }
  appendf(o, cap, "\n");
}
static bool has(const char *b, size_t n, const char *s) {
  size_t l = strlen(s);
  for (size_t i = 0; i + l <= n; i++) { size_t k = 0; while (k < l && b[i + k] == s[k]) k++; if (k == l) return true; }
  return false;
}
static void entitlements(char *o, size_t cap) {
  static char b[16384];
  int r = csops(getpid(), 7, b, sizeof b);
  if (r) { appendf(o, cap, "entitlements: errno=%d\n", *__error()); return; }
  appendf(o, cap, "entitlements: increased_memory=%s extended_addressing=%s app_group=%s\n", has(b, sizeof b, "increased-memory-limit") ? "YES" : "no",
          has(b, sizeof b, "extended-virtual-addressing") ? "YES" : "no", has(b, sizeof b, "application-groups") ? "YES" : "no");
}
void solen_measure(char *o, size_t cap, bool full) {
  char a[64], b[64], c[64]; uint64_t mem = 0; size_t l = sizeof mem;
  if (full) {
    sys_str("hw.machine", a, sizeof a); sys_str("kern.osproductversion", b, sizeof b); sys_str("kern.osversion", c, sizeof c);
    sysctlbyname("hw.memsize", &mem, &l, 0, 0);
    unsigned fl = 0; csops(getpid(), 0, &fl, sizeof fl);
    appendf(o, cap, "device=%s iOS=%s (%s) ram_MB=%llu get_task_allow=%d debugged=%d\n", a, b, c, mem >> 20, !!(fl & 4), !!(fl & 0x10000000));
    entitlements(o, cap);
  }
  appendf(o, cap, "pid=%d available_memory_MB=%zu\n", getpid(), os_proc_available_memory() >> 20);
  gaps(o, cap, true, 3);
  engine_layout(o, cap);
}
