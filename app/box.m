#include "processes.h"
@implementation SolenBox
+ (bool)supportsSecureCoding { return true; }
+ (SolenBox *)box { SolenBox *b = [[SolenBox new] autorelease]; b->_x = xpc_dictionary_create(0, 0, 0); return b; }
- (void)encodeWithCoder:(id)coder { [coder encodeXPCObject:_x forKey:@"x"]; }
- (id)initWithCoder:(id)coder {
  if ((self = [super init])) _x = [[coder decodeXPCObjectOfType:_xpc_type_dictionary forKey:@"x"] retain];
  return self;
}
- (void)dealloc { [_x release]; [super dealloc]; }
@end
