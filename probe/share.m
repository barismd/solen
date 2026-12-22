// What the engine will send between its processes: Mach ports, a file descriptor, shared memory and a layer.
#include "probe.h"
extern id xpc_dictionary_create(const char *const *, const id *, size_t);
extern void xpc_dictionary_set_fd(id, const char *, int), xpc_dictionary_set_mach_send(id, const char *, unsigned);
extern int xpc_dictionary_dup_fd(id, const char *);
extern unsigned xpc_dictionary_copy_mach_send(id, const char *);
extern const char _xpc_type_dictionary[];
@implementation SolenBox
+ (bool)supportsSecureCoding { return true; }
- (void)encodeWithCoder:(id)c { [c encodeXPCObject:_x forKey:@"x"]; }
- (id)initWithCoder:(id)c {
  if ((self = [super init])) _x = [[c decodeXPCObjectOfType:_xpc_type_dictionary forKey:@"x"] retain];
  return self;
}
@end

enum { MOVE_RECEIVE = 16, MOVE_SEND = 17, MOVE_ONCE = 18, COPY_SEND = 19, MAKE_SEND = 20, MAKE_ONCE = 21 };
enum { REQUEST = 0x534F, RESPONSE = 0x5350, HELLO = 0x5351, FROM_APP = 0x41505021, FROM_HELPER = 0x48454C50, SHM = 16384 };
struct port_desc { unsigned name, pad1; unsigned pad2 : 16, disposition : 8, type : 8; };
struct msg { unsigned bits, size, remote, local, voucher; int id; unsigned count; struct port_desc d[2]; char trailer[256]; };
_Static_assert(__builtin_offsetof(struct msg, trailer) == 52, "mach message layout");
struct state { unsigned server; int fd_read, fd_write; };

