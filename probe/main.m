// Ana uygulama: ölçer, yardımcı süreci önce tek tek (nerede öldüğünü bulmak için), sonra üçünü birden dener; sonuncuyu kasten çökertir.
#include "probe.h"
#define HELPERS 3
extern int UIApplicationMain(int, char **, id, id);
@interface UIResponder : NSObject @end
@interface SolenDelegate : UIResponder <SolenProbeHost> { id _window, _text, _listener, _ident; volatile int _reports, _ended, _emir, _tur; } @property(nonatomic, retain) id window; @end
static char g_log[65536];
@implementation SolenDelegate
@synthesize window = _window;
- (void)show:(id)s {
  appendf(g_log, sizeof g_log, "%s\n", [s UTF8String]);
  [_text setText:S(g_log)];
  char path[1024]; const char *home = getenv("HOME");
  snprintf(path, sizeof path, "%s/Documents/solen-deneme.txt", home ? home : "");
  FILE_ *f = fopen(path, "w");
  if (f) { fputs(g_log, f); fclose(f); }
}
- (void)log:(const char *)s { [self performSelectorOnMainThread:@selector(show:) withObject:S(s) waitUntilDone:false]; }
- (void)measure {
  @autoreleasepool {
    static char b[16384]; b[0] = 0;
    appendf(b, sizeof b, "SolenDeneme 2.0\n== ANA UYGULAMA ==\nLiveContainer=%s\n", getenv("LC_HOME_PATH") ? "evet" : "hayir");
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
// Önceki denemenin izlerini siler ve yardımcı sürecin okuyacağı modu bırakır.
- (void)resetTraces:(int)mod {
  _tur++;
  for (int i = 0; i < IZ_SAYI; i++) iz_yaz(i, 0);
  iz_yaz(IZ_MOD, (uint64_t)mod);
}
- (void)logTraces:(const char *)ad {
  char b[1024]; b[0] = 0;
  uint64_t m = iz_oku(IZ_MAIN), u = iz_oku(IZ_UC), o = iz_oku(IZ_OLCUM), sg = iz_oku(IZ_SINYAL);
  appendf(b, sizeof b, "[%s] iz: yuklendi_pid=%llu main=%s istek=%llu uc=%s", ad, iz_oku(IZ_YUKLENDI),
          m == 0 ? "HAYIR" : m == 1 ? "evet" : m == 2 ? "evet+izin" : "evet,YONTEM_YOK", iz_oku(IZ_ISTEK), u == 0 ? "-" : u == 1 ? "yok" : u == 2 ? "geldi" : "BILGI_YOK");
  if (o) appendf(b, sizeof b, " bellek_MB=%llu", o - 1); else appendf(b, sizeof b, " olcum=HAYIR");
  if (sg) appendf(b, sizeof b, " SINYAL=%llu adres=0x%llx", sg, iz_oku(IZ_SINYAL_ADRESI));
  if (iz_oku(IZ_CIKIS)) appendf(b, sizeof b, " kendisi_cikti");
  bool ex = iz_oku(IZ_ISTISNA), ce = iz_oku(IZ_BAGLANTI_HATASI);
  if (ex || ce) {
    char t[193] = {0};
    for (int i = 0; i < 24; i++) { uint64_t v = iz_oku(IZ_METIN + i); for (int k = 0; k < 8; k++) t[i * 8 + k] = (char)(v >> (8 * k)); }
    // Kesilmiş UTF-8 metni tümden düşürmesin diye ASCII dışı baytlar değiştirilir.
    for (int i = 0; i < 192; i++) if (t[i] & 0x80) t[i] = '?';
    appendf(b, sizeof b, "\n  %s: %s", ex ? "ISTISNA" : "BAGLANTI_HATASI", t);
  }
  [self log:b];
}
- (bool)start:(int)index endpoint:(bool)ep name:(const char *)ad {
  id err = nil, ext = nil, rid = nil; char b[1024]; const int tur = _tur;  // Önceki turun geç kapanan süreci bu turu etkilemesin.
  @try {
    ext = [[K(NSExtension) extensionWithIdentifier:_ident error:&err] retain];
    if (!ext) { snprintf(b, sizeof b, "[%s] surec %d BULUNAMADI: %s", ad, index, err ? [[err description] UTF8String] : "hata nesnesi yok"); [self log:b]; return false; }
    [ext setRequestInterruptionBlock:^(id r) {
      char t[128]; snprintf(t, sizeof t, "[%s] surec %d kapandi", ad, index);
      if (tur == _tur) _ended |= 1 << index; [self log:t];
    }];
    [ext setRequestCancellationBlock:^(id r, id e) {
      char t[1024]; snprintf(t, sizeof t, "[%s] surec %d istegi iptal: %s", ad, index, e ? [[e description] UTF8String] : "nedensiz");
      if (tur == _tur) _ended |= 1 << index; [self log:t];
    }];
    id item = [[K(NSExtensionItem) new] autorelease];
    id v[] = {[K(NSNumber) numberWithInt:index], ep ? [_listener endpoint] : nil}, k[] = {@"sira", @"uc"};
    [item setUserInfo:[K(NSDictionary) dictionaryWithObjects:v forKeys:k count:ep ? 2 : 1]];
    rid = [ext beginExtensionRequestWithInputItems:[K(NSArray) arrayWithObject:item] error:&err];
  } @catch (id e) {
    snprintf(b, sizeof b, "[%s] surec %d ana uygulamada ISTISNA: %s", ad, index, [[e description] UTF8String]); [self log:b]; return false;
  }
  if (!rid) snprintf(b, sizeof b, "[%s] surec %d BASLAMADI: %s", ad, index, err ? [[err description] UTF8String] : "hata nesnesi yok");
  else snprintf(b, sizeof b, "[%s] surec %d basladi pid=%d", ad, index, [ext pidForRequestIdentifier:rid]);
  [self log:b];
  return rid != nil;
}
// Koşul sağlanana dek en çok `ds` onda bir saniye bekler.
- (void)waitReports:(int)want ended:(int)mask limit:(int)ds {
  for (int i = 0; i < ds && _reports < want && (_ended & mask) != mask; i++) usleep(100000);
  usleep(500000);
}
- (void)runHelpers {
  @autoreleasepool {
    char b[512];
    _ident = [[self helperID] retain];
    snprintf(b, sizeof b, "== YARDIMCI SURECLER ==\nkimlik=%s", _ident ? [_ident UTF8String] : "YOK (eklentiler silinmis)");
    [self log:b];
    if (!_ident) { [self log:"== BITTI: tek surecli yedek mod gerekir =="]; return; }
    _listener = [[K(NSXPCListener) anonymousListener] retain];
    [_listener setDelegate:self];
    [_listener resume];
    // 1) Uç taşımayan istek: süreç hiç açılabiliyor mu?
    [self resetTraces:0]; _ended = 0;
    if ([self start:1 endpoint:false name:"ucsuz"]) {
      for (int i = 0; i < 50 && !iz_oku(IZ_OLCUM) && !_ended; i++) usleep(100000);
      usleep(500000);
    }
    [self logTraces:"ucsuz"];
    // 2) Uç taşıyan istek, üç izin modunda: ilk çalışan mod seçilir.
    static const char *const ad[] = {"uc,izinsiz", "uc,dar izin", "uc,tam izin"};
    int mod = -1;
    _emir = 2;
    for (int m = 0; m < 3 && mod < 0; m++) {
      [self resetTraces:m]; _reports = 0; _ended = 0;
      if ([self start:1 endpoint:true name:ad[m]]) [self waitReports:1 ended:2 limit:60];
      [self logTraces:ad[m]];
      if (_reports) mod = m;
    }
    // 3) Aynı anda üç süreç; sonuncusu kasten çöker.
    int rapor = 0, olen = 0;
    if (mod >= 0) {
      [self resetTraces:mod]; _reports = 0; _ended = 0; _emir = 0;
      for (int i = 1; i <= HELPERS; i++) [self start:i endpoint:true name:"uclu"];
      [self waitReports:HELPERS ended:14 limit:80];
      usleep(2000000);
      rapor = _reports; olen = _ended;
      [self logTraces:"uclu (son yazan)"];
    }
    snprintf(b, sizeof b, "== SONUC ==\nizin_modu=%d uclu_rapor=%d/%d kapanan=%s%s%s (beklenen: yalniz 3)\nCok surecli mimari: %s\n== BITTI ==", mod, rapor, HELPERS,
             olen & 2 ? "1 " : "", olen & 4 ? "2 " : "", olen & 8 ? "3" : "", rapor == HELPERS && olen == 8 ? "MUMKUN" : rapor ? "KISMEN" : "HENUZ HAYIR");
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
  static char b[16384]; b[0] = 0;
  @synchronized(self) {
    appendf(b, sizeof b, "-- surec %d raporu --\n%sortak_goruntu=%s", index, [(id)text UTF8String], px == PIXEL ? "CALISIYOR" : "HAYIR");
    [self log:b];
    _reports++;
  }
  reply(_emir ? _emir : index == HELPERS);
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
  [vc setTitle:@"Solen Deneme"];
  [[vc navigationItem] setRightBarButtonItem:[[K(UIBarButtonItem) alloc] initWithTitle:@"Kopyala" style:0 target:self action:@selector(copyLog)]];
  [_window setRootViewController:[[K(UINavigationController) alloc] initWithRootViewController:vc]];
  [_window makeKeyAndVisible];
  [self performSelectorInBackground:@selector(measure) withObject:nil];
  return true;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"SolenDelegate"); } }
