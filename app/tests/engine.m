// Stands for the engine and for signed code in a helper, see run.sh.
#include "../processes.h"
int getpid(void); void _exit(int); void abort(void); void free(void *); int close(int); long pread(int, void *, size_t, long); int pthread_create(void **, const void *, void *(*)(void *), void *); int pthread_join(void *, void **);
id xpc_dictionary_create_reply(id); void xpc_connection_send_message(id, id);
bool solen_entitled(const char *name) { return false; }
bool solen_run_directly(void) { return false; }
void solen_try_code(void) { abort(); __builtin_unreachable(); }
static AskApp ask; static int way;
void solen_ask_app(AskApp asks, int which, void (*stopped)(void)) { ask = asks; way = which; }
// The first letter of what came back.
static char sign(const void *code, size_t size) {
  Signed it = {0, 0}; if (!ask(code, size, false, way, &it)) return 0;
  const char c = it.size == size ? (char)it.file[0] : 0;
  free(it.file); return c;
}
bool solen_signing_works(void) {
  const char does = sign("code", 4);
  if (does == 'd') abort();  // As iOS does it.
  return does == 'y';
}
bool solen_sign_code(void *const *places, const void *data, size_t page_size, size_t count) { return false; }
void solen_forget_code(void) {}
const char *solen_app_name(void) { return [[[K(NSBundle) mainBundle] bundleIdentifier] UTF8String]; }
static void *sign_much(void *bad) {
  static uint8_t code[1 << 20]; code[0] = 'x';
  for (int i = 0; i < 50; i++) if (sign(code, sizeof code) != 'x') *(int *)bad = 1;
  return 0;
}
static bool ready;
void ChildProcessInit(id unused) { ready = true; }
void ChildProcessHandleNewConnection(id peer) {
  [peer retain];
  xpc_connection_set_event_handler(peer, ^(id event) {
    if (!ready || xpc_get_type(event) != _xpc_type_dictionary) _exit(0);
    const int64_t order = xpc_dictionary_get_int64(event, "order"); int bad = 0;
    if (order == 'c') __builtin_trap();
    if (order == 'e') _exit(0);
    if (order == 's') { void *t[4]; for (int i = 0; i < 4; i++) pthread_create(t + i, 0, sign_much, &bad); for (int i = 0; i < 4; i++) pthread_join(t[i], 0); }
    id answer = xpc_dictionary_create_reply(event); xpc_dictionary_set_int64(answer, "pid", bad ? -1 : getpid()); xpc_connection_send_message(peer, answer); [answer release];
  });
  xpc_connection_activate(peer);
}
