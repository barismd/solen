// iOS never lets anything else be mapped where signed code was mapped once, not even after munmap(), so every place is used once.
// Runs machine code that Solen makes on the device, without JIT: the code becomes a library file, is signed with the user's own
// certificate and is mapped from that file, as iOS does with every library. The user chooses the certificate in the interface:
// the one LiveContainer signs apps with, which is read where LiveContainer keeps it, or an own one, which is in the Keychain.
// It is only read when code has to be signed, stays in memory and never leaves the device.
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef const void *Ref;
int dprintf(int, const char *, ...); int snprintf(char *, size_t, const char *, ...); char *getenv(const char *); void *memcpy(void *, const void *, size_t);
int open(const char *, int, ...); int close(int); int mkdir(const char *, int); int unlink(const char *); long write(int, const void *, size_t); int fcntl(int, int, ...);
void *mmap(void *, size_t, int, int, int, long); int munmap(void *, size_t); int *__error(void); uint64_t clock_gettime_nsec_np(int); void *malloc(size_t); void free(void *);
int pthread_mutex_lock(void *); int pthread_mutex_unlock(void *); void *objc_autoreleasePoolPush(void); void objc_autoreleasePoolPop(void *); void objc_release(void *);
void *dlsym(void *, const char *); void *objc_msgSend(void *, void *, ...); void *sel_registerName(const char *); void *objc_getClass(const char *);
#define LOG(...) dprintf(2, "[signed code] " __VA_ARGS__)
#define FUNCTION(result, name, ...) result (*name)(__VA_ARGS__) = (result (*)(__VA_ARGS__))dlsym((void *)-2, #name)
#define CONSTANT(name) (*(Ref *)dlsym((void *)-2, #name))
enum { PAGE = 0x4000 };

static void *send(void *object, const char *name) { return object ? objc_msgSend(object, sel_registerName(name)) : 0; }
static void *send1(void *object, const char *name, const void *a) { return object ? ((void *(*)(void *, void *, const void *))objc_msgSend)(object, sel_registerName(name), a) : 0; }
static void *string(const char *s) { return send1(objc_getClass("NSString"), "stringWithUTF8String:", s); }

