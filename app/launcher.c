// The program iOS starts. It prepares a log the user can reach in the Files app, chooses the engine's switches and enters the
// engine. It is built separately from the engine, on any computer, so switches can change without a new engine build.
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct FILE_ FILE_;
typedef struct { uint32_t magic, cpu, sub, type, ncmds, size, flags, pad; } Header;
typedef struct { uint32_t cmd, size; } Command;
extern int ContentAppMain(int argc, const char **argv);
char *getenv(const char *); int snprintf(char *, size_t, const char *, ...); int dprintf(int, const char *, ...);
int rename(const char *, const char *); int open(const char *, int, ...); int dup2(int, int); int close(int); int usleep(unsigned); long lseek(int, long, int); int ftruncate(int, long); long read(int, void *, size_t);
int sysctlbyname(const char *, void *, size_t *, void *, size_t); size_t os_proc_available_memory(void); uint64_t clock_gettime_nsec_np(int);
int pthread_create(void **, const void *, void *(*)(void *), void *); int pthread_detach(void *); size_t strlen(const char *); char *strstr(const char *, const char *); int strncmp(const char *, const char *, size_t);
uint32_t _dyld_image_count(void); const Header *_dyld_get_image_header(uint32_t); const char *_dyld_get_image_name(uint32_t);
void NSSetUncaughtExceptionHandler(void (*)(void *)); void *objc_msgSend(void *, void *, ...); void *sel_registerName(const char *); void *objc_getClass(const char *);
void *MTLCreateSystemDefaultDevice(void); void *dlsym(void *, const char *);
extern unsigned mach_task_self_; int mach_vm_region(unsigned, uint64_t *, uint64_t *, int, void *, unsigned *, unsigned *);
bool solen_signing_works(void); bool solen_sign_code(void *const *, const void *, size_t, size_t); void solen_forget_signer(uint64_t); void solen_forget_code(void); extern bool solen_probing;
int unlink(const char *); long write(int, const void *, size_t);
int setenv(const char *, const char *, int); int unsetenv(const char *);
bool solen_entitled(const char *); const char *solen_setting(const char *); const char *solen_team(void);
#define LOG(...) dprintf(2, "[launcher] " __VA_ARGS__)

