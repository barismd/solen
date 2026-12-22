// Solen probe: shared declarations. No Apple SDK is used; everything needed is declared here by hand.
#pragma once
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#define nil ((void *)0)
typedef struct objc_class *Class_;
typedef struct { double x, y, w, h; } Rect;
extern int snprintf(char *, size_t, const char *, ...), vsnprintf(char *, size_t, const char *, va_list);
extern size_t strlen(const char *);
extern char *getenv(const char *);
extern int sysctlbyname(const char *, void *, size_t *, void *, size_t);
extern void *mmap(void *, size_t, int, int, int, long long);
extern int munmap(void *, size_t), mprotect(void *, size_t, int);
extern int *__error(void);
extern unsigned mach_task_self_;
extern int task_info(unsigned, unsigned, void *, unsigned *);
extern int mach_vm_map(unsigned, uint64_t *, uint64_t, uint64_t, int, unsigned, uint64_t, int, int, int, unsigned);
extern int mach_vm_deallocate(unsigned, uint64_t, uint64_t);
extern int mach_vm_region(unsigned, uint64_t *, uint64_t *, int, void *, unsigned *, unsigned *);
extern int notify_register_check(const char *, int *), notify_set_state(int, uint64_t), notify_get_state(int, uint64_t *);
extern int usleep(unsigned), atexit(void (*)(void));
extern void _exit(int) __attribute__((noreturn));
extern int getpid(void), csops(int, unsigned, void *, size_t);
extern void abort(void) __attribute__((noreturn));
extern size_t os_proc_available_memory(void);
extern id objc_getClass(const char *);
typedef struct file FILE_;
extern FILE_ *fopen(const char *, const char *);
extern int fputs(const char *, FILE_ *), fclose(FILE_ *);

__attribute__((objc_root_class)) @interface NSObject { Class_ isa; }
+ (id)alloc; + (id)new; - (id)init; - (id)retain; - (void)release; - (id)autorelease;
@end
@class NSString, IOSurface;
@protocol NSExtensionRequestHandling - (void)beginRequestWithExtensionContext:(id)c; @end
// Other classes are looked up at run time (K); their method signatures are declared here.
#define K(name) ((id)objc_getClass(#name))
@interface NSObject (Declarations)
+ (id)stringWithUTF8String:(const char *)s; - (const char *)UTF8String; - (id)description;
+ (id)arrayWithObject:(id)o; + (id)dictionaryWithObject:(id)o forKey:(id)k; - (id)objectForKey:(id)k;
+ (id)numberWithInt:(int)i; - (int)intValue; - (id)firstObject; - (unsigned long)count; - (id)objectAtIndex:(unsigned long)i;
+ (id)mainBundle; - (id)builtInPlugInsURL; + (id)bundleWithURL:(id)u; - (id)bundleIdentifier;
+ (id)defaultManager; - (id)contentsOfDirectoryAtURL:(id)u includingPropertiesForKeys:(id)k options:(unsigned long)o error:(id *)e;
- (id)pathExtension; - (bool)isEqualToString:(id)s;
- (void)performSelectorInBackground:(SEL)s withObject:(id)o;
- (void)performSelectorOnMainThread:(SEL)s withObject:(id)o waitUntilDone:(bool)w;
- (void)performSelector:(SEL)s withObject:(id)o afterDelay:(double)d;
// XPC
+ (id)anonymousListener; - (id)endpoint; - (void)setDelegate:(id)d; - (void)resume;
+ (id)interfaceWithProtocol:(Protocol *)p; - (void)setExportedInterface:(id)i; - (void)setExportedObject:(id)o;
- (id)initWithListenerEndpoint:(id)e; - (void)setRemoteObjectInterface:(id)i;
- (id)remoteObjectProxyWithErrorHandler:(void (^)(id))h;
// Extension process (private API)
+ (id)extensionWithIdentifier:(id)i error:(id *)e;
- (void)setRequestInterruptionBlock:(void (^)(id))b;
- (void)beginExtensionRequestWithInputItems:(id)i completion:(void (^)(id))c;
- (int)pidForRequestIdentifier:(id)i; - (bool)respondsToSelector:(SEL)s;
- (id)beginExtensionRequestWithInputItems:(id)i error:(id *)e;
- (void)setRequestCancellationBlock:(void (^)(id, id))b; - (void)cancelExtensionRequestWithIdentifier:(id)i;
- (id)name; - (id)reason; - (void)setInvalidationHandler:(void (^)(void))b; - (void)setInterruptionHandler:(void (^)(void))b;
- (void)setUserInfo:(id)u; - (id)userInfo; - (id)inputItems;
// IOSurface
- (id)initWithProperties:(id)p; - (int)lockWithOptions:(unsigned)o seed:(unsigned *)s;
- (int)unlockWithOptions:(unsigned)o seed:(unsigned *)s; - (void *)baseAddress;
+ (id)dictionaryWithObjects:(const id *)o forKeys:(const id *)k count:(unsigned long)c;
// UIKit
- (Rect)bounds; - (id)initWithFrame:(Rect)r; + (id)mainScreen; - (void)setRootViewController:(id)v;
- (id)initWithRootViewController:(id)v; - (void)makeKeyAndVisible; - (void)setText:(id)t; - (void)setEditable:(bool)b;
- (void)setFont:(id)f; + (id)monospacedSystemFontOfSize:(double)s weight:(double)w; - (void)setAutoresizingMask:(unsigned long)m;
- (id)view; - (void)addSubview:(id)v; - (void)setTitle:(id)t; - (id)navigationItem; - (void)setRightBarButtonItem:(id)i;
- (id)initWithTitle:(id)t style:(long)s target:(id)g action:(SEL)a; + (id)generalPasteboard; - (void)setString:(id)s;
- (void)setAlwaysBounceVertical:(bool)b;
@end
static inline id S(const char *c) { return [K(NSString) stringWithUTF8String:c]; }

@protocol SolenProbeHost
- (void)helperReport:(NSString *)text index:(int)index surface:(IOSurface *)surface reply:(void (^)(int))reply;
@end

#define PIXEL 0x534F4C4Eu  // "SOLN"
void solen_measure(char *out, size_t cap);
void appendf(char *out, size_t cap, const char *fmt, ...);

// Trace channel: even if the helper dies before XPC is up, Darwin notification states show how far it got.
enum { T_LOADED, T_MAIN, T_REQUEST, T_ENDPOINT, T_MEASURED, T_CONN_ERROR, T_SIGNAL, T_SIGNAL_ADDR, T_EXCEPTION, T_EXITED, T_MODE, T_TEXT, T_COUNT = T_TEXT + 24 };
void trace_set(int slot, uint64_t v);
uint64_t trace_get(int slot);
void trace_text(const char *s);
