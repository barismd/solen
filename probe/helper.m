// Helper process: measures its own limits, fills an IOSurface and sends both to the main app over XPC.
// It leaves a trace at every stage; if it dies, the main app reads the reason from those traces.
#include "probe.h"
extern int NSExtensionMain(int, char **);
extern void NSSetUncaughtExceptionHandler(void (*)(id));
extern void *class_getInstanceMethod(id, SEL);
extern void *method_setImplementation(void *, void *);
struct sigact { void *handler; uint32_t mask; int flags; };
extern int sigaction(int, const struct sigact *, struct sigact *);
static void on_signal(int sig, const char *info, void *ctx) {
  trace_set(T_SIGNAL_ADDR, *(const uint64_t *)(info + 24));  // siginfo_t.si_addr
  trace_set(T_SIGNAL, (uint64_t)sig);
}
static void on_exception(id e) {
  char t[200]; snprintf(t, sizeof t, "%s: %s", [[e name] UTF8String] ?: "?", [[e reason] UTF8String] ?: "?");
  trace_text(t); trace_set(T_EXCEPTION, 1);
}
static void on_exit_(void) { trace_set(T_EXITED, 1); }
__attribute__((constructor)) static void loaded(void) {
  for (int i = 0; i < T_COUNT; i++) trace_get(i);  // Channels are opened up front; nothing is registered inside the signal handler.
  trace_set(T_LOADED, (uint64_t)getpid());
}

// The class check in iOS may reject an NSXPCListenerEndpoint carried inside an extension request.
// Mode 1 allows only that class, mode 2 skips the check entirely, mode 0 leaves it alone.
static bool (*orig_validate)(id, SEL, id, id, bool);
static bool allow_endpoint(id self, SEL cmd, id cls, id key, bool inv) {
  return cls == K(NSXPCListenerEndpoint) ? true : orig_validate(self, cmd, cls, key, inv);
}
static bool allow_all(id self, SEL cmd, id cls, id key, bool inv) { return true; }

@interface SolenHelper : NSObject <NSExtensionRequestHandling> @end
@implementation SolenHelper
- (void)beginRequestWithExtensionContext:(id)ctx {
  trace_set(T_REQUEST, 1);
  id info = [[[ctx inputItems] firstObject] userInfo];
  id endpoint = [info objectForKey:@"endpoint"];
  int index = [[info objectForKey:@"index"] intValue];
  trace_set(T_ENDPOINT, endpoint ? 2 : info ? 1 : 3);
  static char buf[16384];
  solen_measure(buf, sizeof buf);
  trace_set(T_MEASURED, (uint64_t)(os_proc_available_memory() >> 20) + 1);
  if (!endpoint) return;
  id one = [K(NSNumber) numberWithInt:16], four = [K(NSNumber) numberWithInt:4], fmt = [K(NSNumber) numberWithInt:'BGRA'];
  id v[] = {one, one, four, fmt}, k[] = {@"IOSurfaceWidth", @"IOSurfaceHeight", @"IOSurfaceBytesPerElement", @"IOSurfacePixelFormat"};
  id surface = [[K(IOSurface) alloc] initWithProperties:[K(NSDictionary) dictionaryWithObjects:v forKeys:k count:4]];
  if (surface) { [surface lockWithOptions:0 seed:0]; *(uint32_t *)[surface baseAddress] = PIXEL; [surface unlockWithOptions:0 seed:0]; }
  id conn = [[K(NSXPCConnection) alloc] initWithListenerEndpoint:endpoint];
  [conn setRemoteObjectInterface:[K(NSXPCInterface) interfaceWithProtocol:@protocol(SolenProbeHost)]];
  [conn resume];
  [[conn remoteObjectProxyWithErrorHandler:^(id e) {
    trace_text([[e description] UTF8String] ?: "?"); trace_set(T_CONN_ERROR, 1);
  }] helperReport:(NSString *)S(buf) index:index surface:surface reply:^(int order) {
    if (order == 1) abort();  // Crash isolation test: only this process should die.
    if (order == 2) _exit(0);
  }];
}
@end
int main(int argc, char **argv) {
  struct sigact sa = {(void *)on_signal, 0, 0x40 | 0x04};  // SA_SIGINFO | SA_RESETHAND
  const int sigs[] = {4, 5, 6, 8, 10, 11, 12};
  for (int i = 0; i < 7; i++) sigaction(sigs[i], &sa, 0);
  NSSetUncaughtExceptionHandler(on_exception);
  atexit(on_exit_);
  uint64_t mode = trace_get(T_MODE), state = 1;
  if (mode) {
    void *m = class_getInstanceMethod(K(NSXPCDecoder), @selector(_validateAllowedClass:forKey:allowingInvocations:));
    state = m ? 2 : 3;
    if (m) orig_validate = (void *)method_setImplementation(m, mode == 1 ? (void *)allow_endpoint : (void *)allow_all);
  }
  trace_set(T_MAIN, state);
  return NSExtensionMain(argc, argv);
}
