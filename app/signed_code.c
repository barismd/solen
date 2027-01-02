// iOS never lets anything else be mapped where signed code was mapped once, not even after munmap(), so every place is used once.
// Runs machine code that Solen makes on the device, without JIT: the code becomes a library file, is signed with the user's own
// certificate and is mapped from that file, as iOS does with every library. The user chooses the certificate in the interface:
// the one LiveContainer signs apps with, which is read where LiveContainer keeps it, or an own one, which is in the Keychain.
// It is only read when code has to be signed, stays in memory and never leaves the device.
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "common.h"
#include "signed_code.h"
typedef const void *Ref;
int dprintf(int, const char *, ...); int snprintf(char *, size_t, const char *, ...); char *getenv(const char *); int setenv(const char *, const char *, int); void *memcpy(void *, const void *, size_t); void *memset(void *, int, size_t); int memcmp(const void *, const void *, size_t); long read(int, void *, size_t); long lseek(int, long, int);
int open(const char *, int, ...); int close(int); int mkdir(const char *, int); int unlink(const char *); int usleep(unsigned); long write(int, const void *, size_t); long pwrite(int, const void *, size_t, long); int fsync(int); int fcntl(int, int, ...);
void *mmap(void *, size_t, int, int, int, long); int munmap(void *, size_t); int *__error(void); uint64_t clock_gettime_nsec_np(int); void *malloc(size_t); void free(void *);
int getpid(void); int dup(int); size_t strlen(const char *);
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
  // Direct packages have no team prefix to remove.
  if (solen_entitled("com.apple.private.security.no-sandbox")) return name ? string(name) : 0;
  // A profile for all names leaves "TEAM.*" here. The app then runs under the one in its signature.
  if (name && *name && name[strlen(name) - 1] == '*') {
    FUNCTION(Ref, SecTaskCreateFromSelf, Ref);
    FUNCTION(Ref, SecTaskCopySigningIdentifier, Ref, Ref *);
    return SecTaskCopySigningIdentifier ? (void *)SecTaskCopySigningIdentifier(SecTaskCreateFromSelf(0), 0) : 0;
  }
  while (name && *name && *name != '.') name++;
  return name && *name ? string(name + 1) : 0;
}
// Asked for at the start, and then for each helper: what Security.framework hands out for an answer is never let go of above.
const char *solen_app_name(void) {
  static char kept[256];
  if (!*kept) { const char *name = send(app_name(), "UTF8String"); if (name) snprintf(kept, sizeof kept, "%s", name); }
  return *kept ? kept : 0;
}
// The app signs under the name of its helpers, if they have another one.
static char helper_name[256];
// Set in a helper.
static AskApp ask; static int ask_way;
static void (*stopped)(void) = solen_signing_stopped;
void solen_ask_app(AskApp asks, int way, void (*tell)(void)) { ask = asks; ask_way = way; stopped = tell; }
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
// A signer with the certificate that is chosen now, or null. The user may have switched fast mode off since the start.
static Ref make_signer(Ref *key) {
  const char *mode = solen_setting("SolenFastMode"); void *shared = objc_getClass("LCSharedUtils"), *data, *password;
  if (mode && *mode == 'o') {  // "own", see the interface
    void *text = own("password"); data = own("certificate");
    password = text ? ((void *(*)(void *, void *, void *, uint64_t))objc_msgSend)(send(send(objc_getClass("NSString"), "alloc"), "autorelease"), sel_registerName("initWithData:encoding:"), text, 4) : 0;
  } else if (!mode || *mode != 'l') {  // "livecontainer"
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
  void *name = *helper_name ? string(helper_name) : app_name(); if (!name) { LOG("the app has no name\n"); return 0; }
  void *parameters = send(objc_getClass("NSMutableDictionary"), "dictionary");
  set(parameters, "kSecCodeSignerIdentity", identity); set(parameters, "kSecCodeSignerIdentifier", name);
  Ref signer = 0; status = SecCodeSignerCreate(parameters, 0, &signer);
  if (status) LOG("no signer: %d\n", status);
  FUNCTION(int, SecIdentityCopyPrivateKey, Ref, Ref *);
  if (signer && SecIdentityCopyPrivateKey) SecIdentityCopyPrivateKey(identity, key);
  return signer;
}

// A library with nothing but code, which starts at offset PAGE. A signature may follow at `library_size(size)`.
static size_t library_size(size_t size) { return PAGE + ((size + PAGE - 1) & ~(size_t)(PAGE - 1)) + 16; }
static void make_library(uint8_t *to, const void *code, size_t size, size_t signature) {
  const size_t text = library_size(size) - 16;
  uint32_t *head = (uint32_t *)to, *w = head; memset(to, 0, PAGE);
  const uint32_t start[] = {0xfeedfacf, 0x100000c, 0, 6, signature ? 8 : 7, 0, 0x100085, 0}; memcpy(w, start, 32); w += 8;
#define SEGMENT64(name, address, length, offset, bytes, protection, sections) do { w[0] = 0x19; w[1] = 72 + 80 * (sections); memcpy(w + 2, name "\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0", 16); \
    uint64_t v[] = {address, length, offset, bytes}; memcpy(w + 6, v, 32); w[14] = w[15] = protection; w[16] = sections; w[17] = 0; w += 18; } while (0)
  SEGMENT64("__TEXT", 0, text, 0, text, 5, 1);
  memcpy(w, "__text\0\0\0\0\0\0\0\0\0\0__TEXT\0\0\0\0\0\0\0\0\0", 32); { uint64_t v[] = {PAGE, size}; memcpy(w + 8, v, 16); } w[12] = PAGE; w[13] = 14; w[16] = 0x80000400; w += 20;
  SEGMENT64("__LINKEDIT", text, (16 + signature + PAGE - 1) & ~(size_t)(PAGE - 1), text, 16 + signature, 1, 0);
  static uint32_t made;
  const uint32_t rest[] = {0xd, 48, 24, 0, 0x10000, 0x10000, 0x6f732f40, 0x2e6e656c, 0x696c7964, 0x62, 0, 0,  // LC_ID_DYLIB "@/solen.dylib"
                           0x32, 24, 2, 16 << 16, 26 << 16, 0, 2, 24, (uint32_t)text, 0, (uint32_t)text, 16,   // LC_BUILD_VERSION (minimum iOS 16, SDK 26), LC_SYMTAB
                           0xb, 80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,                      // LC_DYSYMTAB
                           0x1b, 24, 0x4c6f5365, __atomic_add_fetch(&made, 1, 0), (uint32_t)size, (uint32_t)clock_gettime_nsec_np(8)};  // LC_UUID
  memcpy(w, rest, sizeof rest); w += sizeof rest / 4;
  if (signature) { const uint32_t c[] = {0x1d, 16, (uint32_t)text + 16, (uint32_t)signature}; memcpy(w, c, 16); w += 4; }  // LC_CODE_SIGNATURE
  head[5] = (uint32_t)((w - head - 8) * 4);
  memcpy(to + PAGE, code, size); memset(to + PAGE + size, 0, text + 16 - PAGE - size);
}
static bool write_file(const char *path, const uint8_t *data, size_t size) {
  int fd = open(path, 0x601, 0700); if (fd < 0) return false;  // O_WRONLY | O_CREAT | O_TRUNC
  bool ok = true;
  for (long n; ok && size; data += n, size -= (size_t)n) ok = (n = write(fd, data, size)) > 0;
  close(fd); return ok;
}
static uint8_t *read_file(const char *path, size_t *size) {
  int fd = open(path, 0); long n = fd < 0 ? 0 : lseek(fd, 0, 2); uint8_t *data = n > 0 ? malloc((size_t)n) : 0;
  if (data) { lseek(fd, 0, 0); if (read(fd, data, (size_t)n) != n) { free(data); data = 0; } }
  if (fd >= 0) close(fd);
  *size = (size_t)n; return data;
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
// Hands the signature of the library at `base` in the file to iOS, so that its pages may be mapped as code.
static bool accept(int fd, long base, bool talk) {
  const uint64_t start = clock_gettime_nsec_np(8);
  uint32_t *head = mmap(0, PAGE, 1, 2, fd, base), *c = head + 8, offset = 0, bytes = 0; if (head == (void *)-1) return false;
  for (uint32_t i = 0; i < head[4]; i++, c += c[1] / 4) if (c[0] == 0x1d) { offset = c[2]; bytes = c[3]; }
  munmap(head, PAGE);
  struct { long start; void *blob; size_t size, struct_size; char hash[20]; int type; } signature = {base, (void *)(uintptr_t)offset, bytes, 0, {0}, 0};
  int added = fcntl(fd, 97, &signature), why = added ? *__error() : 0;  // F_ADDFILESIGS_RETURN
  char message[512] = ""; struct { long start; size_t size; void *text; } check = {base, sizeof message, message};
  const uint64_t added_at = clock_gettime_nsec_np(8);  // About 5 ms later: here iOS checks the certificates and the signature.
  int valid = fcntl(fd, 98, &check);  // F_CHECK_LV: may this app load the file?
  if (talk || added || valid) LOG("signature %u bytes, added %d (%d), covers %ld, library check %d %s, %llu us\n", bytes, added, why, signature.start, valid, message, (added_at - start) / 1000);
  return !added && !valid;
}
// Code has to be on the disk before it runs. iOS writes a file some time after write(), and up to A14 and M1 its kernel lets no device
// read a page that runs as signed code: it panics, and the iPad or iPhone starts anew.
static int attach(const char *path, bool talk) {  // Returns the file or -1.
  int fd = open(path, 0); if (fd < 0 || (!fsync(fd) && accept(fd, 0, talk))) return fd;
  close(fd); return -1;
}

// Every mapping keeps its file, and iOS ends other apps when the system has too many. So one file takes many libraries, as a file for
// several processors does. The space on the disk is free again when no code of the file is mapped any more.
enum { STORE = 1 << 24 };
typedef struct { int fd, reader, users; long used; char path[1024]; } Store;
static uint64_t store_lock[8] = {0x32AAABA7};  // PTHREAD_MUTEX_INITIALIZER
static Store *store;
static void leave(Store *s) {  // Called with the lock.
  if (--s->users) return;
  close(s->fd); close(s->reader); unlink(s->path); free(s);
}
static void leave_store(Store *s) { pthread_mutex_lock(store_lock); leave(s); pthread_mutex_unlock(store_lock); }
static Store *enter_store(size_t size, long *base) {
  size = (size + PAGE - 1) & ~(size_t)(PAGE - 1);
  pthread_mutex_lock(store_lock);
  if (store && store->used + (long)size > STORE) { leave(store); store = 0; }
  if (!store && (store = malloc(sizeof *store))) {
    static unsigned number; store->users = 1; store->used = 0;
    snprintf(store->path, sizeof store->path, "%s/Library/Caches/solen-code/%d-store-%u.dylib", solen_code_home(), getpid(), number++); unlink(store->path);
    store->fd = open(store->path, 0x602, 0700); store->reader = open(store->path, 0);  // O_RDWR | O_CREAT | O_TRUNC
    if (store->fd < 0 || store->reader < 0) { leave(store); store = 0; }
  }
  Store *s = store; if (s) { s->users++; *base = s->used; s->used += (long)size; }
  pthread_mutex_unlock(store_lock); return s;
}

// iOS takes milliseconds to sign a file. Its first signature serves as a pattern for the following ones: in it only the hashes of the
// code and what is computed from them change. The certificates, the name of the app and so on stay as iOS wrote them.
typedef struct { const uint8_t *data; size_t size; } Part;
typedef struct {
  uint8_t *file, *signature; size_t file_size;  // `signature` points into `file`.
  Part directory, others[8], message; uint32_t kinds[8]; int count;  // Blobs of the signature; `message` holds certificates and signature.
  Part attributes, signed_hash;  // Parts of `message`: what the key signs, and the result.
  Ref key;
} Pattern;
static uint32_t big(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }
static uint8_t *put(uint8_t *p, uint32_t v) { p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16); p[2] = (uint8_t)(v >> 8); p[3] = (uint8_t)v; return p + 4; }
static void put64(uint8_t *p, uint64_t v) { put(put(p, (uint32_t)(v >> 32)), (uint32_t)v); }
static void sha256(const void *data, size_t size, uint8_t out[32]) { static unsigned char *(*hash)(const void *, uint32_t, unsigned char *); if (!hash) hash = (unsigned char *(*)(const void *, uint32_t, unsigned char *))dlsym((void *)-2, "CC_SHA256"); hash(data, (uint32_t)size, out); }
// The element of a DER or BER sequence at `*at`, which moves behind it. Its content without the tag, or with it if `whole`.
static bool element(Part in, size_t *at, int tag, bool whole, Part *out) {
  size_t i = *at; if (i + 2 > in.size || (tag >= 0 && in.data[i] != tag)) return false;
  size_t start = i, n = in.data[i + 1]; i += 2;
  if (n == 0x80) {  // Apple does not write how long the outer ones are. They end with two zeros.
    Part skip; size_t end = i;
    while (end + 2 <= in.size && (in.data[end] || in.data[end + 1])) if (!element(in, &end, -1, false, &skip)) return false;
    if (end + 2 > in.size) return false;
    *out = whole ? (Part){in.data + start, end + 2 - start} : (Part){in.data + i, end - i}; *at = end + 2;
    return true;
  }
  if (n > 0x84) return false;
  if (n > 0x80) { int bytes = (int)n & 7; for (n = 0; bytes--; i++) { if (i >= in.size) return false; n = n << 8 | in.data[i]; } }
  if (n > in.size - i) return false;
  *out = whole ? (Part){in.data + start, i + n - start} : (Part){in.data + i, n}; *at = i + n;
  return true;
}
static bool open_message(Pattern *p) {
  Part a, b, c, skip; size_t i = 0, k = 0;
  if (!element(p->message, &i, 0x30, false, &a) || !element(a, &k, 6, false, &skip) || !element(a, &k, 0xa0, false, &b)) return false;
  i = 0; if (!element(b, &i, 0x30, false, &a)) return false;  // SignedData
  for (i = 0; element(a, &i, -1, false, &b);) c = b;  // Its last element are the signers.
  if (i != a.size) return false;
  i = k = 0; if (!element(c, &i, 0x30, false, &a) || i != c.size) return false;  // One signer.
  return element(a, &k, 2, false, &skip) && element(a, &k, -1, false, &skip) && element(a, &k, 0x30, false, &skip) && element(a, &k, 0xa0, true, &p->attributes) &&
         element(a, &k, 0x30, false, &skip) && element(a, &k, 4, false, &p->signed_hash) && p->signed_hash.size <= 512;
}
static bool sign_attributes(Ref key, uint8_t *attributes, size_t size, uint8_t *out, size_t out_size) {
  FUNCTION(void *, SecKeyCreateSignature, Ref, Ref, Ref, Ref *);
  uint8_t tag = attributes[0]; attributes[0] = 0x31;  // As a set, that is how the standard wants it to be signed.
  void *data = ((void *(*)(void *, void *, const void *, size_t))objc_msgSend)(objc_getClass("NSData"), sel_registerName("dataWithBytes:length:"), attributes, size); attributes[0] = tag;
  void *result = SecKeyCreateSignature ? SecKeyCreateSignature(key, CONSTANT(kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256), data, 0) : 0;
  bool ok = result && (size_t)send(result, "length") == out_size;
  if (ok) memcpy(out, send(result, "bytes"), out_size);
  if (result) objc_release(result);
  return ok;
}
static void base64(const uint8_t *in, char out[28]) {  // The first 20 bytes of a hash, which name the code.
  const char *digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  for (int i = 0; i < 20; i += 3, out += 4) {
    uint32_t v = (uint32_t)in[i] << 16 | (uint32_t)in[i + 1] << 8 | (i + 2 < 20 ? in[i + 2] : 0);
    out[0] = digits[v >> 18]; out[1] = digits[v >> 12 & 63]; out[2] = digits[v >> 6 & 63]; out[3] = i + 2 < 20 ? digits[v & 63] : '=';
  }
}
static int replace(uint8_t *in, size_t size, const void *old, const void *new, size_t n) {
  int found = 0;
  for (size_t i = 0; i + n <= size; i++) if (!memcmp(in + i, old, n)) { memcpy(in + i, new, n); i += n - 1; found++; }
  return found;
}
static void forget_pattern(Pattern *p) { if (p->key) objc_release((void *)p->key); if (p->file) free(p->file); memset(p, 0, sizeof *p); }
// Reads the signature that iOS put into `path`. False if anything is not as expected; then iOS goes on signing.
static bool learn(Pattern *p, const char *path, Ref key) {
  int fd = open(path, 0); long size = fd < 0 ? 0 : lseek(fd, 0, 2);
  if (size > 0 && size < 1 << 26 && (p->file = malloc((size_t)size))) { lseek(fd, 0, 0); p->file_size = (size_t)size; if (read(fd, p->file, (size_t)size) != size) size = 0; }
  if (fd >= 0) close(fd);
  if (size <= PAGE || !p->file || !key) return false;
  uint32_t *head = (uint32_t *)p->file, *c = head + 8, offset = 0;
  for (uint32_t i = 0; i < head[4]; i++, c += c[1] / 4) if (c[0] == 0x1d) offset = c[2];
  if (!offset || offset + 12 > (size_t)size) return false;
  const uint8_t *s = p->signature = p->file + offset; const size_t room = (size_t)size - offset, n = big(s + 8);
  if (big(s) != 0xfade0cc0 || n > 8) return false;
  for (size_t i = 0; i < n; i++) {
    const uint32_t kind = big(s + 12 + 8 * i), at = big(s + 16 + 8 * i); if (at + 8 > room || big(s + at + 4) > room - at) return false;
    const Part part = {s + at, big(s + at + 4)};
    if (kind == 0) p->directory = part; else if (kind == 0x10000) p->message = (Part){part.data + 8, part.size - 8}; else if (kind >= 0x1000 && kind < 0x1010) { LOG("a second list of hashes\n"); return false; }
    p->kinds[i] = kind; p->others[i] = part;
  }
  p->count = (int)n;
  const uint8_t *d = p->directory.data;
  if (!d || !p->message.data || d[36] != 32 || d[37] != 2 || big(d + 8) < 0x20400 || big(d + 8) >= 0x20500 || big(d + 44) || !open_message(p)) {
    const uint8_t *m = p->message.data; const bool some = m && p->message.size > 24;
    LOG("another kind of signature: version %x, hash %d, message %d bytes %02x%02x %02x %02x%02x\n", d ? big(d + 8) : 0, d ? d[37] : 0, (int)p->message.size, some ? m[0] : 0, some ? m[1] : 0, some ? m[2] : 0, some ? m[13] : 0, some ? m[14] : 0);
    return false;
  }
  // The same key has to give the same signature for the same text.
  uint8_t again[512], text[4096], hash[32]; if (p->attributes.size > sizeof text) return false;
  memcpy(text, p->attributes.data, p->attributes.size); sha256(d, p->directory.size, hash);
  if (replace(text, p->attributes.size, hash, hash, 32) < 1) { LOG("the hash is not in the message\n"); return false; }
  if (!sign_attributes(key, text, p->attributes.size, again, p->signed_hash.size) || memcmp(again, p->signed_hash.data, p->signed_hash.size)) { LOG("the key signs in another way\n"); return false; }
  FUNCTION(Ref, CFRetain, Ref); p->key = CFRetain(key);
  return true;
}
// How long the signature of `slots` pages is. The hashes are made of pages of the size iOS chose for the pattern.
static size_t pattern_size(const Pattern *p, size_t slots) {
  size_t size = 12 + 8 * (size_t)p->count;
  for (int i = 0; i < p->count; i++) size += p->kinds[i] ? p->others[i].size + 3 : big(p->directory.data + 16) + 32 * slots + 3;
  return (size + 64 + 15) & ~(size_t)15;
}
static uint8_t *sign_like(const Pattern *p, const void *code, size_t size, size_t *total) {
  const uint8_t *old = p->directory.data; const unsigned shift = old[39]; const size_t limit = library_size(size), slots = (limit + (1u << shift) - 1) >> shift, room = pattern_size(p, slots);
  uint8_t *file = malloc(limit + room), *s = file + limit, *at, *message = 0, *directory = 0, before[32], after[32]; char name[28], new_name[28];
  if (!file) return 0;
  make_library(file, code, size, room); memset(s, 0, room); at = s + 12 + 8 * p->count;
  for (int i = 0; i < p->count; i++) {
    put(put(s + 12 + 8 * i, p->kinds[i]), (uint32_t)(at - s));
    if (p->kinds[i]) { memcpy(at, p->others[i].data, p->others[i].size); if (p->kinds[i] == 0x10000) message = at + 8; at += p->others[i].size; }
    else {
      const uint32_t hashes = big(old + 16); directory = at; memcpy(at, old, hashes);
      put(at + 4, hashes + 32 * (uint32_t)slots); put(at + 28, (uint32_t)slots); put(at + 32, (uint32_t)limit); put64(at + 72, limit - 16);  // Length, slots, end of the file, end of the code.
      for (size_t k = 0; k < slots; k++) { size_t from = k << shift, n = limit - from; sha256(file + from, n >> shift ? 1u << shift : n, at + hashes + 32 * k); }
      at += hashes + 32 * slots;
    }
    at = s + ((size_t)(at - s + 3) & ~(size_t)3);
  }
  put(put(put(s, 0xfade0cc0), (uint32_t)(at - s)), (uint32_t)p->count);
  sha256(old, p->directory.size, before); sha256(directory, big(directory + 4), after); base64(before, name); base64(after, new_name);
  uint8_t *text = message + (p->attributes.data - p->message.data);
  replace(text, p->attributes.size, before, after, 32); replace(text, p->attributes.size, name, new_name, 28);
  if (!sign_attributes(p->key, text, p->attributes.size, message + (p->signed_hash.data - p->message.data), p->signed_hash.size)) { free(file); return 0; }
  *total = limit + room; return file;
}

