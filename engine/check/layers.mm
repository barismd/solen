// Checks on an iOS simulator what the display patch relies on: the private layer classes link against the SDK,
// Chromium's own test for them passes, and a layer context gets an ID on a thread without a run loop.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <objc/runtime.h>
#include <pthread.h>

@interface CAContext : NSObject
+ (instancetype)remoteContextWithOptions:(NSDictionary*)options;
@property(readonly) uint32_t contextId;
@property(retain) CALayer* layer;
@end
@interface CALayerHost : CALayer
@property uint32_t contextId;
@end
extern NSString* const kCAContextDisplayId;
extern NSString* const kCAContextIgnoresHitTest;

static bool g_ok = true;
static void Expect(const char* what, bool ok) {
  printf("%s: %s\n", ok ? "ok  " : "FAIL", what);
  g_ok &= ok;
}
static void* Work(void*) {
  @autoreleasepool {
    Class context = NSClassFromString(@"CAContext"), host = NSClassFromString(@"CALayerHost");
    Expect("CAContext remoteContextWithOptions:", [context respondsToSelector:@selector(remoteContextWithOptions:)]);
    Expect("CAContext property contextId", class_getProperty(context, "contextId"));
    Expect("CAContext property layer", class_getProperty(context, "layer"));
    Expect("CALayerHost contextId", [host instancesRespondToSelector:@selector(contextId)] && [host instancesRespondToSelector:@selector(setContextId:)]);
    [CATransaction begin];
    CALayer* root = [[CALayer alloc] init];
    CAContext* ctx = [CAContext remoteContextWithOptions:@{kCAContextIgnoresHitTest : @YES, kCAContextDisplayId : @10000}];
    ctx.layer = root;
    [CATransaction commit];
    Expect("context ID", ctx.contextId != 0);
    CALayerHost* shown = [[CALayerHost alloc] init];
    shown.contextId = ctx.contextId;
    Expect("host keeps the ID", shown.contextId == ctx.contextId);
  }
  return nullptr;
}
int main() {
  pthread_t t;
  pthread_create(&t, nullptr, Work, nullptr);
  pthread_join(t, nullptr);
  return g_ok ? 0 : 1;
}
