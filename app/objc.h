// What the Objective-C files here need of iOS, declared by hand: this part of Solen is built without Apple's SDK, on any computer.
#pragma once
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#define nil ((void *)0)
typedef struct objc_class *Class_;
__attribute__((objc_root_class)) @interface NSObject { Class_ isa; }
+ (id)alloc; + (id)new; - (id)init; - (id)retain; - (oneway void)release; - (id)autorelease; - (void)dealloc; - (id)copy;
@end
@class NSString;
@protocol NSExtensionRequestHandling - (void)beginRequestWithExtensionContext:(id)context; @end
@protocol NSCoding - (void)encodeWithCoder:(id)coder; - (id)initWithCoder:(id)coder; @end
@protocol NSSecureCoding <NSCoding> + (bool)supportsSecureCoding; @end
extern id objc_getClass(const char *);
// Other classes are looked up when they are used; these are their methods.
#define K(name) ((id)objc_getClass(#name))
@interface NSObject (Declarations)
+ (id)stringWithUTF8String:(const char *)s; - (const char *)UTF8String; - (id)description; - (id)pathExtension; - (bool)isEqualToString:(id)s;
+ (id)arrayWithObject:(id)o; + (id)dictionaryWithObject:(id)o forKey:(id)k; - (id)objectForKey:(id)k; - (id)firstObject; - (unsigned long)count; - (id)objectAtIndex:(unsigned long)i;
+ (id)mainBundle; - (id)builtInPlugInsURL; + (id)bundleWithURL:(id)u; - (id)bundleIdentifier;
+ (id)defaultManager; - (id)contentsOfDirectoryAtURL:(id)u includingPropertiesForKeys:(id)k options:(unsigned long)o error:(id *)e;
- (bool)respondsToSelector:(SEL)s; - (void)performSelectorInBackground:(SEL)s withObject:(id)o;
// Messages between processes.
+ (id)anonymousListener; - (id)endpoint; - (void)setDelegate:(id)d; - (void)resume; - (void)invalidate;
+ (id)interfaceWithProtocol:(Protocol *)p; - (void)setExportedInterface:(id)i; - (void)setExportedObject:(id)o; - (void)setRemoteObjectInterface:(id)i;
- (id)initWithListenerEndpoint:(id)e; - (id)remoteObjectProxyWithErrorHandler:(void (^)(id))h; - (id)synchronousRemoteObjectProxyWithErrorHandler:(void (^)(id))h;
- (void)setInvalidationHandler:(void (^)(void))b; - (void)setInterruptionHandler:(void (^)(void))b;
- (void)encodeXPCObject:(id)x forKey:(id)k; - (id)decodeXPCObjectOfType:(const void *)t forKey:(id)k;
// Extensions, as iOS starts them for itself (private).
+ (id)extensionWithIdentifier:(id)i error:(id *)e; - (id)beginExtensionRequestWithInputItems:(id)i error:(id *)e; - (void)cancelExtensionRequestWithIdentifier:(id)i;
- (void)setRequestInterruptionBlock:(void (^)(id))b; - (void)setRequestCancellationBlock:(void (^)(id, id))b; - (int)pidForRequestIdentifier:(id)i; - (void)_kill:(int)signal;
- (void)setUserInfo:(id)u; - (id)userInfo; - (id)inputItems;
@end
static inline id S(const char *c) { return [K(NSString) stringWithUTF8String:c]; }
extern id xpc_dictionary_create(const char *const *, const id *, size_t), xpc_dictionary_get_value(id, const char *), xpc_endpoint_create(id), xpc_connection_create(const char *, void *), xpc_connection_create_from_endpoint(id);
extern void xpc_dictionary_set_value(id, const char *, id), xpc_dictionary_set_fd(id, const char *, int), xpc_dictionary_set_data(id, const char *, const void *, size_t), xpc_dictionary_set_int64(id, const char *, int64_t), xpc_dictionary_set_string(id, const char *, const char *);
extern int xpc_dictionary_dup_fd(id, const char *); extern const void *xpc_dictionary_get_data(id, const char *, size_t *); extern int64_t xpc_dictionary_get_int64(id, const char *); extern const char *xpc_dictionary_get_string(id, const char *);
extern const void *xpc_get_type(id); extern const char _xpc_type_dictionary[], _xpc_type_connection[], _xpc_type_endpoint[];
extern void xpc_connection_set_event_handler(id, void (^)(id)), xpc_connection_activate(id);
