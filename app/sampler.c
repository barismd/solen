// For tests, with --solen-sample=N or =N:NAME: after N seconds notes every millisecond where the thread of that name (or the one that runs the pages) is, for 40 seconds,
// and writes the addresses to solen-samples.bin in the app's documents. Records: 64-bit numbers, program counter first, then the callers, then 0.
// The file begins with the pairs address and name length + name of the loaded images, then 0.
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
int dprintf(int, const char *, ...); int snprintf(char *, size_t, const char *, ...); char *getenv(const char *); int usleep(unsigned); uint64_t clock_gettime_nsec_np(int);
int open(const char *, int, ...); int close(int); long write(int, const void *, size_t); size_t strlen(const char *); int strncmp(const char *, const char *, size_t); void *malloc(size_t);
int pthread_create(void **, const void *, void *(*)(void *), void *); int pthread_detach(void *); void *pthread_from_mach_thread_np(unsigned); int pthread_getname_np(void *, char *, size_t);
extern unsigned mach_task_self_; int task_threads(unsigned, unsigned **, unsigned *); int thread_suspend(unsigned); int thread_resume(unsigned); int thread_get_state(unsigned, int, void *, unsigned *);
uint32_t _dyld_image_count(void); const void *_dyld_get_image_header(uint32_t); const char *_dyld_get_image_name(uint32_t);
enum { SIZE = 24 << 20, DEPTH = 60 };

static unsigned find(const char *name) {
  unsigned *threads = 0, count = 0; if (task_threads(mach_task_self_, &threads, &count)) return 0;
  for (unsigned i = 0; i < count; i++) { char text[64] = ""; void *p = pthread_from_mach_thread_np(threads[i]); if (p && !pthread_getname_np(p, text, sizeof text) && !strncmp(text, name, strlen(name))) return threads[i]; }
  return 0;
}
static const char *name = "Chrome_InProcRendererThread";
static void *run(void *after) {
  static struct { uint64_t x[29], fp, lr, sp, pc; uint32_t cpsr, flags; } s;
  for (long i = (long)after; i > 0; i--) usleep(1000000);
  const unsigned thread = find(name); uint64_t *data = malloc(SIZE); size_t n = 0, samples = 0; const size_t room = SIZE / 8 - DEPTH - 2;
  if (!thread || !data) { dprintf(2, "[sampler] no thread\n"); return 0; }
  dprintf(2, "[sampler] starts\n");
  const uint64_t end = clock_gettime_nsec_np(8) + 40000000000ull;
  while (clock_gettime_nsec_np(8) < end && n < room) {
    usleep(1000);
    unsigned count = sizeof s / 4; if (thread_suspend(thread)) break;
    if (!thread_get_state(thread, 6, &s, &count)) {  // ARM_THREAD_STATE64
      data[n++] = s.pc; data[n++] = s.lr & 0xfffffffffull; uint64_t frame = s.fp, low = s.sp;
      for (int i = 0; i < DEPTH - 3 && frame >= low && frame < low + (16 << 20) && !(frame & 7); i++) {
        const uint64_t *f = (const uint64_t *)frame; if (!f[1]) break;
        data[n++] = f[1] & 0xfffffffffull; low = frame + 8; frame = f[0];
      }
      data[n++] = 0; samples++;
    }
    thread_resume(thread);
  }
  char path[1024]; snprintf(path, sizeof path, "%s/Documents/solen-samples.bin", getenv("HOME")); int file = open(path, 0x601, 0600);
  for (uint32_t i = 0; i < _dyld_image_count(); i++) {
    const char *name = _dyld_get_image_name(i); const uint64_t head[2] = {(uint64_t)_dyld_get_image_header(i), strlen(name)};
    write(file, head, 16); write(file, name, head[1]);
  }
  const uint64_t zero = 0; write(file, &zero, 8); write(file, data, n * 8); close(file);
  dprintf(2, "[sampler] %d samples written\n", (int)samples);
  return 0;
}
void solen_sample(int after, const char *of) { void *t; if (of) name = of; if (!pthread_create(&t, 0, run, (void *)(long)after)) pthread_detach(t); }
