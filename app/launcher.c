// The program iOS starts. It prepares a log the user can reach in the Files app, chooses the engine's switches and enters the
// engine. It is built separately from the engine, on any computer, so switches can change without a new engine build.
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "common.h"
#include "signed_code.h"
typedef struct FILE_ FILE_;
typedef struct { uint32_t cmd, size; } Command;
extern int ContentAppMain(int argc, const char **argv);
char *getenv(const char *); int snprintf(char *, size_t, const char *, ...); int dprintf(int, const char *, ...);
int rename(const char *, const char *); int open(const char *, int, ...); int dup2(int, int); int close(int); int usleep(unsigned); long lseek(int, long, int); int ftruncate(int, long); long read(int, void *, size_t);
int fsync(int); int sysctlbyname(const char *, void *, size_t *, void *, size_t); size_t os_proc_available_memory(void); uint64_t clock_gettime_nsec_np(int);
int pthread_create(void **, const void *, void *(*)(void *), void *); int pthread_detach(void *); size_t strlen(const char *); char *strstr(const char *, const char *); int strncmp(const char *, const char *, size_t);
// processes.m
bool solen_begin_processes(bool code); bool solen_wait_for_process(int ms, long *room, bool *code); void solen_no_processes(void); void solen_remember_no_code(void); void solen_start_process(void);  // The last one only for the engine.
void *MTLCreateSystemDefaultDevice(void); void *dlsym(void *, const char *);
extern unsigned mach_task_self_; int mach_vm_region(unsigned, uint64_t *, uint64_t *, int, void *, unsigned *, unsigned *);
void solen_forget_signer(uint64_t); void solen_forget_library(const char *); int solen_open_library(const char *, size_t *); int solen_create_library(const char *, const void *, size_t, size_t *); void solen_sample(int, const char *); int atoi(const char *); 
int unlink(const char *); long write(int, const void *, size_t); int access(const char *, int); int mkdir(const char *, int); int *__error(void); int statfs(const char *, void *);
int setenv(const char *, const char *, int); int unsetenv(const char *);
int strcmp(const char *, const char *); const char *solen_setting(const char *);
#define LOG(...) dprintf(2, "[launcher] " __VA_ARGS__)