static uint64_t now_ms(void) { return clock_gettime_nsec_np(8) / 1000000; }
static const char *text(void *object) {
  void *string = object ? objc_msgSend(object, sel_registerName("description")) : 0;
  const char *c = string ? (const char *)objc_msgSend(string, sel_registerName("UTF8String")) : 0;
  return c ? c : "(none)";
}
static void on_exception(void *e) {
  LOG("EXCEPTION %s\n%s\n%s\n", text(objc_msgSend(e, sel_registerName("name"))), text(objc_msgSend(e, sel_registerName("reason"))),
      text(objc_msgSend(e, sel_registerName("callStackReturnAddresses"))));
}
// Which kind of memory fills the app: size and resident part per kernel tag, and the largest free address range.
// Tags: 1-11 system malloc, 30 stacks, 51 layers, 88 IOSurface, 100 GPU, 253 PartitionAlloc, 255 V8; others are in vm_statistics.h.
static void map(void) {
  static struct { uint64_t size, resident; } tag[256];
  for (int i = 0; i < 256; i++) tag[i].size = tag[i].resident = 0;
  uint64_t at = 0, size = 0, end = 0, gap = 0; unsigned count = 9, port = 0, regions = 0;
  uint32_t info[9];  // vm_region_extended_info: protection, user_tag, pages_resident, ...
  while (!mach_vm_region(mach_task_self_, &at, &size, 13, info, &count, &port) && size) {
    if (end && at - end > gap) gap = at - end;
    if (info[1] < 256) { tag[info[1]].size += size; tag[info[1]].resident += (uint64_t)info[2] << 14; }
    end = at += size; count = 9; regions++;
  }
  LOG("%u regions, largest inner gap %llu MB, tag:mapped/resident MB", regions, gap >> 20);
  for (int i = 0; i < 256; i++) if (tag[i].size >> 23) dprintf(2, " %d:%llu/%llu", i, tag[i].size >> 20, tag[i].resident >> 20);
  dprintf(2, "\n");
}
static void codecs(void) {
  uint8_t (*supported)(uint32_t) = (uint8_t (*)(uint32_t))dlsym((void *)-2, "VTIsHardwareDecodeSupported");
  void (*add)(uint32_t) = (void (*)(uint32_t))dlsym((void *)-2, "VTRegisterSupplementalVideoDecoderIfAvailable");
  if (!supported) { LOG("no VideoToolbox\n"); return; }
  int before = supported('vp09');
  if (add) add('vp09');
  LOG("hardware video: H.264 %d, HEVC %d, AV1 %d, VP9 %d, after registering (%s) %d\n", supported('avc1'), supported('hvc1'), supported('av01'), before, add ? "available" : "missing", supported('vp09'));
}
// Compiled JavaScript needs a signer (signed_code.c). A file counts the starts with signed code that ended within half a minute;
// after three in a row Solen starts without it, so that a fault there can never keep the browser from opening.
// The engine cannot find out the name of the time zone here, and websites ask for it.
static void time_zone(void *a, void *b, void *c, const void *d, void *e) {
  void *class = objc_getClass("NSTimeZone"); if (a) { unsetenv("TZ"); objc_msgSend(class, sel_registerName("resetSystemTimeZone")); }  // iOS itself would read TZ.
  void *name = objc_msgSend(objc_msgSend(class, sel_registerName("systemTimeZone")), sel_registerName("name"));
  const char *text = name ? (const char *)objc_msgSend(name, sel_registerName("UTF8String")) : 0;
  if (text) { setenv("TZ", text, 1); LOG("time zone %s\n", text); }
}
typedef void (*Heard)(void *, void *, void *, const void *, void *);
static void hear(const char *constant, Heard heard) {  // `constant` names a notification of iOS.
  void *(*center)(void) = (void *(*)(void))dlsym((void *)-2, "CFNotificationCenterGetLocalCenter"); void **name = dlsym((void *)-2, constant);
  void (*observe)(void *, const void *, Heard, void *, void *, long) = (void (*)(void *, const void *, Heard, void *, void *, long))dlsym((void *)-2, "CFNotificationCenterAddObserver");
  if (center && observe && name) observe(center(), heard, heard, *name, 0, 4);  // 4: DeliverImmediately
}
static char signing_trial[1100];
static void *forget_signer(void *unused) { solen_forget_signer(0); return unused; }
// iOS may stop the app soon after. Not on this thread: it would wait while code is being signed.
static void left(void *a, void *b, void *c, const void *d, void *e) { void *thread; if (!pthread_create(&thread, 0, forget_signer, 0)) pthread_detach(thread); }
static void offer_signed_code(bool probe) {
  solen_probing = probe;
  void (*set_signer)(bool (*)(void *const *, const void *, size_t, size_t)) = (void (*)(bool (*)(void *const *, const void *, size_t, size_t)))dlsym((void *)-2, "SolenSetCodeSigner");
  if (!set_signer) { LOG("this engine does not run signed code\n"); if (!probe) return; }
  snprintf(signing_trial, sizeof signing_trial, "%s/Library/Caches/solen-signing-trial", getenv("HOME") ? getenv("HOME") : "");
  int fd = open(signing_trial, 0x20a, 0600);  // O_RDWR | O_APPEND | O_CREAT
  long starts = fd < 0 ? 0 : lseek(fd, 0, 2);
  if (fd >= 0) { if (starts < 3) write(fd, "x", 1); close(fd); }
  if (starts >= 3) { setenv("SOLEN_FAST_MODE", "early", 1); LOG("signed code is off: the last starts with it ended early\n"); unlink(signing_trial); signing_trial[0] = 0; return; }
  const bool works = solen_signing_works();
  LOG("signed code %s\n", works ? "works" : "is not possible here");
  setenv("SOLEN_FAST_MODE", works ? "on" : "failed", 1);
  if (works && set_signer) {
    set_signer(solen_sign_code);
    hear("UIApplicationDidEnterBackgroundNotification", left);
  } else { unlink(signing_trial); signing_trial[0] = 0; }
}
// iOS ends an app that uses too much memory without any message, so the log has to show how much was left.
static void *watch(void *unused) {
  const uint64_t start = now_ms();
  long last = 0, mapped = 0;
  for (int i = 0;; i++) {
    long mb = (long)(os_proc_available_memory() >> 20), change = mb > last ? mb - last : last - mb;
    if (change >= 64 || i == 20 || i == 100) { LOG("%llu ms: memory left %ld MB\n", now_ms() - start, mb); last = mb; }
    if (i == 100) codecs();
    if (i == 100 || mapped - mb >= 256) { map(); mapped = mb; }
    if (mb > mapped) mapped = mb;
    if (lseek(2, 0, 2) > 16 << 20) { ftruncate(2, 0); LOG("The log was full and starts again here\n"); }  // 2: SEEK_END
    if (i == 120 && signing_trial[0]) unlink(signing_trial);  // Half a minute without an end: the signed code is fine.
    if (i > 100 && i % 10 == 0) solen_forget_signer(20000000000ull);
    usleep(i < 100 ? 100000 : 1000000);
  }
  return unused;
}
static void describe(void) {
  char model[64] = "?", os[64] = "?"; size_t n = sizeof model; uint64_t ram = 0;
  sysctlbyname("hw.machine", model, &n, 0, 0); n = sizeof os; sysctlbyname("kern.osproductversion", os, &n, 0, 0);
  n = sizeof ram; sysctlbyname("hw.memsize", &ram, &n, 0, 0);
  LOG("Solen " VERSION " on %s, iOS %s, RAM %llu MB, memory left %zu MB, LiveContainer %s\n", model, os, ram >> 20, os_proc_available_memory() >> 20, getenv("LC_HOME_PATH") ? "yes" : "no");
  for (uint32_t i = 0; i < _dyld_image_count(); i++) {  // Needed to turn crash addresses into function names.
    if (!strstr(_dyld_get_image_name(i), "content_shell_framework")) continue;
    const Header *h = _dyld_get_image_header(i); const Command *c = (const Command *)(h + 1); const uint8_t *u = 0;
    for (uint32_t k = 0; k < h->ncmds; k++, c = (const Command *)((const char *)c + c->size)) if (c->cmd == 0x1b) u = (const uint8_t *)(c + 1);
    LOG("engine at %p uuid ", (const void *)h);
    for (int k = 0; u && k < 16; k++) dprintf(2, "%02x", u[k]);
    dprintf(2, "\n");
  }
  LOG("increased memory limit %s, extended addresses %s\n", solen_entitled("com.apple.developer.kernel.increased-memory-limit") ? "yes" : "no", solen_entitled("com.apple.developer.kernel.extended-virtual-addressing") ? "yes" : "no");
  LOG("Metal device: %s\n", MTLCreateSystemDefaultDevice() ? "yes" : "NO");
}
// The engine keeps only the last copy of a repeated switch, so these lists are joined with ours instead.
static bool join(const char **args, const char *line) {
  static char joined[3][4096];
  static const char *const names[] = {"--disable-features=", "--enable-features=", "--js-flags="};
  for (int k = 0; k < 3; k++) {
    size_t length = strlen(names[k]);
    if (strncmp(line, names[k], length)) continue;
    for (int i = 1; args[i]; i++) {
      if (strncmp(args[i], names[k], length)) continue;
      size_t used = strlen(args[i]);
      if (args[i] != joined[k]) snprintf(joined[k], sizeof joined[k], "%s", args[i]);
      snprintf(joined[k] + used, sizeof joined[k] - used, ",%s", line + length);
      args[i] = joined[k];
      return true;
    }
  }
  return false;
}
int main(int argc, char **argv) {
  static char script[80], tiles[48];
  static const char *args[64] = {
    "Solen", "--single-process", "--enable-logging=stderr", "--vmodule=gpu_init=1",
    script, tiles, "--disable-features=BackForwardCache", "--enable-features=PlatformAudioEncoder", "--enable-blink-features=WebShare",
    // Dates are chosen with the system's picker; Blink's own does not exist on iOS and ends the process.
    // NFC needs a permission that Apple gives only to paid accounts; pages see at once that it is missing.
    "--disable-blink-features=InputMultipleFieldsUI,InputMultipleFieldsUIWithPointerChecks,WebNFC",
  };
  static char home[1024], path[1100], old[1100], extra[4096];
  int n = 0;
  // One process holds everything: V8 and the tiles each get a fifth of what iOS allows it (2 GB on an iPhone 13, 4 GB on an iPad A16).
  // With the "increased memory limit" iOS allows more, so the shares may grow further there.
  const bool more = solen_entitled("com.apple.developer.kernel.increased-memory-limit");
  setenv("SOLEN_INCREASED_MEMORY", more ? "1" : "0", 1);  // For the interface.
  long fifth = (long)(os_proc_available_memory() >> 20) / 5, most = more ? 1536 : 768, share = fifth < 256 ? 256 : fifth > most ? most : fifth;
  snprintf(script, sizeof script, "--js-flags=--max-old-space-size=%ld,--max-semi-space-size=16", share);
  snprintf(tiles, sizeof tiles, "--force-gpu-mem-available-mb=%ld", share);
  if (argc > 0) args[0] = argv[0];
  while (args[n]) n++;
  snprintf(home, sizeof home, "%s/Documents", getenv("HOME") ? getenv("HOME") : "");
  snprintf(path, sizeof path, "%s/solen-log.txt", home); snprintf(old, sizeof old, "%s/solen-log-previous.txt", home);
  rename(path, old);
  int fd = open(path, 0x609, 0644);  // O_WRONLY | O_APPEND | O_CREAT | O_TRUNC
  if (fd >= 0) { dup2(fd, 1); dup2(fd, 2); if (fd > 2) close(fd); }
  describe();
  NSSetUncaughtExceptionHandler(on_exception);
  void *thread; pthread_create(&thread, 0, watch, 0);
  // Documents/solen-flags.txt: one switch or address per line, added after ours. For trying things without a new build.
  snprintf(path, sizeof path, "%s/solen-flags.txt", home);
  bool address = false; long size = 0;
  if ((fd = open(path, 0)) >= 0) { size = read(fd, extra, sizeof extra - 1); close(fd); }
  for (long i = 0; i < size && n < 62; i++) {
    long start = i;
    while (i < size && extra[i] != '\n' && extra[i] != '\r') i++;
    extra[i] = 0;
    if (i > start && extra[start] != '#' && !join(args, extra + start)) { args[n++] = extra + start; address |= extra[start] != '-'; }
  }
  if (!address) args[n++] = START_PAGE;
  const char *mode = solen_setting("SolenFastMode"), *team = solen_team();
  bool sign = mode && strncmp(mode, "none", 5), probe = false;
  for (int i = 1; i < n; i++) { LOG("switch %s\n", args[i]); if (!strncmp(args[i], "--solen-no-signed-code", 22)) sign = false; probe |= !strncmp(args[i], "--solen-sign-probe", 19); }
  // For the interface, which offers to set it up only where there is an engine for it.
  if (dlsym((void *)-2, "SolenSetCodeSigner")) setenv("SOLEN_FAST_MODE", "off", 1);
  if (team) setenv("SOLEN_TEAM", team, 1);
  solen_forget_code();
  time_zone(0, 0, 0, 0, 0); hear("NSSystemTimeZoneDidChangeNotification", time_zone);
  if (sign || probe) offer_signed_code(probe);
  return ContentAppMain(n, args);
}
