"""Small edits to 64-bit Mach-O files (iPhone programs) that need no Apple tools."""
import hashlib, plistlib, struct
SIGNATURE, SEGMENT, SYMTAB, LOAD, WEAK_LOAD, BUILD_VERSION = 0x1D, 0x19, 2, 0xC, 0x80000018, 0x32


def commands(b):
    at = 32
    for _ in range(struct.unpack_from("<I", b, 16)[0]):
        cmd, size = struct.unpack_from("<II", b, at)
        yield cmd, size, at
        at += size


def check(path):
    """Stops if the file is not an iPhone binary or if dyld would refuse its symbol table."""
    b = path.read_bytes()
    assert b[:4] == b"\xcf\xfa\xed\xfe" and struct.unpack_from("<I", b, 4)[0] == 0x100000C, f"{path}: not arm64 Mach-O"
    for cmd, size, at in commands(b):
        if cmd == SYMTAB:
            symbols, _, strings, _ = struct.unpack_from("<4I", b, at + 8)
            assert symbols % 8 == 0 and strings % 8 == 0, f"{path}: misaligned symbol table"
        if cmd == BUILD_VERSION: assert struct.unpack_from("<I", b, at + 8)[0] == 2, f"{path}: not built for iPhone"


def sdk(path):
    """The version of Apple's SDK the file was built with."""
    b = path.read_bytes(); n = next(struct.unpack_from("<I", b, at + 16)[0] for cmd, _, at in commands(b) if cmd == BUILD_VERSION)
    return f"{n >> 16}.{n >> 8 & 255}"


def make_optional(path, library):
    """Lets the program start when this library is missing."""
    b = bytearray(path.read_bytes())
    for cmd, size, at in commands(b):
        if cmd == LOAD and library.encode() in b[at + 24:at + size]: struct.pack_into("<I", b, at, WEAK_LOAD)
    path.write_bytes(b)


def reserve(path):
    """Adds an empty signature entry to a file the linker left unsigned."""
    b = bytearray(path.read_bytes()); found = list(commands(b))
    if any(cmd == SIGNATURE for cmd, _, _ in found): return
    end = found[-1][2] + found[-1][1]; first = len(b)
    for cmd, _, at in found:
        if cmd != SEGMENT: continue
        for i in range(struct.unpack_from("<I", b, at + 64)[0]):
            first = min(first, struct.unpack_from("<I", b, at + 72 + 80 * i + 48)[0] or first)
    assert first - end >= 16 and not any(b[end:end + 16]), f"{path}: no room for a signature entry"
    b += bytes(-len(b) % 16)
    struct.pack_into("<4I", b, end, SIGNATURE, 16, len(b), 0)
    count, size = struct.unpack_from("<II", b, 16); struct.pack_into("<II", b, 16, count + 1, size + 16)
    path.write_bytes(b)


def der(value):
    """DER entitlements for iOS 15 and later. SET members sort by their complete encoding."""
    def tlv(tag, body):
        n = len(body)
        length = n.to_bytes((n.bit_length() + 7) // 8, "big")
        return bytes([tag]) + (bytes([n]) if n < 128 else bytes([128 | len(length)]) + length) + body
    if isinstance(value, bool): return tlv(1, bytes([255 if value else 0]))
    if isinstance(value, str): return tlv(12, value.encode())
    if isinstance(value, list): return tlv(0x30, b"".join(map(der, value)))
    if isinstance(value, dict): return tlv(0x31, b"".join(sorted(tlv(0x30, der(k) + der(v)) for k, v in value.items())))
    raise TypeError(type(value))


def sign(path, ident, info, entitlements=None, executable=True):
    """Ad-hoc signature, optionally with entitlements. Installers sign again with a real certificate."""
    reserve(path)
    b = bytearray(path.read_bytes()); at = 32; sig = link_ = text = 0
    for _ in range(struct.unpack_from("<I", b, 16)[0]):
        cmd, size = struct.unpack_from("<II", b, at)
        if cmd == 0x1D: sig = at
        if cmd == 0x19 and b[at + 8:at + 24].rstrip(b"\0") == b"__LINKEDIT": link_ = at
        if cmd == 0x19 and b[at + 8:at + 24].rstrip(b"\0") == b"__TEXT": text = struct.unpack_from("<Q", b, at + 48)[0]
        at += size
    limit = struct.unpack_from("<I", b, sig + 8)[0]
    blob = lambda magic, body: struct.pack(">II", magic, len(body) + 8) + body
    ent = blob(0xFADE7171, plistlib.dumps(entitlements)) if entitlements is not None else b""; req = blob(0xFADE0C01, struct.pack(">I", 0))
    dent = blob(0xFADE7172, der(entitlements)) if ent else b""
    flags = int(executable) | (0x10 if (entitlements or {}).get("get-task-allow") else 0)  # CS_EXECSEG_ALLOW_UNSIGNED
    name = ident.encode() + b"\0"; pages = (limit + 4095) // 4096; special = 7 if ent else 2; h = lambda x: hashlib.sha256(x).digest()
    slots = ([h(dent), bytes(32), h(ent), bytes(32), bytes(32)] if ent else []) + [h(req), h(info.read_bytes())]  # Slots -7 to -1.
    hashes = 88 + len(name) + special * 32; total = hashes + pages * 32
    cms = blob(0xFADE0B01, b""); count = 5 if ent else 3; head = 12 + 8 * count; sizes = [total, len(req), len(ent), len(dent), len(cms)]
    end = head + sum(sizes); room = (end + 15) // 16 * 16
    # The load commands are covered by the hashes, so they are updated first.
    struct.pack_into("<I", b, sig + 12, room)
    fileoff = struct.unpack_from("<Q", b, link_ + 40)[0]; new = limit + room - fileoff
    struct.pack_into("<Q", b, link_ + 48, new); struct.pack_into("<Q", b, link_ + 32, (new + 16383) // 16384 * 16384)
    code = b"".join(h(bytes(b[i:min(i + 4096, limit)])) for i in range(0, limit, 4096))
    cd = struct.pack(">IIIIIIIIIBBBBIIIIQQQQ", 0xFADE0C02, total, 0x20400, 2, hashes, 88, special, pages, limit, 32, 2, 0, 12, 0, 0, 0, 0, 0, 0, text, flags) + name + b"".join(slots) + code
    out = index = b""; pos = head
    for kind, x in ((0, cd), (2, req), (5, ent), (7, dent), (0x10000, cms)):
        if not x: continue
        index += struct.pack(">II", kind, pos); out += x; pos += len(x)
    path.write_bytes(bytes(b[:limit]) + (struct.pack(">III", 0xFADE0CC0, end, count) + index + out).ljust(room, b"\0"))
