// Uses processes.m as the launcher and the engine do, see run.sh. The first argument says what becomes of signed code on each way:
// y: it runs, n: it is refused, d: iOS ends the process; "-": signed code is not wanted; "leave": ends without a goodbye.
#include "../processes.m"
int getpid(void); int dup2(int, int); int unlink(const char *); long pwrite(int, const void *, size_t, long); void exit(int) __attribute__((noreturn)); int kill(int, int); void *malloc(size_t); void *memcpy(void *, const void *, size_t);
void *class_getInstanceMethod(id, SEL); void *method_setImplementation(void *, void *); int fcntl(int, int, ...);
id xpc_connection_send_message_with_reply_sync(id, id); void xpc_connection_send_message(id, id);
static const char *scenario;
void solen_sign_as(const char *its) { dprintf(2, "[test] signs as '%s'\n", its); }
bool solen_sign_for_helper(const void *code, size_t size, bool again, int how, Signed *answer) {
  uint8_t *file = malloc(size); if (!file) return false;
  memcpy(file, code, size); if (size == 4) file[0] = (uint8_t)scenario[how - 1];
  answer->file = file; answer->size = size; return true;
}
void solen_signing_stopped(void) {}
const char *solen_app_name(void) { return "app"; }
const char *solen_team(void) { return "team"; }
static int failures;
#define CHECK(what, ...) do { const bool passed = (what); dprintf(2, "[test] %s: ", passed ? "ok" : "FAILED"); dprintf(2, __VA_ARGS__); dprintf(2, "\n"); if (!passed) failures++; } while (0)
static int gone; static void (*dealloc)(id, SEL);
static void count_dealloc(id self, SEL cmd) { __atomic_fetch_add(&gone, 1, 0); dealloc(self, cmd); }
typedef struct { id helper, connection; void *started, *ended; int ends, starts; } Page;
static void open_page(Page *p) {
  *p = (Page){0}; p->started = dispatch_semaphore_create(0); p->ended = dispatch_semaphore_create(0);
  solen_start_process(^{ __atomic_fetch_add(&p->ends, 1, 0); dispatch_semaphore_signal(p->ended); }, ^(id helper) { p->starts++; p->helper = [helper retain]; dispatch_semaphore_signal(p->started); });
}
static bool wait(void *what, int s) { return !dispatch_semaphore_wait(what, dispatch_time(0, s * 1000000000ll)); }
static long tell(Page *p, int order) {
  id m = xpc_dictionary_create(0, 0, 0); xpc_dictionary_set_int64(m, "order", order); long pid = 0;
  if (order == 'c' || order == 'e') xpc_connection_send_message(p->connection, m);
  else { id a = xpc_connection_send_message_with_reply_sync(p->connection, m); if (xpc_get_type(a) == _xpc_type_dictionary) pid = (long)xpc_dictionary_get_int64(a, "pid"); [a release]; }
  [m release]; return pid;
}
static long connect(Page *p) {
  if (!wait(p->started, 20) || !p->helper) return 0;
  p->connection = [[p->helper connection] retain]; xpc_connection_set_event_handler(p->connection, ^(id event) {}); xpc_connection_activate(p->connection);
  return tell(p, 'p');
}
static bool close_page(Page *p, int order) {
  if (order) tell(p, order); else [p->helper stop];
  const bool ended = wait(p->ended, 20); usleep(100000);
  [p->connection release]; [p->helper release]; [(id)p->started release]; [(id)p->ended release]; return ended && p->ends == 1 && p->starts == 1;
}
static int files(void) { int n = 0; for (int i = 0; i < 1024; i++) n += fcntl(i, 1) >= 0; return n; }
int main(int argc, char **argv) {
  @autoreleasepool {
    char path[1100]; snprintf(path, sizeof path, "%s/Documents/log.txt", getenv("HOME")); dup2(open(path, 0x609, 0644), 2);
    scenario = argc > 1 ? argv[1] : "-"; const bool leave = !strcmp(scenario, "leave"), code = !leave && *scenario != '-';
    const int helpers = argc > 2 ? atoi(argv[2]) : 1;  // How many the first answer takes; 0: there is none.
    dprintf(2, "[test] === %s\n", scenario); const uint64_t start = NOW_MS();
    void *m = class_getInstanceMethod(K(SolenProcess), @selector(dealloc)); dealloc = (void (*)(id, SEL))method_setImplementation(m, (void *)count_dealloc);
    const bool begun = solen_begin_processes(code);
    CHECK(begun == (helpers > 0), "begins: %d", begun); if (!begun) { dprintf(2, "[test] END %d\n", failures); exit(failures); }
    long room = 0; bool runs = false; const bool good = solen_wait_for_process(10000, &room, &runs);
    bool expected = false; for (int i = 0; code && scenario[i]; i++) expected |= scenario[i] == 'y';
    CHECK(good, "a helper answers after %llu ms, %ld MB", NOW_MS() - start, room); CHECK(runs == expected, "signed code: %d", runs); CHECK(number == helpers, "helpers used: %d, expected %d", number, helpers);
    if (!good || (code && !runs)) {
      solen_no_processes(); if (code) solen_remember_no_code(); usleep(1000000);
      CHECK(gone == number, "released %d of %d", gone, number); dprintf(2, "[test] END %d\n", failures); exit(failures);
    }
    Page a, b, c; open_page(&a); long first = connect(&a); CHECK(first > 0 && first != getpid(), "the first helper is a page: process %ld", first);
    if (leave) { dprintf(2, "[test] END %d\n", failures); kill(getpid(), 9); }
    open_page(&b); open_page(&c); const long second = connect(&b), third = connect(&c);
    CHECK(second > 0 && third > 0 && second != first && third != first && second != third, "three at once: %ld %ld %ld", first, second, third);
    if (code) { const uint64_t t = NOW_MS(); CHECK(tell(&b, 's') == second, "200 MB signed on four threads in %llu ms", NOW_MS() - t); }
    CHECK(close_page(&a, 'c'), "a crash ends one"); CHECK(tell(&b, 'p') == second && tell(&c, 'p') == third, "the others live");
    CHECK(close_page(&b, 'e'), "an exit ends one"); CHECK(close_page(&c, 0), "a stop ends one");
    if (argc < 4) { dprintf(2, "[test] END %d\n", failures); exit(failures); }
    int before = 0; bool all = true; uint64_t longest = 0;
    for (int i = 0; i < 25; i++) {
      @autoreleasepool { const uint64_t t = NOW_MS(); open_page(&a); all &= connect(&a) > 0; const uint64_t took = NOW_MS() - t; if (took > longest) longest = took; all &= close_page(&a, "\0ce"[i % 3]); }
      if (i == 4) before = files();
    }
    CHECK(all, "25 one after the other, at most %llu ms each", longest); usleep(1000000);
    CHECK(files() <= before, "open files %d, before %d", files(), before); CHECK(gone == number, "released %d of %d", gone, number);
    dprintf(2, "[test] END %d\n", failures); exit(failures);
  }
}