static uint32_t *map_entry(unsigned entry) {
  uint64_t at = 0;
  return mach_vm_map(mach_task_self_, &at, SHM, 0, 1, entry, 0, 0, 3, 3, 1) ? 0 : (uint32_t *)at;
}
static bool wait_for(volatile uint32_t *p, uint32_t want) {
  for (int i = 0; i < 300 && *p != want; i++) usleep(10000);
  return *p == want;
}
SolenBox *ports_box(char *note, size_t cap, void **out) {
  static struct state all[8]; static int used;
  struct state *s = &all[used++ % 8]; int fds[2] = {-1, -1};
  int kr = mach_port_allocate(mach_task_self_, 1, &s->server);
  if (!kr) kr = mach_port_insert_right(mach_task_self_, s->server, s->server, MAKE_SEND);
  if (kr || pipe(fds)) { appendf(note, cap, "ports: could not prepare kr=%d\n", kr); return nil; }
  s->fd_read = fds[0]; s->fd_write = fds[1];
  SolenBox *b = [[SolenBox new] autorelease];
  b->_x = xpc_dictionary_create(0, 0, 0);
  xpc_dictionary_set_fd(b->_x, "fd", fds[1]);
  xpc_dictionary_set_mach_send(b->_x, "port", s->server);
  *out = s;
  return b;
}
void ports_serve(void *state, char *o, size_t cap) {
  struct state *s = state;
  struct msg m = {0};
  int kr = mach_msg(&m, 2 | 0x100, 0, sizeof m, s->server, 10000, 0);
  if (kr || m.id != REQUEST) { appendf(o, cap, "app: request kr=0x%x id=0x%x", kr, m.id); close(s->fd_read); close(s->fd_write); return; }
  // Shared memory entry plus a receive right that is moved into the helper: the same two things Mojo needs at launch.
  unsigned entry = 0, moved = 0; uint64_t size = SHM;
  int k1 = mach_make_memory_entry_64(mach_task_self_, &size, 0, 0x20000 | 3, &entry, 0);
  volatile uint32_t *shm = k1 ? 0 : map_entry(entry);
  int k2 = mach_port_allocate(mach_task_self_, 1, &moved);
  if (!k2) k2 = mach_port_insert_right(mach_task_self_, moved, moved, MAKE_SEND);
  if (!shm || k2) { appendf(o, cap, "app: memory_entry=0x%x port=0x%x", k1, k2); close(s->fd_read); close(s->fd_write); return; }
  shm[0] = FROM_APP;
  struct msg r = {.bits = 0x80000000u | (m.bits & 0x1F), .size = 52, .remote = m.remote, .id = RESPONSE, .count = 2,
                  .d = {{.name = moved, .disposition = MOVE_RECEIVE}, {.name = entry, .disposition = COPY_SEND}}};
  int k3 = mach_msg(&r, 1 | 0x10, 52, 0, 0, 3000, 0);
  struct msg h = {.bits = COPY_SEND, .size = 24, .remote = moved, .id = HELLO};
  int k4 = k3 ? -1 : mach_msg(&h, 1 | 0x10, 24, 0, 0, 3000, 0);
  bool memory = wait_for(shm + 1, FROM_HELPER);
  char text[5] = {0}; struct pollfd_ p = {s->fd_read, 1, 0};
  if (poll(&p, 1, 2000) == 1) read(s->fd_read, text, 4);
  close(s->fd_read); close(s->fd_write);
  appendf(o, cap, "app: reply=0x%x hello=0x%x shared_memory=%s pipe=%s", k3, k4, memory ? "WORKS" : "NO", text[0] == 'P' && text[3] == 'E' ? "WORKS" : "NO");
}
bool ports_use(SolenBox *box, char *o, size_t cap) {
  trace_set(T_STAGE, 1);
  if (!box || !box->_x) { appendf(o, cap, "helper: box=%s", box ? "EMPTY" : "MISSING"); return false; }
  int fd = xpc_dictionary_dup_fd(box->_x, "fd"); bool wrote = fd >= 0 && write(fd, "PIPE", 4) == 4;
  if (fd >= 0) close(fd);
  trace_set(T_STAGE, 2);
  unsigned port = xpc_dictionary_copy_mach_send(box->_x, "port");
  appendf(o, cap, "helper: fd=%s port=%s", wrote ? "ok" : "NO", port ? "ok" : "NO");
  if (!port) return false;
  trace_set(T_STAGE, 3);
  struct msg m = {.bits = MOVE_SEND | MAKE_ONCE << 8, .size = 24, .remote = port, .local = mig_get_reply_port(), .id = REQUEST};
  int kr = mach_msg(&m, 1 | 2 | 0x100, 24, sizeof m, m.local, 5000, 0);
  trace_set(T_STAGE, 4);
  bool good = !kr && m.id == RESPONSE && m.count == 2 && m.d[0].disposition == MOVE_RECEIVE;
  appendf(o, cap, " reply=0x%x receive_right=%s", kr, good ? "ok" : "NO");
  if (!good) return false;
  unsigned moved = m.d[0].name;
  volatile uint32_t *shm = map_entry(m.d[1].name);
  bool memory = shm && shm[0] == FROM_APP;
  if (shm) shm[1] = FROM_HELPER;
  trace_set(T_STAGE, 5);
  struct msg h = {0};
  kr = mach_msg(&h, 2 | 0x100, 0, sizeof h, moved, 5000, 0);
  trace_set(T_STAGE, 6);
  bool hello = !kr && h.id == HELLO;
  appendf(o, cap, " memory=%s hello=%s(0x%x)", memory ? "ok" : "NO", hello ? "ok" : "NO", kr);
  return wrote && memory && hello;
}

unsigned layer_make(int color, char *note, size_t cap) {
  static const double rgb[3][3] = {{0.1, 0.4, 1}, {0.1, 0.8, 0.3}, {1, 0.6, 0}};  // blue, green, orange
  unsigned id_ = 0;
  @try {
    id *hit = dlsym((void *)-2, "kCAContextIgnoresHitTest"), *display = dlsym((void *)-2, "kCAContextDisplayId");
    id opts = [K(NSDictionary) dictionaryWithObjects:0 forKeys:0 count:0];
    if (hit && display) {
      id v[] = {[K(NSNumber) numberWithInt:1], [K(NSNumber) numberWithInt:10000]}, k[] = {*hit, *display};
      opts = [K(NSDictionary) dictionaryWithObjects:v forKeys:k count:2];
    }
    id layer = [[K(CALayer) alloc] init];
    [layer setAnchorPoint:(Point){0, 0}];
    [layer setFrame:(Rect){0, 0, 64, 64}];
    [layer setBackgroundColor:[[K(UIColor) colorWithRed:rgb[color % 3][0] green:rgb[color % 3][1] blue:rgb[color % 3][2] alpha:1] CGColor]];
    id ctx = [[K(CAContext) remoteContextWithOptions:opts] retain];
    [ctx setLayer:layer];
    [K(CATransaction) flush];
    id_ = [ctx contextId];
    appendf(note, cap, "layer: context=%s id=%s option_symbols=%s\n", ctx ? "ok" : "NO", id_ ? "ok" : "NO", hit && display ? "yes" : "NO");
  } @catch (id e) { appendf(note, cap, "layer: EXCEPTION %s\n", [[e description] UTF8String]); }
  return id_;
}