// The certificate is opened when code has to be signed and forgotten when none came for a while. Several threads may sign at once.
static uint64_t lock[8] = {0x32AAABA7};  // PTHREAD_MUTEX_INITIALIZER
static Ref signer; static Pattern pattern; static bool no_pattern, forget_soon; static int users;
static uint64_t signer_used, signing_ns; static unsigned batches, code_pages;
static void forget(void) {
  if (!signer) return;
  objc_release((void *)signer); signer = 0; forget_pattern(&pattern); forget_soon = false;
  LOG("%u batches, %u pages so far, %llu ms; the certificate is closed\n", batches, code_pages, signing_ns / 1000000);
}
void solen_sign_as(const char *name) {
  pthread_mutex_lock(lock); snprintf(helper_name, sizeof helper_name, "%s", name); if (users) forget_soon = true; else forget(); pthread_mutex_unlock(lock);
}
void solen_forget_signer(uint64_t unused_ns) {
  pthread_mutex_lock(lock);
  if (clock_gettime_nsec_np(8) - signer_used >= unused_ns) { if (users) forget_soon = true; else forget(); }
  pthread_mutex_unlock(lock);
}
// iOS may have ended the app before a batch was mapped and its file deleted.
void solen_forget_library(const char *path) {
  ((bool (*)(void *, void *, void *, void *))objc_msgSend)(send(objc_getClass("NSFileManager"), "defaultManager"), sel_registerName("removeItemAtPath:error:"), string(path), 0);
}
void solen_forget_code(void) {
  char path[1024]; snprintf(path, sizeof path, "%s/Library/Caches/solen-code", solen_code_home()); solen_forget_library(path);
}
// Signs with iOS's own functions, which also gives the pattern. Called with the lock.
static bool sign_first(const char *path, const void *code, size_t size) {
  Ref key = 0; if (!signer) signer = make_signer(&key);
  uint8_t *file = signer ? malloc(library_size(size)) : 0; if (!file) return false;
  make_library(file, code, size, 0);
  bool ok = write_file(path, file, library_size(size)) && sign(signer, path); free(file);
  if (ok && !pattern.key && !no_pattern && key && !learn(&pattern, path, key)) { LOG("iOS signs every batch\n"); forget_pattern(&pattern); no_pattern = true; }
  if (key) objc_release((void *)key);
  return ok;
}
static bool put_into_store(const uint8_t *file, size_t total, Store **into, long *base) {
  Store *s = *into = enter_store(total, base); bool ok = s != 0;
  // See attach(). One after another: fsync() also sends what another thread has just written, which could run before it has arrived.
  static uint64_t disk_lock[8] = {0x32AAABA7};  // PTHREAD_MUTEX_INITIALIZER
  pthread_mutex_lock(disk_lock);
  for (size_t at = 0, n; ok && at < total; at += n) { long some = pwrite(s->fd, file + at, total - at, *base + (long)at); ok = some > 0; n = (size_t)some; }
  ok = ok && !fsync(s->fd);
  pthread_mutex_unlock(disk_lock);
  return ok;
}
// Like make_signed(), in a helper.
static int make_signed_by_app(const char *path, const void *code, size_t size, bool talk, Store **into, long *base) {
  int fd = -1;
  for (int again = 0; again < 2 && fd < 0; again++) {  // The second time iOS itself signs.
    Signed it = {0, 0};
    if (!ask(code, size, again, ask_way, &it)) return -1;
    const bool ok = into ? put_into_store(it.file, it.size, into, base) : write_file(path, it.file, it.size); free(it.file);
    if (ok) fd = !into ? attach(path, talk) : accept((*into)->reader, *base, talk) ? (*into)->reader : -1; else again = 1;  // The disk may be full.
    if (fd < 0 && into && *into) { leave_store(*into); *into = 0; *base = 0; }
  }
  return fd;
}
// Writes `code` as a signed library and has iOS accept it: at `*base` in a store that is returned in `into`, or without `into` as the
// file `path`. Returns the file or -1.
static int make_signed(const char *path, const void *code, size_t size, bool talk, bool *fast, uint64_t times[2], Store **into, long *base) {
  int fd = -1; bool ok = false; *base = 0; if (into) *into = 0;
  if (ask) { *fast = true; fd = make_signed_by_app(path, code, size, talk, into, base); times[0] = times[1] = clock_gettime_nsec_np(8); return fd; }
  unlink(path);
  pthread_mutex_lock(lock); *fast = pattern.key && !no_pattern; if (*fast) users++; else ok = sign_first(path, code, size); pthread_mutex_unlock(lock);
  times[0] = clock_gettime_nsec_np(8);
  if (*fast) {
    size_t total = 0; uint8_t *file = sign_like(&pattern, code, size, &total); times[0] = clock_gettime_nsec_np(8);
    if (file && into) ok = put_into_store(file, total, into, base);
    else ok = file && write_file(path, file, total);
    if (file) free(file);
    pthread_mutex_lock(lock); users--; if (forget_soon && !users) forget(); pthread_mutex_unlock(lock);
  }
  times[1] = clock_gettime_nsec_np(8);
  if (!ok) LOG("cannot write or sign the code: %d\n", *__error());
  else if (into && *into) fd = accept((*into)->reader, *base, talk) ? (*into)->reader : -1;
  else fd = attach(path, talk);
  if (fd < 0 && into && *into) { leave_store(*into); *into = 0; *base = 0; }
  if (*fast && ok && fd < 0) {  // Once more, signed by iOS itself. From here on it signs everything.
    pthread_mutex_lock(lock); no_pattern = true; if (!users) forget_pattern(&pattern); unlink(path);
    *fast = false; ok = sign_first(path, code, size); pthread_mutex_unlock(lock);
    if (ok) fd = attach(path, true);
  }
  pthread_mutex_lock(lock); signer_used = clock_gettime_nsec_np(8); pthread_mutex_unlock(lock);
  return fd;
}
// Takes the place of make_signed() for a helper, which maps the code itself.
bool solen_sign_for_helper(const void *code, size_t size, bool again, int way, Signed *answer) {
  void *pool = objc_autoreleasePoolPush(); static unsigned number; const uint64_t start = clock_gettime_nsec_np(8);
  char path[1024]; snprintf(path, sizeof path, "%s/Library/Caches/solen-code", solen_code_home()); mkdir(path, 0700);
  snprintf(path, sizeof path, "%s/Library/Caches/solen-code/helper-%u.dylib", solen_code_home(), __atomic_fetch_add(&number, 1, 0) & 63);
  bool ok = false; *answer = (Signed){0, 0};
  pthread_mutex_lock(lock); if (again) { no_pattern = true; if (!users) forget_pattern(&pattern); }
  const bool fast = pattern.key && !no_pattern; if (fast) users++; else { unlink(path); ok = sign_first(path, code, size); }
  pthread_mutex_unlock(lock);
  if (fast) answer->file = sign_like(&pattern, code, size, &answer->size); else if (ok) answer->file = read_file(path, &answer->size);
  pthread_mutex_lock(lock); if (fast) users--; if (forget_soon && !users) forget(); signer_used = clock_gettime_nsec_np(8); pthread_mutex_unlock(lock);
  ok = answer->file != 0;
  unlink(path);
  pthread_mutex_lock(lock); batches++; code_pages += (unsigned)(size / PAGE); signing_ns += clock_gettime_nsec_np(8) - start; pthread_mutex_unlock(lock);
  objc_autoreleasePoolPop(pool); return ok;
}
// The engine asks no more. The interface tells the user.
void solen_signing_stopped(void) {
  setenv("SOLEN_FAST_MODE", "stopped", 1);
  void *center = send(objc_getClass("NSNotificationCenter"), "defaultCenter");
  ((void (*)(void *, void *, void *, void *))objc_msgSend)(center, sel_registerName("postNotificationName:object:"), string("SolenFastModeStopped"), 0);
}
static bool sign_code(void *const *places, const void *data, size_t page_size, size_t count, bool last) {
  void *pool = objc_autoreleasePoolPush(); static unsigned number;
  const uint64_t start = clock_gettime_nsec_np(8); uint64_t t[3]; const size_t size = page_size * count;
  char path[1024]; snprintf(path, sizeof path, "%s/Library/Caches/solen-code", solen_code_home()); mkdir(path, 0700);
  snprintf(path, sizeof path, "%s/Library/Caches/solen-code/%d-%u.dylib", solen_code_home(), getpid(), __atomic_fetch_add(&number, 1, 0) & 63);
  bool fast; Store *own; long base; const int fd = make_signed(path, data, size, batches < 3, &fast, t, &own, &base);
  if (!own) unlink(path);  // The mapped pages keep the content alive.
  t[2] = clock_gettime_nsec_np(8); bool ok = fd >= 0;
  for (size_t i = 0, run; ok && i < count; i += run) {  // Neighbours together.
    for (run = 1; i + run < count && (char *)places[i + run] == (char *)places[i] + run * page_size; run++) {}
    ok = mmap(places[i], run * page_size, 5, 0x12, fd, base + (long)(PAGE + i * page_size)) == places[i];  // PROT_READ | PROT_EXEC, MAP_PRIVATE | MAP_FIXED
    if (!ok) LOG("cannot map code: %d\n", *__error());
  }
  if (own) leave_store(own); else if (fd >= 0) close(fd);
  const uint64_t end = clock_gettime_nsec_np(8);
  pthread_mutex_lock(lock); batches++; code_pages += (unsigned)count; signing_ns += end - start; const unsigned batch = batches; pthread_mutex_unlock(lock);
  if (batch <= 8 || batch % 100 == 0 || !ok) LOG("batch %u: %zu pages in %llu us (%s: signed after %llu, written %llu, accepted %llu), %s\n", batch, count, (end - start) / 1000, fast ? "pattern" : "iOS", fast ? (t[0] - start) / 1000 : 0, (t[1] - start) / 1000, (t[2] - start) / 1000, ok ? "mapped" : "FAILED");
  if (!ok && last) stopped();
  objc_autoreleasePoolPop(pool);
  return ok;
}
// Where the installation allows it, replace the reserved pages directly. Never leave writable code executable.
int posix_spawn(int *, const char *, const void *, const void *, char *const[], char *const[]);
int waitpid(int, int *, int); int kill(int, int); void _exit(int) __attribute__((noreturn));
int ptrace(int, int, char *, int); int csops(int, unsigned, void *, size_t);
int mprotect(void *, size_t, int); void sys_icache_invalidate(void *, size_t);
int _NSGetExecutablePath(char *, uint32_t *); char ***_NSGetEnviron(void);
static bool direct;
static bool put_code(void *const *places, const uint8_t *data, size_t page_size, size_t count) {
  for (size_t i = 0, run; i < count; i += run) {
    for (run = 1; i + run < count && (char *)places[i + run] == (char *)places[i] + run * page_size; run++) {}
    const size_t size = run * page_size;
    if (mmap(places[i], size, 3, 0x1012, -1, 0) != places[i]) return false;  // RW, anonymous, private, fixed.
    memcpy(places[i], data + i * page_size, size);
    sys_icache_invalidate(places[i], size);
    if (mprotect(places[i], size, 5)) return false;  // RX
  }
  return true;
}
// Try only our test function in a child, since iOS can terminate the process on execution.
void solen_try_code(void) {
  if (!solen_entitled("com.apple.private.security.no-sandbox")) _exit(1);
  ptrace(0, 0, 0, 0);  // PT_TRACE_ME: ask to be traced by our parent for this trial.
  direct = true;
  _exit(solen_signing_works() ? 42 : 1);
}
static int wait_for_trial(int pid, int *status, int options) {
  int result;
  do result = waitpid(pid, status, options); while (result < 0 && *__error() == 4);  // EINTR
  return result;
}
bool solen_run_directly(void) {
  char path[1024]; uint32_t size = sizeof path; int pid, status = 0;
  if (_NSGetExecutablePath(path, &size)) return false;
  char *const args[] = {path, "--solen-try-code", 0};
  const uint64_t start = clock_gettime_nsec_np(8);
  const int error = posix_spawn(&pid, path, 0, 0, args, *_NSGetEnviron());
  if (!error && wait_for_trial(pid, &status, 2) == pid) {  // WUNTRACED
    if ((status & 0x7f) == 0x7f) {  // A signal can stop a traced child instead of ending it.
      kill(pid, 9); wait_for_trial(pid, &status, 0);
    } else direct = status == (42 << 8);
  }
  unsigned flags = 0;
  csops(getpid(), 0, &flags, sizeof flags);  // CS_OPS_STATUS describes the parent, not the trial.
  LOG("direct code: spawn %d, trial %#x, flags %#x, %llu ms\n", error, status, flags, (clock_gettime_nsec_np(8) - start) / 1000000);
  return direct;
}
// The only entry for the engine.
// The engine takes "no" for good, but a full disk or a busy system may pass.
bool solen_sign_code(void *const *places, const void *data, size_t page_size, size_t count) {
  if (!count || !page_size || page_size % PAGE || count > (1u << 30) / page_size) return false;
  if (direct) {
    if (put_code(places, data, page_size, count)) return true;
    stopped(); return false;
  }
  for (int tries = 0; tries < 3; tries++) {
    if (sign_code(places, data, page_size, count, false)) return true;
    usleep(200000 << tries);
  }
  return sign_code(places, data, page_size, count, true);
}
// Code that is kept between two starts, see code-archive.h in V8: one large library is signed once and then only opened.
// Both return the file, whose code starts at `offset`, or -1.
int solen_open_library(const char *path, size_t *offset) {
  void *pool = objc_autoreleasePoolPush(); *offset = PAGE;
  const int fd = attach(path, false); objc_autoreleasePoolPop(pool); return fd;
}
int solen_create_library(const char *path, const void *data, size_t size, size_t *offset) {
  void *pool = objc_autoreleasePoolPush(); *offset = PAGE; const uint64_t start = clock_gettime_nsec_np(8); uint64_t times[2]; bool fast; long base;
  const int fd = make_signed(path, data, size, false, &fast, times, 0, &base);
  if (fd < 0) unlink(path);
  LOG("library of %zu KB in %llu us: %s\n", size >> 10, (clock_gettime_nsec_np(8) - start) / 1000, fd < 0 ? "FAILED" : "good");
  objc_autoreleasePoolPop(pool); return fd;
}
// Prepares and runs a function that returns 42, before the engine relies on it. iOS ends the app if it runs code that it does not
// accept, so a file remembers that a trial (or the engine's first seconds) did not end well: see launcher.c.
bool solen_signing_works(void) {
  void *place = mmap(0, PAGE, 3, 0x1002, -1, 0); static uint32_t code[PAGE / 4];
  if (place == (void *)-1) return false;
  code[0] = 0x52800540; code[1] = 0xd65f03c0;  // mov w0, 42; ret
  // A trial failure is not a runtime stop. A helper may still have other ways to try.
  bool ok = direct ? put_code(&place, (const uint8_t *)code, PAGE, 1) :
            ask ? sign_code(&place, code, PAGE, 1, false) : solen_sign_code(&place, code, PAGE, 1);
  if (ok) ok = ((int (*)(void))place)() == 42;
  munmap(place, PAGE);
  return ok;
}