// A permission this app was signed with. Sideloading tools drop those that the account or the app's name does not have, and
// inside LiveContainer it is LiveContainer's that count, so only the running app can tell.
static void *entitlement(const char *name) {
  FUNCTION(Ref, SecTaskCreateFromSelf, Ref);
  FUNCTION(Ref, SecTaskCopyValueForEntitlement, Ref, Ref, Ref *);
  if (!SecTaskCreateFromSelf || !SecTaskCopyValueForEntitlement) return 0;
  return (void *)SecTaskCopyValueForEntitlement(SecTaskCreateFromSelf(0), string(name), 0);
}
bool solen_entitled(const char *name) { return ((bool (*)(void *, void *))objc_msgSend)(entitlement(name), sel_registerName("boolValue")); }
const char *solen_team(void) { return send(entitlement("com.apple.developer.team-identifier"), "UTF8String"); }
// A choice the interface saved, or null.
const char *solen_setting(const char *name) { return send(send1(send(objc_getClass("NSUserDefaults"), "standardUserDefaults"), "stringForKey:", string(name)), "UTF8String"); }
// iOS accepts the code only under the name of the app that runs, without the team in front ("TEAM.name").
static void *app_name(void) {
  const char *name = send(entitlement("application-identifier"), "UTF8String");
  while (name && *name && *name != '.') name++;
  return name && *name ? string(name + 1) : 0;
}
static void set(void *dictionary, const char *key, const void *value) {  // `key` names a constant of iOS.
  Ref *name = dlsym((void *)-2, key);
  if (name && value) ((void (*)(void *, void *, Ref, Ref))objc_msgSend)(dictionary, sel_registerName("setObject:forKey:"), value, *name);
}
// What the interface put into the Keychain (ui/Sources/FastMode.swift): "certificate" or "password".
static void *own(const char *part) {
  FUNCTION(int, SecItemCopyMatching, Ref, Ref *);
  void *query = send(objc_getClass("NSMutableDictionary"), "dictionary"); Ref found = 0;
  set(query, "kSecClass", CONSTANT(kSecClassGenericPassword)); set(query, "kSecAttrService", string("solen.fast-mode"));
  set(query, "kSecAttrAccount", string(part)); set(query, "kSecReturnData", CONSTANT(kCFBooleanTrue));
  int status = SecItemCopyMatching ? SecItemCopyMatching(query, &found) : -1;
  if (status) LOG("no %s in the Keychain: %d\n", part, status);
  return send((void *)found, "autorelease");
}
bool solen_probing;  // For tests: signs with LiveContainer's certificate although nobody chose it.
// A signer with the certificate that is chosen now, or null. The user may have switched fast mode off since the start.
static Ref make_signer(void) {
  const char *mode = solen_setting("SolenFastMode"); void *shared = objc_getClass("LCSharedUtils"), *data, *password;
  if (mode && *mode == 'o') {  // "own", see the interface
    void *text = own("password"); data = own("certificate");
    password = text ? ((void *(*)(void *, void *, void *, uint64_t))objc_msgSend)(send(send(objc_getClass("NSString"), "alloc"), "autorelease"), sel_registerName("initWithData:encoding:"), text, 4) : 0;
  } else if (!solen_probing && (!mode || *mode != 'l')) {  // "livecontainer"
    LOG("no certificate is chosen\n"); return 0;
  } else {
    if (!shared) { LOG("not inside LiveContainer\n"); return 0; }
    void *defaults = send(send1(send(objc_getClass("NSUserDefaults"), "alloc"), "initWithSuiteName:", send(shared, "appGroupID")), "autorelease");
    data = send1(defaults, "objectForKey:", string("LCCertificateData"));
    if (!data) data = send1(send(objc_getClass("NSUserDefaults"), "standardUserDefaults"), "objectForKey:", string("LCCertificateData"));
    password = send(shared, "certificatePassword");
  }
  LOG("certificate %s, password %s\n", data ? "found" : "missing", password ? "found" : "missing");
  if (!data) return 0;
  FUNCTION(int, SecPKCS12Import, Ref, Ref, Ref *);
  FUNCTION(int, SecCodeSignerCreate, Ref, uint32_t, Ref *);
  if (!SecPKCS12Import || !SecCodeSignerCreate) { LOG("no signing functions\n"); return 0; }
  Ref items = 0; int status = -1;
  for (int i = 0; i < 2 && status; i++) {
    void *options = send(objc_getClass("NSMutableDictionary"), "dictionary");
    set(options, "kSecImportExportPassphrase", i || !password ? string("") : password);
    set(options, "kSecImportToMemoryOnly", CONSTANT(kCFBooleanTrue));
    status = SecPKCS12Import(data, options, &items); send((void *)items, "autorelease");
  }
  void *identity = send1(send((void *)items, "firstObject"), "objectForKey:", status ? 0 : CONSTANT(kSecImportItemIdentity));
  if (!identity) { LOG("cannot open the certificate: %d\n", status); return 0; }
  void *name = app_name(); if (!name) { LOG("the app has no name\n"); return 0; }
  void *parameters = send(objc_getClass("NSMutableDictionary"), "dictionary");
  set(parameters, "kSecCodeSignerIdentity", identity); set(parameters, "kSecCodeSignerIdentifier", name);
  Ref signer = 0; status = SecCodeSignerCreate(parameters, 0, &signer);
  if (status) LOG("no signer: %d\n", status);
  return signer;
}

