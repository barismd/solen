// Processes for pages, in the app. iOS lets an app have none of its own, but it starts extensions of apps in theirs, as many as are
// asked for. Solen has one extension (helper.m) that runs the engine; iOS itself never offers it to anybody. Where it cannot be
// started, all runs in one process: the installation may have left it out, and LiveContainer starts it only in newer versions.
#include "processes.h"
int dprintf(int, const char *, ...); int snprintf(char *, size_t, const char *, ...); char *getenv(const char *); void free(void *); int strcmp(const char *, const char *); size_t strlen(const char *); int atoi(const char *);
int open(const char *, int, ...); int close(int); long read(int, void *, size_t); long write(int, const void *, size_t); int usleep(unsigned); uint64_t clock_gettime_nsec_np(int); int sysctlbyname(const char *, void *, size_t *, void *, size_t);
void *dispatch_semaphore_create(long); long dispatch_semaphore_wait(void *, uint64_t); long dispatch_semaphore_signal(void *); uint64_t dispatch_time(uint64_t, int64_t);
#define LOG(...) dprintf(2, "[processes] " __VA_ARGS__)
#define NOW_MS() (clock_gettime_nsec_np(8) / 1000000)
typedef void (^Ended)(void);
typedef void (^Started)(id);

// What is known about the helpers. They are all alike, so what the first one finds out holds for the others.
static id identifier; static bool wants_code, proven, direct; static int way, last_time, number; static unsigned refused;  // A bit for each way.
static long memory; static char name[256];
// The next way to try: first the one that worked last time. 0: none is left.
static int next_way(void) {
  if (last_time && !(refused & 1u << last_time)) return last_time;
  for (int i = 1; i < SIGN_WAYS; i++) if (!(refused & 1u << i)) return i;
  return 0;
}
@class SolenProcess;
static SolenProcess *spare; static NSObject *guard; static void *answered;  // The first one, until the engine wants it.

// The engine knows this object as SolenHelper, see child_process_launcher_helper_ios.mm.
@interface SolenProcess : NSObject <SolenHost> {
 @public id _extension, _request, _listener, _link, _endpoint, _connection; int _number, _trying; bool _first, _ready, _over; uint64_t _began; Ended _ended; Started _started;
}
- (bool)begin; - (void)over:(const char *)why; - (bool)useWith:(Ended)ended started:(Started)started; - (id)connection; - (void)stop;
@end
static void begin_first(void);
static bool decided;  // The launcher waits no more.