static uint64_t now_ms(void) { return clock_gettime_nsec_np(8) / 1000000; }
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
// after three in a row Solen starts without it (count_starts), so that a fault there can never keep the browser from opening.
// One entry for every start that did not last half a minute or until the user left the app: when the device was started. If that is
// another time now, the whole device restarted while Solen opened. Signed code is the likely cause, so it stays off until the user
// turns it on again.
static char early_starts[1100]; static bool device_restarted;
static long count_starts(void) {
  snprintf(early_starts, sizeof early_starts, "%s/Library/Caches/solen-early-starts", getenv("HOME") ? getenv("HOME") : "");
  int fd = open(early_starts, 0x20a, 0600);  // O_RDWR | O_APPEND | O_CREAT
  long boot[2] = {0}, last = 0; size_t n = sizeof boot; sysctlbyname("kern.boottime", boot, &n, 0, 0);
  const long starts = fd < 0 ? 0 : lseek(fd, 0, 2) / 8;
  if (starts) { lseek(fd, starts * 8 - 8, 0); read(fd, &last, 8); }
  device_restarted = last && boot[0] > last + 60;  // iOS moves it a little when it corrects the clock.
  // fsync: a device that restarts by a fault writes nothing more.
  if (fd >= 0) { if (starts < 9) write(fd, boot, 8); fsync(fd); close(fd); }
  return starts;
}
static void *forget_signer(void *unused) { solen_forget_signer(0); return unused; }
// iOS may stop the app soon after. Not on this thread: it would wait while code is being signed.
static void left(void *a, void *b, void *c, const void *d, void *e) { unlink(early_starts); void *thread; if (!pthread_create(&thread, 0, forget_signer, 0)) pthread_detach(thread); }
static void offer_signed_code(long early) {
  void (*set_signer)(bool (*)(void *const *, const void *, size_t, size_t)) = (void (*)(bool (*)(void *const *, const void *, size_t, size_t)))dlsym((void *)-2, "SolenSetCodeSigner");
  if (!set_signer) { LOG("this engine does not run signed code\n"); return; }
  if (early >= 3) { setenv("SOLEN_FAST_MODE", "early", 1); LOG("signed code is off: the last starts with it ended early\n"); return; }
  const bool works = solen_signing_works();
  LOG("signed code %s\n", works ? "works" : "is not possible here");
  setenv("SOLEN_FAST_MODE", works ? "on" : "failed", 1);
  if (works) { set_signer(solen_sign_code); solen_remember_no_code(); }
  // Code from earlier starts. Starts that ended early may have been its fault.
  static struct { const char *folder; int (*create)(const char *, const void *, size_t, size_t *), (*open)(const char *, size_t *); } library = {0, solen_create_library, solen_open_library};
  static char folder[1100]; snprintf(folder, sizeof folder, "%s/Library/Caches/solen-code-archive", getenv("HOME") ? getenv("HOME") : ""); library.folder = folder;
  if (early >= 2 || getenv("SOLEN_NO_CODE_ARCHIVE")) solen_forget_library(folder);
  void (*set_library)(const void *) = (void (*)(const void *))dlsym((void *)-2, "SolenSetCodeLibrary");
  if (works && set_library && !getenv("SOLEN_DIRECT") && !getenv("SOLEN_NO_CODE_ARCHIVE")) set_library(&library);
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
    if (i == 20) solen_log_traps();
    if (i == 120) unlink(early_starts);  // Half a minute without an end.
    if (i > 100 && i % 10 == 0) solen_forget_signer(20000000000ull);
    usleep(i < 100 ? 100000 : 1000000);
  }
  return unused;
}
// Databases and downloads of the engine need it; without it websites cannot store anything.
static void check_temporary_folder(void) {
  uint64_t disk[300] = {0};  // struct statfs: the size of a block, then how many there are, are free and may be used.
  if (getenv("HOME") && !statfs(getenv("HOME"), disk)) LOG("disk: %llu MB free, %llu MB for apps\n", disk[2] * (uint32_t)disk[0] >> 20, disk[3] * (uint32_t)disk[0] >> 20);
  const char *folder = getenv("TMPDIR"), *home = getenv("HOME"); static char own[1100];
  if (folder && !access(folder, 7)) return;
  const int why = *__error();
  snprintf(own, sizeof own, "%s/tmp", home ? home : ""); mkdir(own, 0700); const int made = access(own, 7) ? *__error() : 0;
  LOG("temporary folder %s: error %d; own folder: %s%d\n", folder ? folder : "not named", why, made ? "error " : "", made);
  if (!made) setenv("TMPDIR", own, 1);
}
static void describe(void) {
  char model[64] = "?", os[64] = "?"; size_t n = sizeof model; uint64_t ram = 0;
  sysctlbyname("hw.machine", model, &n, 0, 0); n = sizeof os; sysctlbyname("kern.osproductversion", os, &n, 0, 0);
  n = sizeof ram; sysctlbyname("hw.memsize", &ram, &n, 0, 0);
  LOG("Solen " VERSION " on %s, iOS %s, RAM %llu MB, memory left %zu MB, LiveContainer %s\n", model, os, ram >> 20, os_proc_available_memory() >> 20, getenv("LC_HOME_PATH") ? "yes" : "no");
  const Header *h = solen_engine();  // Needed to turn crash addresses into function names.
  if (h) {
    const Command *c = (const Command *)(h + 1); const uint8_t *u = 0;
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
// What follows `name` in the lines of solen-flags.txt, or null.
static const char *wish(const char *lines, const char *name) {
  for (const char *at = lines; (at = strstr(at, name)); at++) if (at == lines || at[-1] == '\n' || at[-1] == '\r') return at + strlen(name);
  return 0;
}
// Whether pages get processes of their own, see processes.m; `room` becomes what one may use. Waits for the first of them, which the
// engine then takes. Without them everything runs in this process, as it always did: where iOS or the installation does not allow
// them, where they cannot run signed code that the user wants, and after starts that ended early.
static bool many_processes(bool sign, long early, const char *wanted, long *room) {
  void (*set_helpers)(void (*)(void)) = (void (*)(void (*)(void)))dlsym((void *)-2, "SolenSetHelpers");
  if (!set_helpers) { LOG("this engine has one process\n"); return false; }
  if (early >= 2 || (wanted && *wanted == 'o') || !solen_begin_processes(sign)) return false;
  bool code = sign;
  if (!solen_wait_for_process(3000, room, &code) || (sign && !code)) {
    if (sign && !code) LOG("pages in their own processes have no signed code\n");
    solen_no_processes(); return false;
  }
  if (sign) setenv("SOLEN_FAST_MODE", "on", 1);
  set_helpers(solen_start_process); return true;
}
int main(int argc, char **argv) {
  if (argc == 2 && !strcmp(argv[1], "--solen-try-code")) solen_try_code();
  static char script[160], tiles[48], features[96];
  static const char *args[64] = {
    "Solen", "--single-process", "--enable-logging=stderr", "--vmodule=gpu_init=1",
    script, tiles, features, "--enable-blink-features=WebShare,DisplayCutoutAPI",  // The second one reads viewport-fit.
    // Dates are chosen with the system's picker; Blink's own does not exist on iOS and ends the process.
    // NFC and payments (Apple Pay, Google Pay) need permissions that Apple gives only to paid accounts and shops; pages see
    // at once that they are missing and use their own forms.
    "--disable-blink-features=InputMultipleFieldsUI,InputMultipleFieldsUIWithPointerChecks,WebNFC", "--disable-features=WebPayments",
  };
  static char home[1024], path[1100], old[1100], extra[4096];
  int n = 0;
  // This process holds all pictures of pages: the tiles get a fifth of what iOS allows it (2 GB on an iPhone 13, 4 GB on an iPad A16).
  // With the "increased memory limit" iOS allows more, so the shares may grow further there.
  const bool more = solen_entitled("com.apple.developer.kernel.increased-memory-limit");
  setenv("SOLEN_INCREASED_MEMORY", more ? "1" : "0", 1);  // For the interface.
  if (argc > 0) args[0] = argv[0];
  snprintf(home, sizeof home, "%s/Documents", getenv("HOME") ? getenv("HOME") : "");
  snprintf(path, sizeof path, "%s/solen-log.txt", home); snprintf(old, sizeof old, "%s/solen-log-previous.txt", home);
  rename(path, old);
  int fd = open(path, 0x609, 0644);  // O_WRONLY | O_APPEND | O_CREAT | O_TRUNC
  if (fd >= 0) { dup2(fd, 1); dup2(fd, 2); if (fd > 2) close(fd); }
  // Record the free ranges on small iOS 16 maps before Metal allocates anything.
  solen_log_exceptions();
  describe();
  check_temporary_folder();
  // Whatever ends Solen right after its start must not keep the browser from opening for good: first the extensions pause,
  // then fast mode stops, then no page is loaded. The interface tells the user.
  const long early = count_starts();
  char number[8]; snprintf(number, sizeof number, "%ld", early); setenv("SOLEN_EARLY_ENDS", number, 1);
  if (early) LOG("%ld starts in a row ended early\n", early);
  solen_hear("UIApplicationDidEnterBackgroundNotification", left);
  void *thread; pthread_create(&thread, 0, watch, 0);
  // Documents/solen-flags.txt: one switch or address per line, added after ours. For trying things without a new build.
  snprintf(path, sizeof path, "%s/solen-flags.txt", home);
  bool address = false; long size = 0;
  if ((fd = open(path, 0)) >= 0) { size = read(fd, extra, sizeof extra - 1); close(fd); }
  const char *mode = solen_setting("SolenFastMode"), *team = solen_team(), *name = solen_app_name();
  const bool direct = solen_entitled("com.apple.private.security.no-sandbox"), off = wish(extra, "--solen-no-signed-code") != 0;
  if (direct) setenv("SOLEN_DIRECT", "1", 1); else unsetenv("SOLEN_DIRECT");
  const bool sign = !off && (direct ? early < 3 && solen_run_directly() : mode && strncmp(mode, "none", 5) && !device_restarted);
  // For the interface, which offers to set it up only where there is an engine for it.
  if (dlsym((void *)-2, "SolenSetCodeSigner")) setenv("SOLEN_FAST_MODE", "off", 1);
  if (direct && !off && !sign) setenv("SOLEN_FAST_MODE", early >= 3 ? "early" : "failed", 1);
  if (device_restarted) { LOG("the device restarted while Solen opened\n"); if (!direct && mode && strncmp(mode, "none", 5)) setenv("SOLEN_FAST_MODE", "restarted", 1); }
  solen_forget_code();
  solen_follow_time_zone();
  const long room = (long)(os_proc_available_memory() >> 20); long page_room = room;
  const bool many = many_processes(sign, early, wish(extra, "--solen-processes="), &page_room);
  setenv("SOLEN_PROCESSES", many ? "many" : "one", 1);
  // V8 may take almost half: close to its limit it collects garbage without a pause, and pages end when they reach it. Ordinary
  // pages do not grow with the limit (measured with 800 and 1800 MB).
  const long scripts = page_room * 9 / 20, fifth = room / 5, most = more ? 1536 : 768, share = fifth < 256 ? 256 : fifth > most ? most : fifth;
  snprintf(script, sizeof script, "--js-flags=--max-old-space-size=%ld,--max-semi-space-size=16", scripts < 256 ? 256 : scripts > 3072 ? 3072 : scripts);
  snprintf(tiles, sizeof tiles, "--force-gpu-mem-available-mb=%ld", share);
  // Pages that wait behind the "back" button, in each tab. Chromium's six are too many for one process.
  snprintf(features, sizeof features, "--enable-features=PlatformAudioEncoder,BackForwardCacheSize:cache_size/%d", share < 512 ? 2 : 3);
  // Graphics, network and sound stay in this process. Frames of other websites share the process of their page, as Chrome does it on
  // phones with little memory.
  if (many) args[1] = "--in-process-gpu";
  while (args[n]) n++;
  if (many) { args[n++] = "--disable-site-isolation-trials"; join(args, "--enable-features=NetworkServiceInProcess2"); }
  if (early >= 2) args[n++] = "--solen-pause-extensions";
  for (long i = 0; i < size && n < 62; i++) {
    long start = i;
    while (i < size && extra[i] != '\n' && extra[i] != '\r') i++;
    extra[i] = 0;
    if (i > start && extra[start] != '#' && !join(args, extra + start)) { args[n++] = extra + start; address |= extra[start] != '-'; }
  }
  if (!address) args[n++] = START_PAGE;
  for (int i = 1; i < n; i++) { LOG("switch %s\n", args[i]); if (!strncmp(args[i], "--solen-sample=", 15)) { const char *name = strstr(args[i], ":"); solen_sample(atoi(args[i] + 15), name ? name + 1 : 0); } if (!strncmp(args[i], "--solen-no-code-archive", 24)) setenv("SOLEN_NO_CODE_ARCHIVE", "1", 1); }
  if (team) setenv("SOLEN_TEAM", team, 1);
  if (name) setenv("SOLEN_APP_NAME", name, 1);
  if (sign && !many) offer_signed_code(early);
  return ContentAppMain(n, args);
}
