// The process of a page, see processes.m. It asks the app what to do, makes signed code work if the user wants that, and gives
// itself to the engine, which then runs here as it would in a process of Chrome's.
#include "processes.h"
#include "common.h"
int dprintf(int, const char *, ...); int snprintf(char *, size_t, const char *, ...); char *getenv(const char *); void *malloc(size_t); void *memcpy(void *, const void *, size_t); int mkdir(const char *, int);
int dup2(int, int); int close(int); int usleep(unsigned); void _exit(int) __attribute__((noreturn)); size_t os_proc_available_memory(void); void *dlsym(void *, const char *);
int strcmp(const char *, const char *); int NSExtensionMain(int, char **); void *class_getInstanceMethod(id, SEL); void *method_setImplementation(void *, void *);
void ChildProcessInit(id); void ChildProcessHandleNewConnection(id);  // The engine.
#define LOG(...) dprintf(2, "[page process] " __VA_ARGS__)

static id app;  // The connection.
static bool ask_app(const void *code, size_t size, bool again, int way, Signed *answer) {
  @autoreleasepool {
    SolenBox *box = [SolenBox box]; __block bool ok = false;
    xpc_dictionary_set_data(box->_x, "code", code, size); xpc_dictionary_set_int64(box->_x, "again", again); xpc_dictionary_set_int64(box->_x, "way", way);
    [[app synchronousRemoteObjectProxyWithErrorHandler:^(id why) { LOG("the app does not sign: %s\n", [[why description] UTF8String]); }] sign:box reply:^(SolenBox *it) {
      if (!it || !it->_x) return;
      size_t n = 0; const void *file = xpc_dictionary_get_data(it->_x, "file", &n);
      if (file && n && (answer->file = malloc(n))) { memcpy(answer->file, file, n); answer->size = n; ok = true; }
    }];
    return ok;
  }
}
static void signing_stopped(void) { @autoreleasepool { [[app remoteObjectProxyWithErrorHandler:^(id why) {}] signingStopped]; } }
static void make_folders(void) {
  char path[1100]; const char *home = solen_code_home(), *const parts[] = {"/Library", "/Library/Caches", "/Library/Caches/solen-code"};
  for (int i = 0; i < 3; i++) { snprintf(path, sizeof path, "%s%s", home ? home : "", parts[i]); mkdir(path, 0700); }
}

@interface SolenHelper : NSObject <NSExtensionRequestHandling> { id _engine; } @end
@implementation SolenHelper
- (void)beginRequestWithExtensionContext:(id)context {
  id endpoint = [[[[context inputItems] firstObject] userInfo] objectForKey:@"endpoint"];
  if (!endpoint) _exit(0);
  [self retain];  // As long as the process.
  app = [[K(NSXPCConnection) alloc] initWithListenerEndpoint:endpoint];
  [app setRemoteObjectInterface:[K(NSXPCInterface) interfaceWithProtocol:@protocol(SolenHost)]];
  [app setInvalidationHandler:^{ _exit(0); }]; [app setInterruptionHandler:^{ _exit(0); }];  // Nobody needs a page without the app.
  [app resume];
  // The engine in the app connects here.
  _engine = xpc_connection_create(0, 0);
  xpc_connection_set_event_handler(_engine, ^(id peer) {
    if (xpc_get_type(peer) != _xpc_type_connection) return;
    ChildProcessHandleNewConnection(peer); [self performSelectorInBackground:@selector(logTraps) withObject:nil];
  });
  xpc_connection_activate(_engine);
  SolenBox *hello = [SolenBox box];
  xpc_dictionary_set_string(hello->_x, "name", solen_app_name() ?: "");
  xpc_dictionary_set_int64(hello->_x, "memory", (int64_t)(os_proc_available_memory() >> 20));
  id own = xpc_endpoint_create(_engine); xpc_dictionary_set_value(hello->_x, "endpoint", own); [own release];
  [[app remoteObjectProxyWithErrorHandler:^(id why) { _exit(0); }] hello:hello reply:^(SolenBox *order) { [self performSelectorInBackground:@selector(prepare:) withObject:order]; }];
}
- (void)prepare:(SolenBox *)order {
  @autoreleasepool {
    const int log = xpc_dictionary_dup_fd(order->_x, "log"); if (log >= 0) { dup2(log, 1); dup2(log, 2); close(log); }
    solen_log_exceptions(); solen_follow_time_zone();
    if (xpc_dictionary_get_int64(order->_x, "first")) solen_forget_code();
    int way = (int)xpc_dictionary_get_int64(order->_x, "way"); const bool tested = xpc_dictionary_get_int64(order->_x, "tested");
    id host = [app remoteObjectProxyWithErrorHandler:^(id why) {}];
    const bool direct = way == SIGN_DIRECT;
    if (direct) {
      // Even after a successful first helper this process needs its own permission.
      if (!solen_entitled("com.apple.private.security.no-sandbox") || !solen_run_directly()) {
        way = 0;
        if (tested || !xpc_dictionary_get_int64(order->_x, "first")) signing_stopped();
      }
    } else if (way) make_folders();
    for (bool works = direct || tested; way && !works;) {
      solen_ask_app(ask_app, way, signing_stopped);
      works = solen_signing_works();
      LOG("signed code, way %d: %s\n", way, works ? "works" : "no");
      if (!works) { __block int next = 0; [[app synchronousRemoteObjectProxyWithErrorHandler:^(id why) {}] refused:way reply:^(int it) { next = it; }]; way = next; }
    }
    if (way) {
      solen_ask_app(direct ? 0 : ask_app, way, signing_stopped);
      void (*set_signer)(bool (*)(void *const *, const void *, size_t, size_t)) = (void (*)(bool (*)(void *const *, const void *, size_t, size_t)))dlsym((void *)-2, "SolenSetCodeSigner");
      if (set_signer) set_signer(solen_sign_code);
    }
    ChildProcessInit(nil);
    [host ready:way];
  }
}
- (void)logTraps { usleep(2000000); solen_log_traps(); }
@end

// iOS lets no extension unpack the address of another process's listener from a request, although it unpacks everything else there.
static bool (*validate)(id, SEL, id, id, bool);
static bool validate_or_endpoint(id self, SEL cmd, id class, id key, bool invocations) { return class == K(NSXPCListenerEndpoint) || validate(self, cmd, class, key, invocations); }
int main(int argc, char **argv) {
  if (argc == 2 && !strcmp(argv[1], "--solen-try-code")) solen_try_code();
  void *method = class_getInstanceMethod(K(NSXPCDecoder), @selector(_validateAllowedClass:forKey:allowingInvocations:));
  if (method) validate = (bool (*)(id, SEL, id, id, bool))method_setImplementation(method, (void *)validate_or_endpoint);
  return NSExtensionMain(argc, argv);
}