@implementation SolenProcess
- (bool)begin {
  id error = nil;
  _began = NOW_MS(); @synchronized(guard) { _number = ++number; }
  @try {
    _extension = [[K(NSExtension) extensionWithIdentifier:identifier error:&error] retain];
    if (!_extension) { LOG("iOS does not know the helper: %s\n", error ? [[error description] UTF8String] : "no reason"); return false; }
    [_extension setRequestInterruptionBlock:^(id request) { [self over:"ended"]; }];
    [_extension setRequestCancellationBlock:^(id request, id why) { [self over:why ? [[why description] UTF8String] : "cancelled"]; }];
    _listener = [[K(NSXPCListener) anonymousListener] retain]; [_listener setDelegate:self]; [_listener resume];
    id item = [[K(NSExtensionItem) new] autorelease];
    [item setUserInfo:[K(NSDictionary) dictionaryWithObject:[_listener endpoint] forKey:@"endpoint"]];
    _request = [[_extension beginExtensionRequestWithInputItems:[K(NSArray) arrayWithObject:item] error:&error] retain];
  } @catch (id e) { LOG("iOS has changed: %s\n", [[e description] UTF8String]); return false; }
  if (!_request) { LOG("helper %d does not start: %s\n", _number, error ? [[error description] UTF8String] : "no reason"); return false; }
  LOG("helper %d is process %d\n", _number, [_extension pidForRequestIdentifier:_request]);
  return true;
}
// Any number of signs may say that the process is gone.
- (void)over:(const char *)why {
  [[self retain] autorelease];  // What holds this object is let go below.
  Ended ended; Started started; bool early;
  @synchronized(self) {
    if (_over) return;
    _over = true; ended = _ended; started = _started; _ended = nil; _started = nil; early = _first && !_ready;
  }
  // Signed code ends a process where iOS does not want it. Another one tries the next way.
  const bool code = _trying && !_ready; if (code) @synchronized(guard) { refused |= 1u << _trying; }
  LOG("helper %d, after %llu ms: %s\n", _number, NOW_MS() - _began, why);
  if (started) started(nil);
  if (ended) ended();
  [ended release]; [started release];
  [_link invalidate]; [_link setExportedObject:nil]; [_listener invalidate];
  // iOS keeps what it knows about the extension until the request has ended, and a process that is gone does not end it.
  if (_request) [_extension cancelExtensionRequestWithIdentifier:_request];
  [_extension setRequestInterruptionBlock:nil]; [_extension setRequestCancellationBlock:nil];
  if (!early) return;
  if (code) begin_first(); else dispatch_semaphore_signal(answered);
}
- (void)dealloc { [_extension release]; [_request release]; [_listener release]; [_link release]; [_endpoint release]; [_connection release]; [super dealloc]; }
- (bool)useWith:(Ended)ended started:(Started)started {
  @synchronized(self) {
    if (_over) return false;
    _ended = [ended copy];
    if (!_ready) { _started = [started copy]; return true; }
  }
  started(self); return true;
}
// Made when the engine asks for it, because iOS ends an app that lets go of a connection it never activated.
- (id)connection { if (!_connection) _connection = xpc_connection_create_from_endpoint(_endpoint); return _connection; }
- (void)stop {
  @synchronized(self) { if (_over) return; }
  if ([_extension respondsToSelector:@selector(_kill:)]) [_extension _kill:9]; else [_extension cancelExtensionRequestWithIdentifier:_request];
}
- (bool)listener:(id)listener shouldAcceptNewConnection:(id)link {
  @synchronized(self) { if (_link || _over) return false; _link = [link retain]; }
  [link setExportedInterface:[K(NSXPCInterface) interfaceWithProtocol:@protocol(SolenHost)]]; [link setExportedObject:self];
  [link setInvalidationHandler:^{ [self over:"its connection ended"]; }];
  [link resume]; return true;
}
- (void)hello:(SolenBox *)box reply:(void (^)(SolenBox *))reply {
  const char *its = xpc_dictionary_get_string(box->_x, "name"); id endpoint = xpc_dictionary_get_value(box->_x, "endpoint");
  if (_endpoint || !its || strlen(its) >= sizeof name || !endpoint || xpc_get_type(endpoint) != _xpc_type_endpoint) { [self stop]; return; }
  _endpoint = [endpoint retain];
  SolenBox *order = [SolenBox box]; int from;
  @synchronized(guard) {
    if (!*name) { snprintf(name, sizeof name, "%s", its); solen_sign_as(name); memory = (long)xpc_dictionary_get_int64(box->_x, "memory"); }
    const bool same = !strcmp(name, its); from = !wants_code || !same ? 0 : direct ? SIGN_DIRECT : proven ? way : next_way();
    _trying = proven || direct ? 0 : from;
  }
  LOG("helper %d answers after %llu ms, memory %ld MB, %s\n", _number, NOW_MS() - _began, (long)xpc_dictionary_get_int64(box->_x, "memory"), solen_app_name() && !strcmp(its, solen_app_name()) ? "named like the app" : "with a name of its own");
  xpc_dictionary_set_fd(order->_x, "log", 2); xpc_dictionary_set_int64(order->_x, "first", _first);
  xpc_dictionary_set_int64(order->_x, "way", from); xpc_dictionary_set_int64(order->_x, "tested", proven);
  reply(order);
}
- (void)refused:(int)which reply:(void (^)(int))reply {
  if (which > 0 && which < SIGN_WAYS) @synchronized(guard) { refused |= 1u << which; _trying = next_way(); }
  reply(_trying);
}
- (void)ready:(int)which {
  Started started;
  @synchronized(guard) { if (!proven) { proven = true; way = which; } }
  @synchronized(self) { if (_ready || _over) return; _ready = true; started = _started; _started = nil; }
  LOG("helper %d is ready after %llu ms, signed code: way %d\n", _number, NOW_MS() - _began, which);
  if (started) started(self);
  [started release];
  if (_first) dispatch_semaphore_signal(answered);
}
- (void)sign:(SolenBox *)box reply:(void (^)(SolenBox *))reply {
  size_t size = 0; const void *code = xpc_dictionary_get_data(box->_x, "code", &size); const int how = (int)xpc_dictionary_get_int64(box->_x, "way");
  Signed it = {0, 0}; SolenBox *answer = nil;
  if (!direct && wants_code && code && size && size <= 1u << 30 && solen_sign_for_helper(code, size, xpc_dictionary_get_int64(box->_x, "again"), how, &it)) {
    answer = [SolenBox box];
    xpc_dictionary_set_data(answer->_x, "file", it.file, it.size);
    free(it.file);
  }
  reply(answer);
}
- (void)signingStopped { solen_signing_stopped(); }
@end

