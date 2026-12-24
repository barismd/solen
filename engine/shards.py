#!/usr/bin/env python3
"""Splits a full engine build over several machines and joins the results.

  shards.py goals INDEX COUNT   reads object files (one per line), prints the part machine INDEX compiles
  shards.py merge OUT DIR...    joins the ninja logs of the machines (one folder each) into OUT

Every machine compiles its part from the same sources. Files generated on two machines are equal but differ in
date, so after joining all outputs get one date and the logs are rewritten to match; ninja then sees a clean tree.
"""
import os, struct, sys, time


def goals(index, count):
    # Spread neighbours: files of one folder cost about the same, so every machine gets an equal amount of work.
    print("\n".join(sorted(line.strip() for line in sys.stdin if line.strip())[int(index)::int(count)]))


def read_deps(path):
    """Yields (output, [inputs]) from ninja's binary .ninja_deps, version 4."""
    with open(path, "rb") as f:
        data = f.read()
    head = b"# ninjadeps\n"
    if not data.startswith(head) or struct.unpack_from("<i", data, len(head))[0] != 4:
        sys.exit(f"{path}: unknown format")
    at, paths, found = len(head) + 4, [], {}
    while at + 4 <= len(data):
        size = struct.unpack_from("<I", data, at)[0]
        at += 4
        is_deps, size = size >> 31, size & 0x7FFFFFFF
        if at + size > len(data):
            break  # The machine was stopped while writing.
        if is_deps:
            ids = struct.unpack_from(f"<{size // 4}i", data, at)
            found[ids[0]] = ids[3:]
        else:
            paths.append(data[at:at + size - 4].rstrip(b"\0"))
        at += size
    for out, inputs in found.items():
        yield paths[out], [paths[i] for i in inputs]


def write_deps(path, deps, mtime):
    ids = {}
    with open(path, "wb") as f:
        f.write(b"# ninjadeps\n" + struct.pack("<i", 4))

        def number(name):
            if name not in ids:
                padded = name + b"\0" * (-len(name) % 4)
                f.write(struct.pack("<I", len(padded) + 4) + padded + struct.pack("<I", ~len(ids) & 0xFFFFFFFF))
                ids[name] = len(ids)
            return ids[name]

        for out, inputs in deps.items():
            numbers = [number(out)] + [number(i) for i in inputs]
            record = struct.pack("<iII", numbers[0], mtime & 0xFFFFFFFF, mtime >> 32) + struct.pack(f"<{len(inputs)}i", *numbers[1:])
            f.write(struct.pack("<I", len(record) | 0x80000000) + record)


def merge(out, *folders):
    mtime, log, deps = time.time_ns() // 10**9 * 10**9, {}, {}
    for folder in folders:
        with open(os.path.join(folder, ".ninja_log")) as f:
            header = f.readline()
            for line in f:
                part = line.rstrip("\n").split("\t")
                if len(part) == 5:
                    log[part[3]] = part
        deps.update(read_deps(os.path.join(folder, ".ninja_deps")))
    with open(os.path.join(out, ".ninja_log"), "w") as f:
        f.write(header)
        for start, end, _, name, command in log.values():
            f.write(f"{start}\t{end}\t{mtime}\t{name}\t{command}\n")
    write_deps(os.path.join(out, ".ninja_deps"), deps, mtime)
    dated = 0
    for name in log:
        path = os.path.join(out, name)
        if os.path.lexists(path):
            os.utime(path, ns=(mtime, mtime), follow_symlinks=False)
            dated += 1
    print(f"{len(folders)} machines, {len(log)} steps, {dated} outputs, {len(deps)} dependency lists")


if __name__ == "__main__":
    {"goals": goals, "merge": merge}[sys.argv[1]](*sys.argv[2:])
