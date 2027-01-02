// Between the app (processes.m) and a process for pages (helper.m).
#pragma once
#include "objc.h"
#include "signed_code.h"
// An XPC dictionary, which can hold files and ports, on its way through NSXPC.
@interface SolenBox : NSObject <NSSecureCoding> { @public id _x; } + (SolenBox *)box; @end
// The app, as its helper sees it.
@protocol SolenHost
// name: under which iOS runs the helper; memory: what it may use in MB; endpoint: for the engine.
// The answer: log: a file; first: no other helper runs; way: see signed_code.h; tested: the way is known to work. If not, iOS may end the helper when it tries it.
- (void)hello:(SolenBox *)box reply:(void (^)(SolenBox *))reply;
- (void)refused:(int)way reply:(void (^)(int next))reply;  // The code did not run that way. 0: no other is left.
- (void)ready:(int)way;   // 0: without signed code.
- (void)sign:(SolenBox *)box reply:(void (^)(SolenBox *))reply;  // code, again, way; the answer: file.
- (void)signingStopped;
@end
