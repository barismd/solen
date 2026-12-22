// Yardımcı süreç: kendi sınırlarını ölçer, bir IOSurface doldurur ve ikisini ana uygulamaya XPC ile yollar.
// Her aşamada iz bırakır; ölürse ana uygulama nedenini bu izlerden okur.
#include "probe.h"
extern int NSExtensionMain(int, char **);
extern void NSSetUncaughtExceptionHandler(void (*)(id));
extern void *class_getInstanceMethod(id, SEL);
extern void *method_setImplementation(void *, void *);
struct sigact { void *handler; uint32_t mask; int flags; };
extern int sigaction(int, const struct sigact *, struct sigact *);
static void on_signal(int sig, const char *info, void *ctx) {
  iz_yaz(IZ_SINYAL_ADRESI, *(const uint64_t *)(info + 24));  // siginfo_t.si_addr
  iz_yaz(IZ_SINYAL, (uint64_t)sig);
}
static void on_exception(id e) {
  char t[200]; snprintf(t, sizeof t, "%s: %s", [[e name] UTF8String] ?: "?", [[e reason] UTF8String] ?: "?");
  iz_metin(t); iz_yaz(IZ_ISTISNA, 1);
}
static void on_exit_(void) { iz_yaz(IZ_CIKIS, 1); }
__attribute__((constructor)) static void loaded(void) {
  for (int i = 0; i < IZ_SAYI; i++) iz_oku(i);  // Kanallar önden açılır; sinyal işleyicisi içinde kayıt yapılmaz.
  iz_yaz(IZ_YUKLENDI, (uint64_t)getpid());
}

// iOS, eklenti isteğinin içinde bağlantı ucu (NSXPCListenerEndpoint) taşınmasını sınıf denetimiyle reddedebiliyor.
// Mod 1 yalnızca bu sınıfa izin verir, mod 2 denetimi tümüyle geçer, mod 0 hiç dokunmaz.
static bool (*orig_validate)(id, SEL, id, id, bool);
static bool allow_endpoint(id self, SEL cmd, id cls, id key, bool inv) {
  return cls == K(NSXPCListenerEndpoint) ? true : orig_validate(self, cmd, cls, key, inv);
}
static bool allow_all(id self, SEL cmd, id cls, id key, bool inv) { return true; }

@interface SolenHelper : NSObject <NSExtensionRequestHandling> @end
@implementation SolenHelper
- (void)beginRequestWithExtensionContext:(id)ctx {
  iz_yaz(IZ_ISTEK, 1);
  id info = [[[ctx inputItems] firstObject] userInfo];
  id endpoint = [info objectForKey:@"uc"];
  int index = [[info objectForKey:@"sira"] intValue];
  iz_yaz(IZ_UC, endpoint ? 2 : info ? 1 : 3);
  static char buf[16384];
  solen_measure(buf, sizeof buf);
  iz_yaz(IZ_OLCUM, (uint64_t)(os_proc_available_memory() >> 20) + 1);
  if (!endpoint) return;
  id one = [K(NSNumber) numberWithInt:16], four = [K(NSNumber) numberWithInt:4], fmt = [K(NSNumber) numberWithInt:'BGRA'];
  id v[] = {one, one, four, fmt}, k[] = {@"IOSurfaceWidth", @"IOSurfaceHeight", @"IOSurfaceBytesPerElement", @"IOSurfacePixelFormat"};
  id surface = [[K(IOSurface) alloc] initWithProperties:[K(NSDictionary) dictionaryWithObjects:v forKeys:k count:4]];
  if (surface) { [surface lockWithOptions:0 seed:0]; *(uint32_t *)[surface baseAddress] = PIXEL; [surface unlockWithOptions:0 seed:0]; }
  id conn = [[K(NSXPCConnection) alloc] initWithListenerEndpoint:endpoint];
  [conn setRemoteObjectInterface:[K(NSXPCInterface) interfaceWithProtocol:@protocol(SolenProbeHost)]];
  [conn resume];
  [[conn remoteObjectProxyWithErrorHandler:^(id e) {
    iz_metin([[e description] UTF8String] ?: "?"); iz_yaz(IZ_BAGLANTI_HATASI, 1);
  }] helperReport:(NSString *)S(buf) index:index surface:surface reply:^(int emir) {
    if (emir == 1) abort();  // Çökme yalıtımı denemesi: yalnızca bu süreç ölmeli.
    if (emir == 2) _exit(0);
  }];
}
@end
int main(int argc, char **argv) {
  struct sigact sa = {(void *)on_signal, 0, 0x40 | 0x04};  // SA_SIGINFO | SA_RESETHAND
  const int sigs[] = {4, 5, 6, 8, 10, 11, 12};
  for (int i = 0; i < 7; i++) sigaction(sigs[i], &sa, 0);
  NSSetUncaughtExceptionHandler(on_exception);
  atexit(on_exit_);
  uint64_t mod = iz_oku(IZ_MOD), durum = 1;
  if (mod) {
    void *m = class_getInstanceMethod(K(NSXPCDecoder), @selector(_validateAllowedClass:forKey:allowingInvocations:));
    durum = m ? 2 : 3;
    if (m) orig_validate = (void *)method_setImplementation(m, mod == 1 ? (void *)allow_endpoint : (void *)allow_all);
  }
  iz_yaz(IZ_MAIN, durum);
  return NSExtensionMain(argc, argv);
}