// A library with nothing but code, which starts at file offset PAGE.
static bool write_library(const char *path, const void *code, size_t size) {
  size_t text = PAGE + ((size + PAGE - 1) & ~(size_t)(PAGE - 1));
  uint32_t head[PAGE / 4]; for (int i = 0; i < PAGE / 4; i++) head[i] = 0;
  uint32_t *w = head; const uint32_t start[] = {0xfeedfacf, 0x100000c, 0, 6, 7, 0, 0x100085, 0}; memcpy(w, start, 32); w += 8;
#define SEGMENT64(name, address, length, offset, bytes, protection, sections) do { w[0] = 0x19; w[1] = 72 + 80 * (sections); memcpy(w + 2, name "\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0", 16); \
    uint64_t v[] = {address, length, offset, bytes}; memcpy(w + 6, v, 32); w[14] = w[15] = protection; w[16] = sections; w[17] = 0; w += 18; } while (0)
  SEGMENT64("__TEXT", 0, text, 0, text, 5, 1);
  memcpy(w, "__text\0\0\0\0\0\0\0\0\0\0__TEXT\0\0\0\0\0\0\0\0\0", 32); { uint64_t v[] = {PAGE, size}; memcpy(w + 8, v, 16); } w[12] = PAGE; w[13] = 14; w[16] = 0x80000400; w += 20;
  SEGMENT64("__LINKEDIT", text, PAGE, text, 16, 1, 0);
  const uint32_t rest[] = {0xd, 48, 24, 0, 0x10000, 0x10000, 0x6f732f40, 0x2e6e656c, 0x696c7964, 0x62, 0, 0,  // LC_ID_DYLIB "@/solen.dylib"
                           0x32, 24, 2, 26 << 16, 26 << 16, 0, 2, 24, (uint32_t)text, 0, (uint32_t)text, 16,   // LC_BUILD_VERSION, LC_SYMTAB
                           0xb, 80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,                      // LC_DYSYMTAB
                           0x1b, 24, 0x4c6f5365, 0x4e000000, (uint32_t)size, (uint32_t)clock_gettime_nsec_np(8)};  // LC_UUID
  memcpy(w, rest, sizeof rest); w += sizeof rest / 4; head[5] = (uint32_t)((w - head - 8) * 4);
  int fd = open(path, 0x601, 0700); if (fd < 0) return false;  // O_WRONLY | O_CREAT | O_TRUNC
  static const char zero[PAGE]; size_t pad = text - PAGE - size;
  bool ok = write(fd, head, PAGE) == PAGE && write(fd, code, size) == (long)size && write(fd, zero, pad) == (long)pad && write(fd, zero, 16) == 16;
  close(fd); return ok;
}
static bool sign(Ref signer, const char *path) {
  FUNCTION(int, SecStaticCodeCreateWithPathAndAttributes, Ref, uint32_t, Ref, Ref *);
  FUNCTION(int, SecCodeSignerAddSignatureWithErrors, Ref, Ref, uint32_t, Ref *);
  FUNCTION(void, CFRelease, Ref);
  Ref code = 0, error = 0;
  int status = SecStaticCodeCreateWithPathAndAttributes(send1(objc_getClass("NSURL"), "fileURLWithPath:", string(path)), 0, send(objc_getClass("NSDictionary"), "dictionary"), &code);
  if (!status) status = SecCodeSignerAddSignatureWithErrors(signer, code, 0, &error);
  if (status) LOG("not signed: %d %s\n", status, error ? (const char *)send(send((void *)error, "description"), "UTF8String") : "");
  if (code) CFRelease(code);
  return !status;
}
// Opens a signed library and hands its signature to iOS, so that its pages may be mapped as code. Returns the file or -1.
static int attach(const char *path, bool talk) {
  int fd = open(path, 0); if (fd < 0) return -1;
  uint32_t *head = mmap(0, PAGE, 1, 2, fd, 0), *c = head + 8, offset = 0, bytes = 0;
  if (head == (void *)-1) { close(fd); return -1; }
  for (uint32_t i = 0; i < head[4]; i++, c += c[1] / 4) if (c[0] == 0x1d) { offset = c[2]; bytes = c[3]; }
  munmap(head, PAGE);
  struct { long start; void *blob; size_t size, struct_size; char hash[20]; int type; } signature = {0, (void *)(uintptr_t)offset, bytes, 0, {0}, 0};
  int added = fcntl(fd, 97, &signature), why = added ? *__error() : 0;  // F_ADDFILESIGS_RETURN
  char message[512] = ""; struct { long start; size_t size; void *text; } check = {0, sizeof message, message};
  int valid = fcntl(fd, 98, &check);  // F_CHECK_LV: may this app load the file?
  if (talk || added || valid) LOG("signature %u bytes, added %d (%d), covers %ld, library check %d %s\n", bytes, added, why, signature.start, valid, message);
  if (added || valid) { close(fd); return -1; }
  return fd;
}