static bool find_helper(void) {
  id folder = [[K(NSBundle) mainBundle] builtInPlugInsURL], files = folder ? [[K(NSFileManager) defaultManager] contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil] : nil;
  // Installers give it another name.
  for (unsigned long i = 0; i < [files count] && !identifier; i++) if ([[[files objectAtIndex:i] pathExtension] isEqualToString:@"appex"]) identifier = [[[K(NSBundle) bundleWithURL:[files objectAtIndex:i]] bundleIdentifier] retain];
  return identifier && K(NSExtension);
}
// Which way worked last time, for this version of Solen and of iOS. A way that iOS refuses costs a helper, and with it time.
// SIGN_WAYS stands for none.
static void remember(int what) {
  char path[1100], os[32] = "?", have[200] = "", want[200]; size_t n = sizeof os; sysctlbyname("kern.osversion", os, &n, 0, 0);
  snprintf(path, sizeof path, "%s/Library/Caches/solen-processes", getenv("HOME") ? getenv("HOME") : "");
  snprintf(want, sizeof want, "%d " VERSION " %s %s", what, os, solen_team() ?: "");
  const int file = open(path, what ? 0x601 : 0, 0600); if (file < 0) return;
  if (what) write(file, want, strlen(want));
  else if (read(file, have, sizeof have - 1) > 2 && !strcmp(have + 1, want + 1) && atoi(have) > 0) last_time = atoi(have);
  close(file);
}
static void begin_first(void) {
  @autoreleasepool {
    SolenProcess *one = [SolenProcess new], *old; one->_first = true;
    @synchronized(guard) { if (decided) { old = one; one = nil; } else { old = spare; spare = one; } }
    [old release]; if (!one) return;
    if (![one begin]) [one over:"not started"];
  }
}
// Starts the first helper, which the launcher waits for and the engine uses. False if there is none.
bool solen_begin_processes(bool code) {
  @autoreleasepool {
    if (!find_helper()) { LOG("no helper in this installation\n"); return false; }
    guard = [NSObject new]; answered = dispatch_semaphore_create(0); wants_code = code;
    // Direct permission belongs to each process. Never reuse or save a certificate trial for it.
    direct = getenv("SOLEN_DIRECT") != 0;
    if (!direct && code) remember(0);
    if (last_time >= SIGN_WAYS) { LOG("helpers had no signed code the last time\n"); return false; }
    begin_first();
    return true;
  }
}
// Called when signed code works in the app, but did not in any helper: the next start need not try again.
void solen_remember_no_code(void) { if (guard && !next_way()) remember(SIGN_WAYS); }
// Whether pages can have processes: then what one may use in MB, and if it runs signed code.
bool solen_wait_for_process(int ms, long *room, bool *code) {
  @autoreleasepool {
    bool late; int before;  // `ms` is for one helper. Each way to run signed code may need another.
    do { @synchronized(guard) { before = number; } late = dispatch_semaphore_wait(answered, dispatch_time(0, ms * 1000000ll)) != 0; } while (late && before != number);
    SolenProcess *one; @synchronized(guard) { one = [spare retain]; }
    bool good; @synchronized(one) { good = one->_ready && !one->_over; }
    if (late) LOG("no answer in %d ms\n", ms);
    if (memory) *room = memory;
    *code = good && way > 0;
    if (!direct && good && wants_code && way && way != last_time) remember(way);
    [one release]; return good;
  }
}
// The launcher decided for one process.
void solen_no_processes(void) {
  @autoreleasepool {
    SolenProcess *one; @synchronized(guard) { one = spare; spare = nil; decided = true; }
    solen_sign_as("");
    if (one) { one->_first = false; [one stop]; [one release]; }
  }
}
// The engine wants a process. `ended` is called once when it is gone; `started` once, without a process if there is none.
void solen_start_process(Ended ended, Started started) {
  @autoreleasepool {
    SolenProcess *one; @synchronized(guard) { one = spare; spare = nil; }
    if (one && [one useWith:ended started:started]) { [one release]; return; }
    [one release]; one = [SolenProcess new];
    [one useWith:ended started:started];
    if (![one begin]) [one over:"not started"];
    [one release];
  }
}
