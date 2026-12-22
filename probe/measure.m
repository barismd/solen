// Measures the real limits of a process: memory quota, address space map, JIT state. Never forces or crashes anything.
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

static void address_map(char *o, size_t cap) {
  // task_vm_info rev2: 42 32-bit words; byte offsets phys_footprint@144, min_address@152, max_address@160.
  uint32_t ti[42] = {0}; unsigned n = 42;
  int kr = task_info(mach_task_self_, 22, ti, &n);
  uint64_t lo = ti[38] | (uint64_t)ti[39] << 32, hi = ti[40] | (uint64_t)ti[41] << 32;
  appendf(o, cap, "address_limits kr=%d n=%u min=0x%llx max=0x%llx (%llu GiB)\n", kr, n, lo, hi, hi >> 30);
  if (kr || n < 42 || hi <= lo) return;
  struct { uint64_t at, size; } gap[8] = {{0}};
  static uint64_t freeb[128]; for (int i = 0; i < 128; i++) freeb[i] = 0;
  uint64_t pos = lo, total = 0; int regions = 0, last = 0;
  while (pos < hi) {
    uint64_t at = pos, size = 0; uint32_t info[9]; unsigned c = 9, port = 0;
    last = mach_vm_region(mach_task_self_, &at, &size, 9, info, &c, &port);
    uint64_t end = last || at > hi ? hi : at;
    if (end > pos) {
      uint64_t g = end - pos; total += g;
      for (uint64_t a = pos; a < end;) {
        uint64_t next = (a / GiB + 1) * GiB; if (next > end) next = end;
        if (a / GiB < 128) freeb[a / GiB] += next - a;
        a = next;
      }
      for (int i = 0; i < 8; i++) if (g > gap[i].size) {
        for (int j = 7; j > i; j--) gap[j] = gap[j - 1];
        gap[i].at = pos; gap[i].size = g; break;
      }
    }
    if (last || at >= hi || !size) break;
    regions++; pos = at + size;
  }
  char m[129];
  for (int i = 0; i < 128; i++) m[i] = i * GiB >= hi ? ' ' : freeb[i] == GiB ? '.' : freeb[i] ? '+' : '#';
  m[128] = 0;
  appendf(o, cap, "regions=%d last_kr=%d free_total_MB=%llu\nmap (1 GiB each; . free, + partly free, # used):\n%.32s|\n%.32s|\n%.32s|\n%.32s|\n", regions, last, total >> 20, m, m + 32, m + 64, m + 96);
  for (int i = 0; i < 8 && gap[i].size >= GiB / 4; i++) appendf(o, cap, "gap 0x%llx + %llu MB\n", gap[i].at, gap[i].size >> 20);
}
static void reservations(char *o, size_t cap) {
  // Largest size-aligned range: untagged (0), PartitionAlloc's tag (254), V8's tag (255).
  const int tags[] = {0, 254, 255};
  for (int t = 0; t < 3; t++) {
    appendf(o, cap, "aligned tag=%d:", tags[t]);
    for (uint64_t mb = 32768; mb >= 256; mb /= 2) {
      uint64_t at, size = mb << 20; int kr = reserve(size, size - 1, tags[t], &at);
      if (!kr) { appendf(o, cap, " %lluMB@0x%llx", mb, at); release(at, size); break; }
      appendf(o, cap, " %lluMB:kr%d", mb, kr);
    }
    appendf(o, cap, "\n");
  }
  // Chromium layout: PartitionAlloc's double pool must fit while the 4 GiB V8 pointer cage is held.
  uint64_t cage = 0; int ck = reserve(4 * GiB, 4 * GiB - 1, 255, &cage);
  appendf(o, cap, "chromium: v8_4GiB kr=%d @0x%llx; pool", ck, cage);
  bool pool = false;
  for (uint64_t mb = 32768; mb >= 512 && !pool; mb /= 2) {
    uint64_t at, size = mb << 20;
    if (!reserve(size, size - 1, 254, &at)) { appendf(o, cap, " 2x%lluMB@0x%llx", mb / 2, at); release(at, size); pool = true; }
  }
  if (!pool) appendf(o, cap, " NONE");
  if (!ck) release(cage, 4 * GiB);
  appendf(o, cap, " => %s\n", !ck && pool ? "FITS" : "DOES NOT FIT");
  // Shows why probe 1.0 reported everything as used: is the mmap hint honoured?
  const int fds[] = {-1, TAG(254)};
  for (int i = 0; i < 2; i++) {
    void *p = mmap((void *)(12 * GiB), GiB, 0, 0x0002 | 0x1000, fds[i], 0);
    appendf(o, cap, "mmap hint=0x300000000 %s -> %p errno=%d\n", i ? "tagged" : "untagged", p, p == (void *)-1 ? *__error() : 0);
    if (p != (void *)-1) munmap(p, GiB);
  }
}
void solen_measure(char *o, size_t cap) {
  char a[64], b[64], c[64]; uint64_t mem = 0; size_t l = sizeof mem;
  sys_str("hw.machine", a, sizeof a); sys_str("kern.osproductversion", b, sizeof b); sys_str("kern.osversion", c, sizeof c);
  sysctlbyname("hw.memsize", &mem, &l, 0, 0);
  appendf(o, cap, "device=%s iOS=%s (%s) ram_MB=%llu\n", a, b, c, mem >> 20);
  appendf(o, cap, "pid=%d available_memory_MB=%zu\n", getpid(), os_proc_available_memory() >> 20);
  unsigned fl = 0; int r = csops(getpid(), 0, &fl, sizeof fl);
  appendf(o, cap, "cs=%d:0x%08x get_task_allow=%d debugged=%d\n", r, fl, !!(fl & 4), !!(fl & 0x10000000));
  address_map(o, cap);
  reservations(o, cap);
  void *p = mmap(0, 16384, 7, 0x0002 | 0x1000 | 0x0800, -1, 0);
  int e1 = p == (void *)-1 ? *__error() : 0;
  if (!e1) munmap(p, 16384);
  p = mmap(0, 16384, 3, 0x0002 | 0x1000, -1, 0);
  int e2 = -1;
  if (p != (void *)-1) { *(volatile unsigned *)p = 0xD65F03C0; e2 = mprotect(p, 16384, 5) ? *__error() : 0; munmap(p, 16384); }
  appendf(o, cap, "MAP_JIT_errno=%d RW->RX_errno=%d\n", e1, e2);
}