// The certificate is opened when code has to be signed and forgotten when none came for a while.
static uint64_t lock[8] = {0x32AAABA7};  // PTHREAD_MUTEX_INITIALIZER
static Ref signer; static uint64_t signer_used; static unsigned batches, code_pages; static uint64_t signing_ns;
void solen_forget_signer(uint64_t unused_ns) {
  pthread_mutex_lock(lock);
  if (signer && clock_gettime_nsec_np(8) - signer_used >= unused_ns) {
    objc_release((void *)signer); signer = 0;
    LOG("%u batches, %u pages so far, %llu ms; the certificate is closed\n", batches, code_pages, signing_ns / 1000000);
  }
  pthread_mutex_unlock(lock);
}
// iOS may have ended the app before a batch was mapped and its file deleted.
void solen_forget_code(void) {
  char path[1024]; snprintf(path, sizeof path, "%s/Library/Caches/solen-code", getenv("HOME"));
  ((bool (*)(void *, void *, void *, void *))objc_msgSend)(send(objc_getClass("NSFileManager"), "defaultManager"), sel_registerName("removeItemAtPath:error:"), string(path), 0);
}
// The only entry for the engine: puts `count` pages of code, one after another in `data`, to `places` as signed memory.
bool solen_sign_code(void *const *places, const void *data, size_t page_size, size_t count) {
  if (!count || page_size % PAGE || count > (1u << 30) / page_size) return false;
  void *pool = objc_autoreleasePoolPush(); pthread_mutex_lock(lock);
  const uint64_t start = clock_gettime_nsec_np(8); static unsigned number; int fd = -1;
  if (!signer) signer = make_signer();
  if (signer) {
    char path[1024]; snprintf(path, sizeof path, "%s/Library/Caches/solen-code", getenv("HOME")); mkdir(path, 0700);
    snprintf(path, sizeof path, "%s/Library/Caches/solen-code/%u.dylib", getenv("HOME"), number++ & 7);
    unlink(path);
    if (!write_library(path, data, page_size * count)) LOG("cannot write the code: %d\n", *__error());
    else if (sign(signer, path)) fd = attach(path, batches == 0);
    unlink(path);  // The mapped pages keep the content alive.
  }
  bool ok = fd >= 0;
  for (size_t i = 0, run; ok && i < count; i += run) {  // Neighbours together.
    for (run = 1; i + run < count && (char *)places[i + run] == (char *)places[i] + run * page_size; run++) {}
    ok = mmap(places[i], run * page_size, 5, 0x12, fd, (long)(PAGE + i * page_size)) == places[i];  // PROT_READ | PROT_EXEC, MAP_PRIVATE | MAP_FIXED
    if (!ok) LOG("cannot map code: %d\n", *__error());
  }
  if (fd >= 0) close(fd);
  signer_used = clock_gettime_nsec_np(8); batches++; code_pages += (unsigned)count; signing_ns += signer_used - start;
  if (batches <= 5 || !ok) LOG("batch %u: %zu pages in %llu us, %s\n", batches, count, (signer_used - start) / 1000, ok ? "mapped" : "FAILED");
  pthread_mutex_unlock(lock); objc_autoreleasePoolPop(pool);
  return ok;
}
// Signs and runs a function that returns 42, before the engine relies on it. iOS ends the app if it runs code that it does not
// accept, so a file remembers that a trial (or the engine's first seconds) did not end well: see launcher.c.
bool solen_signing_works(void) {
  void *place = mmap(0, PAGE, 3, 0x1002, -1, 0); static uint32_t code[PAGE / 4];
  if (place == (void *)-1) return false;
  code[0] = 0x52800540; code[1] = 0xd65f03c0;  // mov w0, 42; ret
  bool ok = solen_sign_code(&place, code, PAGE, 1) && ((int (*)(void))place)() == 42;
  munmap(place, PAGE);
  return ok;
}
