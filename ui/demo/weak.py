"""weak.py BINARY: the demo starts where iOS has no libswiftWebKit.dylib (18.4 to 18.6). The linker makes it necessary whatever it is told."""
import struct, sys
data = bytearray(open(sys.argv[1], "rb").read())
at = [struct.unpack_from(">5I", data, 8 + 20 * i)[2] for i in range(struct.unpack_from(">I", data, 4)[0])] if data[:4] == b"\xca\xfe\xba\xbe" else [0]
for start in at:
    place = start + 32
    for _ in range(struct.unpack_from("<I", data, start + 16)[0]):
        command, size = struct.unpack_from("<2I", data, place)
        if command == 0xC and b"/libswiftWebKit.dylib\0" in data[place:place + size]: struct.pack_into("<I", data, place, 0x80000018); print("weak:", sys.argv[1])
        place += size
open(sys.argv[1], "r+b").write(data)
