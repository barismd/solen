// Main app: measures, runs the helper one at a time (to find where it dies), then three at once and crashes the last on purpose.
#include "probe.h"
#define HELPERS 3
extern int UIApplicationMain(int, char **, id, id);
@interface UIResponder : NSObject @end
@interface SolenDelegate : UIResponder <SolenProbeHost> { id _window, _text, _listener, _ident; volatile int _reports, _ended, _order, _round; } @property(nonatomic, retain) id window; @end
static char g_log[65536];
@implementation SolenDelegate
@synthesize window = _window;
- (void)show:(id)s {
  appendf(g_log, sizeof g_log, "%s\n", [s UTF8String]);
  [_text setText:S(g_log)];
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
    appendf(b, sizeof b, "SolenProbe 2.1\n== MAIN APP ==\nLiveContainer=%s\n", getenv("LC_HOME_PATH") ? "yes" : "no");
    solen_measure(b, sizeof b);
    [self log:b];
    [self performSelectorInBackground:@selector(runHelpers) withObject:nil];
  }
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
    char b[512];
    _ident = [[self helperID] retain];
    snprintf(b, sizeof b, "== HELPER PROCESSES ==\nidentifier=%s", _ident ? [_ident UTF8String] : "NONE (extensions were removed)");
    [self log:b];
    if (!_ident) { [self log:"== DONE: single-process fallback needed =="]; return; }
    _listener = [[K(NSXPCListener) anonymousListener] retain];
    [_listener setDelegate:self];
    [_listener resume];
    // 1) Request without an endpoint: can the process start at all?
    [self resetTraces:0]; _ended = 0;
    if ([self start:1 endpoint:false name:"no endpoint"]) {
      for (int i = 0; i < 50 && !trace_get(T_MEASURED) && !_ended; i++) usleep(100000);
      usleep(500000);
    }
    [self logTraces:"no endpoint"];
    // 2) Request with an endpoint in three permission modes; the first one that works is kept.
    static const char *const label[] = {"endpoint, unpatched", "endpoint, narrow patch", "endpoint, full patch"};
    int mode = -1;
    _order = 2;
    for (int m = 0; m < 3 && mode < 0; m++) {
      [self resetTraces:m]; _reports = 0; _ended = 0;
      if ([self start:1 endpoint:true name:label[m]]) [self waitReports:1 ended:2 limit:100];
      [self logTraces:label[m]];
      if (_reports) mode = m;
    }
    // 3) Three processes at once; the last one crashes on purpose.
    int reports = 0, ended = 0;
    if (mode >= 0) {
      [self resetTraces:mode]; _reports = 0; _ended = 0; _order = 0;
      for (int i = 1; i <= HELPERS; i++) [self start:i endpoint:true name:"three"];
      [self waitReports:HELPERS ended:14 limit:100];
      usleep(2000000);
      reports = _reports; ended = _ended;
      [self logTraces:"three (last writer)"];
    }
    snprintf(b, sizeof b, "== RESULT ==\npatch_mode=%d three_reports=%d/%d closed=%s%s%s (expected: only 3)\nMulti-process: %s\n== DONE ==", mode, reports, HELPERS,
             ended & 2 ? "1 " : "", ended & 4 ? "2 " : "", ended & 8 ? "3" : "", reports == HELPERS && ended == 8 ? "POSSIBLE" : reports ? "PARTLY" : "NOT YET");
    [self log:b];
  }
}
- (bool)listener:(id)l shouldAcceptNewConnection:(id)c {
  [c setExportedInterface:[K(NSXPCInterface) interfaceWithProtocol:@protocol(SolenProbeHost)]];
  [c setExportedObject:self];
  [c resume];
  return true;
}
- (void)helperReport:(NSString *)text index:(int)index surface:(IOSurface *)surface reply:(void (^)(int))reply {
  uint32_t px = 0; id s = (id)surface;
  if (s) { [s lockWithOptions:1 seed:0]; px = *(uint32_t *)[s baseAddress]; [s unlockWithOptions:1 seed:0]; }
  if (index / 16 != _round) { reply(2); return; }  // Late report from an earlier round: tell that helper to exit.
  index %= 16;
  static char b[16384];
  @synchronized(self) {
    b[0] = 0;
    appendf(b, sizeof b, "-- helper %d report --\n%sshared_surface=%s", index, [(id)text UTF8String], px == PIXEL ? "WORKS" : "NO");
    [self log:b];
    _reports++;
  }
  reply(_order ? _order : index == HELPERS);
}
- (void)copyLog { [[K(UIPasteboard) generalPasteboard] setString:S(g_log)]; }
- (bool)application:(id)app didFinishLaunchingWithOptions:(id)opts {
  Rect r = [[K(UIScreen) mainScreen] bounds];
  _window = [[K(UIWindow) alloc] initWithFrame:r];
  id vc = [K(UIViewController) new];
  _text = [[K(UITextView) alloc] initWithFrame:r];
  [_text setEditable:false]; [_text setAutoresizingMask:18]; [_text setAlwaysBounceVertical:true];
  [_text setFont:[K(UIFont) monospacedSystemFontOfSize:11 weight:0]];
  [[vc view] addSubview:_text];
  [vc setTitle:@"Solen Probe"];
  [[vc navigationItem] setRightBarButtonItem:[[K(UIBarButtonItem) alloc] initWithTitle:@"Copy" style:0 target:self action:@selector(copyLog)]];
  [_window setRootViewController:[[K(UINavigationController) alloc] initWithRootViewController:vc]];
  [_window makeKeyAndVisible];
  [self performSelectorInBackground:@selector(measure) withObject:nil];
  return true;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"SolenDelegate"); } }
