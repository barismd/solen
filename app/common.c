// What the app (launcher.c) and its processes for pages (helper.m) both need.
#include "common.h"
int snprintf(char *, size_t, const char *, ...); int dprintf(int, const char *, ...); char *strstr(const char *, const char *);
uint32_t _dyld_image_count(void); const Header *_dyld_get_image_header(uint32_t); const char *_dyld_get_image_name(uint32_t);
void NSSetUncaughtExceptionHandler(void (*)(void *)); void *objc_msgSend(void *, void *, ...); void *sel_registerName(const char *); void *objc_getClass(const char *);
void *dlsym(void *, const char *); int setenv(const char *, const char *, int); int unsetenv(const char *); char *getenv(const char *);
#define LOG(...) dprintf(2, "[faults] " __VA_ARGS__)
static const char *text(void *object) {
  void *string = object ? objc_msgSend(object, sel_registerName("description")) : 0;
  const char *c = string ? (const char *)objc_msgSend(string, sel_registerName("UTF8String")) : 0;
  return c ? c : "(none)";
}
// The engine's own checks end the app with a trap that Chromium's log knows nothing about, and iOS keeps few reports a day.
static uint64_t engine_base;
const Header *solen_engine(void) {
  for (uint32_t i = 0; i < _dyld_image_count() && !engine_base; i++) if (strstr(_dyld_get_image_name(i), "content_shell_framework")) engine_base = (uint64_t)_dyld_get_image_header(i);
  return (const Header *)engine_base;
}
int backtrace(void **, int); void (*signal(int, void (*)(int)))(int);
static void on_trap(int number) {
  void *frames[48]; const int count = backtrace(frames, 48);
  dprintf(2, "[faults] a check of the engine failed, frames:");
  for (int i = 0; i < count; i++) dprintf(2, " %#llx", (uint64_t)frames[i] - engine_base);
  dprintf(2, "\n");
  signal(number, 0);  // The same instruction traps again and ends the app.
}
static void on_exception(void *e) {
  LOG("EXCEPTION %s\n%s\n%s\n", text(objc_msgSend(e, sel_registerName("name"))), text(objc_msgSend(e, sel_registerName("reason"))),
      text(objc_msgSend(e, sel_registerName("callStackReturnAddresses"))));
}
extern unsigned mach_task_self_;
int task_info(unsigned, int, void *, unsigned *);
int mach_vm_region(unsigned, uint64_t *, uint64_t *, int, void *, unsigned *, unsigned *);
// Where the free addresses are and what V8 got of them (the largest area with its tag): without a place for V8 Solen ends at once.
static void addresses(void) {
  uint32_t info[42]; unsigned count = 42, port = 0;  // task_vm_info up to min_address (byte 152) and max_address (160).
  if (task_info(mach_task_self_, 22, info, &count) || count < 42) return;
  const uint64_t last = info[40] | (uint64_t)info[41] << 32;
  uint64_t at = info[38] | (uint64_t)info[39] << 32, size = 0, end = at, v8 = 0, v8_size = 0;
  dprintf(2, "[memory] addresses %#llx to %#llx, free:", at, last);
  for (uint32_t region[9]; end < last; end = at += size) {
    count = 9;
    if (mach_vm_region(mach_task_self_, &at, &size, 13, region, &count, &port) || !size || at > last) at = last, size = 0, region[1] = 0;
    if ((at - end) >> 26) dprintf(2, " %#llx+%llu", end, (at - end) >> 20);
    if (region[1] == 255) { if (v8 + v8_size == at) v8_size += size; else if (size > v8_size) v8 = at, v8_size = size; }
  }
  dprintf(2, " MB; V8 %#llx+%llu MB\n", v8, v8_size >> 20);
}
// Each process has its own map, including on iOS 16 with the smaller address space.
void solen_log_exceptions(void) { NSSetUncaughtExceptionHandler(on_exception); solen_engine(); addresses(); }
void solen_log_traps(void) { signal(5, on_trap); }  // Chromium takes all handlers away when it starts.
// The engine cannot find out the name of the time zone here, and websites ask for it.
static void time_zone(void *a, void *b, void *c, const void *d, void *e) {
  void *class = objc_getClass("NSTimeZone"); if (a) { unsetenv("TZ"); objc_msgSend(class, sel_registerName("resetSystemTimeZone")); }  // iOS itself would read TZ.
  void *name = objc_msgSend(objc_msgSend(class, sel_registerName("systemTimeZone")), sel_registerName("name"));
  const char *text = name ? (const char *)objc_msgSend(name, sel_registerName("UTF8String")) : 0;
  if (text) { setenv("TZ", text, 1); LOG("time zone %s\n", text); }
}
typedef void (*Heard)(void *, void *, void *, const void *, void *);
void solen_hear(const char *constant, Heard heard) {  // `constant` names a notification of iOS.
  void *(*center)(void) = (void *(*)(void))dlsym((void *)-2, "CFNotificationCenterGetLocalCenter"); void **name = dlsym((void *)-2, constant);
  void (*observe)(void *, const void *, Heard, void *, void *, long) = (void (*)(void *, const void *, Heard, void *, void *, long))dlsym((void *)-2, "CFNotificationCenterAddObserver");
  if (center && observe && name) observe(center(), heard, heard, *name, 0, 4);  // 4: DeliverImmediately
}
void solen_follow_time_zone(void) { time_zone(0, 0, 0, 0, 0); solen_hear("NSSystemTimeZoneDidChangeNotification", time_zone); }
// iOS runs code only from the process's own folder. In LiveContainer's helpers HOME is the folder of the app.
const char *solen_code_home(void) { const char *own = getenv("LP_HOME_PATH"); return own && *own ? own : getenv("HOME"); }
