// Main app: measures itself, starts one helper, then three; one is crashed and one is killed on purpose. Also shows layers drawn by
// the helpers and records whether they keep running while the app is in the background.
#include "probe.h"
#define HELPERS 3
extern int UIApplicationMain(int, char **, id, id);
@interface UIResponder : NSObject @end
@interface SolenDelegate : UIResponder <SolenProbeHost> {
  id _window, _text, _listener, _ident, _slot[3], _surface, _page, _ext[HELPERS + 1]; volatile int _reports, _ended, _order, _round, _ports, _portsDone, _closed;
  uint64_t _began[HELPERS + 1], _awayAt; volatile uint32_t _ticks; uint32_t _awayTicks, _awayHelper; volatile bool _ready;
} @property(nonatomic, retain) id window; @end
static char g_log[65536];
@implementation SolenDelegate
@synthesize window = _window;
- (void)show:(id)s {
  appendf(g_log, sizeof g_log, "%s\n", [s UTF8String]);
  [_text setText:S(g_log)];
  [_text scrollRangeToVisible:(Range){[S(g_log) length], 0}];
  char path[1024]; const char *home = getenv("HOME");
  snprintf(path, sizeof path, "%s/Documents/solen-probe.txt", home ? home : "");
  FILE_ *f = fopen(path, "w");
  if (f) { fputs(g_log, f); fclose(f); }
}
- (void)log:(const char *)s {
  id text = S(s);
  if (!text) {  // Cut in the middle of a UTF-8 sequence: keep the ASCII part instead of losing the line.
    char c[16384]; size_t n = 0;
    for (; s[n] && n < sizeof c - 1; n++) c[n] = s[n] & 0x80 ? '?' : s[n];
    c[n] = 0; text = S(c);
  }
  [self performSelectorOnMainThread:@selector(show:) withObject:text waitUntilDone:false];
}
- (void)measure {
  @autoreleasepool {
    static char b[16384]; b[0] = 0;
    appendf(b, sizeof b, "SolenProbe 3.0\n== MAIN APP ==\nLiveContainer=%s", getenv("LC_HOME_PATH") ? "yes" : "no");
    if (getenv("LC_HOME_PATH")) {
      id d = K(NSUserDefaults), info = [d respondsToSelector:@selector(guestAppInfo)] ? [d guestAppInfo] : nil;
      appendf(b, sizeof b, " guest_helpers=%s setting=%s", K(LCLivePlugIn) ? "yes" : "NO", !info ? "unknown" : [[info objectForKey:@"helperProcessesSupport"] boolValue] ? "on" : "OFF");
    }
    appendf(b, sizeof b, "\n");
    solen_measure(b, sizeof b, true);
    [self log:b]; b[0] = 0;
    solen_metal(b, sizeof b);
    unsigned own = layer_make(0, b, sizeof b);
    [self log:b];
    [self show:0 context:own];
    [self performSelectorInBackground:@selector(runHelpers) withObject:nil];
  }
  for (;; _ticks++) usleep(100000);
}
// Puts a layer that belongs to another (or the same) process into one of the squares at the bottom.
- (void)show:(int)slot context:(unsigned)context {
  if (!context || slot > 2) return;
  id n[] = {[K(NSNumber) numberWithInt:slot], [K(NSNumber) numberWithInt:(int)context]}, k[] = {@"slot", @"context"};
  [self performSelectorOnMainThread:@selector(attach:) withObject:[K(NSDictionary) dictionaryWithObjects:n forKeys:k count:2] waitUntilDone:false];
}
- (void)attach:(id)d {
  id host = [[K(CALayerHost) alloc] init];
  [host setAnchorPoint:(Point){0, 0}];
  [host setPosition:(Point){0, 0}];
  [host setContextId:(unsigned)[[d objectForKey:@"context"] intValue]];
  [[_slot[[[d objectForKey:@"slot"] intValue]] layer] addSublayer:host];
}
- (id)helperID {
  id url = [[K(NSBundle) mainBundle] builtInPlugInsURL];
  id list = url ? [[K(NSFileManager) defaultManager] contentsOfDirectoryAtURL:url includingPropertiesForKeys:nil options:0 error:nil] : nil;
  for (unsigned long i = 0; i < [list count]; i++)
    if ([[[list objectAtIndex:i] pathExtension] isEqualToString:@"appex"])
      return [[K(NSBundle) bundleWithURL:[list objectAtIndex:i]] bundleIdentifier];
  return nil;
}
// Clears the traces of the previous attempt and leaves the mode for the helper to read.
- (void)resetTraces:(int)mode {
  _round++;
  for (int i = 0; i < T_COUNT; i++) trace_set(i, 0);
  trace_set(T_MODE, (uint64_t)mode);
}
- (void)logTraces:(const char *)label {
  char b[1024]; b[0] = 0;
  uint64_t m = trace_get(T_MAIN), u = trace_get(T_ENDPOINT), o = trace_get(T_MEASURED), sg = trace_get(T_SIGNAL);
  appendf(b, sizeof b, "[%s] trace: loaded_pid=%llu main=%s request=%llu endpoint=%s", label, trace_get(T_LOADED),
          m == 0 ? "NO" : m == 1 ? "yes" : m == 2 ? "yes+patched" : "yes,METHOD_MISSING", trace_get(T_REQUEST), u == 0 ? "-" : u == 1 ? "none" : u == 2 ? "received" : "NO_INFO");
  if (o) appendf(b, sizeof b, " memory_MB=%llu", o - 1); else appendf(b, sizeof b, " measured=NO");
  appendf(b, sizeof b, " stage=%llu", trace_get(T_STAGE));
  if (sg) appendf(b, sizeof b, " SIGNAL=%llu addr=0x%llx", sg, trace_get(T_SIGNAL_ADDR));
  if (trace_get(T_EXITED)) appendf(b, sizeof b, " exited_by_itself");
  bool ex = trace_get(T_EXCEPTION), ce = trace_get(T_CONN_ERROR);
  if (ex || ce) {
    char t[193] = {0};
    for (int i = 0; i < 24; i++) { uint64_t v = trace_get(T_TEXT + i); for (int k = 0; k < 8; k++) t[i * 8 + k] = (char)(v >> (8 * k)); }
    // Non-ASCII bytes are replaced so a cut-off UTF-8 sequence cannot drop the whole text.
    for (int i = 0; i < 192; i++) if (t[i] & 0x80) t[i] = '?';
    appendf(b, sizeof b, "\n  %s: %s", ex ? "EXCEPTION" : "CONNECTION_ERROR", t);
  }
  [self log:b];
}
- (bool)start:(int)index endpoint:(bool)ep name:(const char *)label {
  id err = nil, ext = nil, rid = nil; char b[4096]; const int round = _round;  // A helper of an earlier round that closes late must not affect this round.
  @try {
    ext = [[K(NSExtension) extensionWithIdentifier:_ident error:&err] retain];
    if (!ext) { snprintf(b, sizeof b, "[%s] helper %d NOT FOUND: %s", label, index, err ? [[err description] UTF8String] : "no error object"); [self log:b]; return false; }
    [ext setRequestInterruptionBlock:^(id r) {
      char t[128]; snprintf(t, sizeof t, "[%s] helper %d closed", label, index);
      if (round == _round) _ended |= 1 << index; [self log:t];
    }];
    [ext setRequestCancellationBlock:^(id r, id e) {
      char t[4096]; snprintf(t, sizeof t, "[%s] helper %d request cancelled: %s", label, index, e ? [[e description] UTF8String] : "no reason");
      if (round == _round) _ended |= 1 << index; [self log:t];
    }];
    _ext[index] = ext; _began[index] = NOW_MS();
    id item = [[K(NSExtensionItem) new] autorelease];
    id v[] = {[K(NSNumber) numberWithInt:round * 16 + index], ep ? [_listener endpoint] : nil}, k[] = {@"index", @"endpoint"};
    [item setUserInfo:[K(NSDictionary) dictionaryWithObjects:v forKeys:k count:ep ? 2 : 1]];
    rid = [ext beginExtensionRequestWithInputItems:[K(NSArray) arrayWithObject:item] error:&err];
  } @catch (id e) {
    snprintf(b, sizeof b, "[%s] helper %d EXCEPTION in main app: %s", label, index, [[e description] UTF8String]); [self log:b]; return false;
  }
  if (!rid) snprintf(b, sizeof b, "[%s] helper %d DID NOT START: %s", label, index, err ? [[err description] UTF8String] : "no error object");
  else snprintf(b, sizeof b, "[%s] helper %d started pid=%d", label, index, [ext pidForRequestIdentifier:rid]);
  [self log:b];
  return rid != nil;
}
// Waits until the condition holds, for at most `ds` tenths of a second.
- (void)waitReports:(int)want ended:(int)mask limit:(int)ds {
  for (int i = 0; i < ds && _reports < want && (_ended & mask) != mask; i++) usleep(100000);
  usleep(500000);
}
- (void)runHelpers {
  @autoreleasepool {
    char b[1024];
    _ident = [[self helperID] retain];
    snprintf(b, sizeof b, "== HELPER PROCESSES ==\nidentifier=%s", _ident ? [_ident UTF8String] : "NONE (extensions were removed)");
    [self log:b];
    if (!_ident) { [self log:"== FINISHED: no helper, single process needed. Press Copy =="]; [self title:@"FINISHED"]; return; }
    _listener = [[K(NSXPCListener) anonymousListener] retain];
    [_listener setDelegate:self];
    [_listener resume];
    // 1) One helper; allow only the endpoint class first (enough on iOS 27.2.1), everything as a fallback.
    static const char *const label[] = {"", "one helper", "one helper, full patch"};
    int mode = 0;
    _order = 2;
    for (int m = 1; m < 3 && !mode; m++) {
      [self resetTraces:m]; _reports = 0; _ended = 0;
      if ([self start:1 endpoint:true name:label[m]]) [self waitReports:1 ended:2 limit:150];
      [self logTraces:label[m]];
      if (_reports) mode = m;
    }
    // 2) Three processes, started one after the other like the engine will; the third crashes on purpose.
    int reports = 0, crashed = 0, killed = 0, ports = 0;
    if (mode) {
      [self resetTraces:mode]; _reports = 0; _ended = 0; _order = 0; _ports = 0; _portsDone = 0;
      for (int i = 1; i <= HELPERS; i++) { [self start:i endpoint:true name:"three"]; [self waitReports:i ended:1 << i limit:150]; }
      for (int i = 0; i < 200 && _portsDone < 2; i++) usleep(100000);  // Longer than the handshake's own time limits.
      usleep(2000000);
      reports = _reports; crashed = _ended; ports = _ports;
      [self logTraces:"three (last writer)"];
      // 3) Can the app end a helper that no longer answers?
      if ([_ext[2] respondsToSelector:@selector(_kill:)]) [_ext[2] _kill:9]; else [self log:"kill method MISSING"];
      usleep(2000000);
      killed = _ended & ~crashed; _closed = _ended & 2;
    }
    snprintf(b, sizeof b, "== RESULT ==\npatch_mode=%d reports=%d/%d crashed=%s killed=%s ports=%d/2\nMulti-process: %s\n"
             "1) The squares below should be BLUE, GREEN, EMPTY. Take a screenshot now.\n"
             "2) Go to the Home Screen for 20 seconds and come back.\n3) Wait for FINISHED, then press Copy.", mode, reports, HELPERS,
             crashed == 8 ? "only_3_ok" : crashed ? "WRONG" : "NO", killed == 4 ? "only_2_ok" : killed ? "WRONG" : "NO", ports,
             reports == HELPERS && crashed == 8 && killed == 4 && ports == 2 ? "READY" : reports ? "PARTLY" : "NOT YET");
    [self log:b];
    [self title:@"NOW: SCREENSHOT, HOME SCREEN"];
    _ready = true;
  }
}
- (void)title:(id)t { [_page performSelectorOnMainThread:@selector(setTitle:) withObject:t waitUntilDone:false]; }
- (uint32_t)helperTicks { return _surface ? ((volatile uint32_t *)[_surface baseAddress])[1] : 0; }
- (void)applicationDidEnterBackground:(id)app { if (!_ready) [self log:"WARNING: left the app before the tests were finished; run it again"]; _awayAt = NOW_MS(); _awayTicks = _ticks; _awayHelper = [self helperTicks]; }
- (void)applicationWillEnterForeground:(id)app {
  if (!_awayAt) return;
  char b[256]; uint64_t ms = NOW_MS() - _awayAt; _awayAt = 0;
  snprintf(b, sizeof b, "background: away_s=%llu app_ran_s=%u helper_ran_s=%u", ms / 1000, (_ticks - _awayTicks) / 10, ([self helperTicks] - _awayHelper) / 10);
  [self log:b];
  [self performSelector:@selector(afterReturn:) withObject:[K(NSNumber) numberWithInt:(int)[self helperTicks]] afterDelay:2.0];
}
- (void)afterReturn:(id)before {
  char b[256];
  snprintf(b, sizeof b, "after return: helper_1_runs=%s closed_before=%s closed_now=%s%s", [self helperTicks] != (uint32_t)[before intValue] ? "yes" : "NO",
           _closed ? "YES" : "no", _ended & 2 ? "YES" : "no", _ready ? "\n== FINISHED == Press Copy." : "");
  [self log:b];
  if (_ready) [self title:@"FINISHED: PRESS COPY"];
}
- (bool)listener:(id)l shouldAcceptNewConnection:(id)c {
  [c setExportedInterface:[K(NSXPCInterface) interfaceWithProtocol:@protocol(SolenProbeHost)]];
  [c setExportedObject:self];
  [c resume];
  return true;
}
- (void)helperReport:(NSString *)text index:(int)index surface:(IOSurface *)surface context:(unsigned)context reply:(void (^)(int, SolenBox *))reply {
  uint32_t px = 0; id s = (id)surface;
  if (s) { [s lockWithOptions:1 seed:0]; px = *(uint32_t *)[s baseAddress]; [s unlockWithOptions:1 seed:0]; }
  if (index / 16 != _round) { reply(2, nil); return; }  // Late report from an earlier round: tell that helper to exit.
  index %= 16;
  int order = _order ? _order : index == HELPERS;
  static char b[17000]; void *state = 0; SolenBox *box = nil;
  @synchronized(self) {
    b[0] = 0;
    appendf(b, sizeof b, "-- helper %d report after %llu ms --\n%sshared_surface=%s", index, NOW_MS() - _began[index], [(id)text UTF8String], px == PIXEL ? "WORKS" : "NO");
    if (!order) {
      if (index == 1) _surface = [s retain];
      appendf(b, sizeof b, "\n"); box = ports_box(b, sizeof b, &state);
      [self show:index context:context];
    }
    [self log:b];
    _reports++;
  }
  reply(order, box);
  if (state) {  // Answers on this connection's own queue; the helper's next message waits until this is finished.
    char t[256]; t[0] = 0;
    appendf(t, sizeof t, "[ports %d] ", index);
    ports_serve(state, t, sizeof t);
    [self log:t];
  }
}
- (void)helperPorts:(NSString *)text index:(int)index ok:(bool)ok {
  char t[600]; snprintf(t, sizeof t, "[ports %d] %s", index % 16, [(id)text UTF8String]);
  if (index / 16 == _round) { if (ok) _ports++; _portsDone++; }
  [self log:t];
}
- (void)copyLog { [[K(UIPasteboard) generalPasteboard] setString:S(g_log)]; }
- (bool)application:(id)app didFinishLaunchingWithOptions:(id)opts {
  Rect r = [[K(UIScreen) mainScreen] bounds];
  _window = [[K(UIWindow) alloc] initWithFrame:r];
  id vc = [K(UIViewController) new];
  _text = [[K(UITextView) alloc] initWithFrame:r];
  [_text setEditable:false]; [_text setAutoresizingMask:18]; [_text setAlwaysBounceVertical:true];
  [_text setFont:[K(UIFont) monospacedSystemFontOfSize:11 weight:0]];
  // Three squares at the bottom: this app's own layer, helper 1 and helper 2.
  [_text setFrame:(Rect){0, 0, r.w, r.h - 130}];
  [[vc view] addSubview:_text];
  [[vc view] setBackgroundColor:[K(UIColor) colorWithRed:0.85 green:0.85 blue:0.85 alpha:1]];
  static const char *const names[] = {"app", "helper 1", "helper 2"};
  for (int i = 0; i < 3; i++) {
    double x = 24 + i * 96;
    _slot[i] = [[K(UIView) alloc] initWithFrame:(Rect){x, r.h - 118, 64, 64}];
    [_slot[i] setBackgroundColor:[K(UIColor) colorWithRed:0.3 green:0.3 blue:0.3 alpha:1]];
    [_slot[i] setClipsToBounds:true]; [_slot[i] setAutoresizingMask:8];
    id name = [[K(UILabel) alloc] initWithFrame:(Rect){x - 10, r.h - 52, 84, 16}];
    [name setText:S(names[i])]; [name setTextAlignment:1]; [name setAutoresizingMask:8];
    [name setFont:[K(UIFont) monospacedSystemFontOfSize:11 weight:0]];
    [[vc view] addSubview:_slot[i]]; [[vc view] addSubview:name];
  }
  _page = vc; [vc setTitle:@"RUNNING, DO NOT LEAVE"];
  [[vc navigationItem] setRightBarButtonItem:[[K(UIBarButtonItem) alloc] initWithTitle:@"Copy" style:0 target:self action:@selector(copyLog)]];
  [_window setRootViewController:[[K(UINavigationController) alloc] initWithRootViewController:vc]];
  [_window makeKeyAndVisible];
  [self performSelectorInBackground:@selector(measure) withObject:nil];
  return true;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"SolenDelegate"); } }
