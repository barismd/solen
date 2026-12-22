#!/usr/bin/env python3
"""Applies engine/patches and tells ninja which source files really changed.

  patches.py apply SRC       apply every patch; stops if one does not fit
  patches.py stamp SRC OUT   run after the earlier build output was restored
  patches.py sources         list the patched files that ninja can compile on their own

Sources are downloaded again in every round and all get one fixed date, so ninja would not notice an edited
file. The build output therefore carries a manifest of the patched files (content hash and date). A file whose
content is unchanged gets its earlier date back; a changed, new or no longer patched file is dated now.
"""
import hashlib, json, os, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.abspath(__file__))
REPOS = {"src": "", "v8": "v8"}  # patch folder -> repository inside SRC
MANIFEST = "solen_patched.json"


def patches():
    for name, sub in REPOS.items():
        folder = os.path.join(ROOT, "patches", name)
        for f in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
            if f.endswith(".patch"):
                yield sub, os.path.join(folder, f)


def apply(src):
    for sub, patch in patches():
        subprocess.run(["git", "apply", "--whitespace=nowarn", patch], cwd=os.path.join(src, sub), check=True)
        print("applied", os.path.relpath(patch, ROOT))


def patched_files():
    files = set()
    for sub, patch in patches():
        # Not from inside our own repository: there git silently skips paths outside the current folder.
        out = subprocess.run(["git", "apply", "--numstat", "-z", patch], cwd="/", check=True, capture_output=True, text=True).stdout
        names = [os.path.join(sub, line.split("\t")[2]) for line in out.split("\0") if line]
        if not names:
            sys.exit(f"no files found in {patch}")
        files.update(names)
    return files


def digest(path):
    try:
        with open(path, "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()
    except FileNotFoundError:
        return None


def stamp(src, out):
    with open(os.path.join(ROOT, "VERSION")) as f:
        version = f.read().strip()
    path = os.path.join(out, MANIFEST)
    old = {"version": version, "files": {}}
    if os.path.exists(path):
        with open(path) as f:
            old = json.load(f)
    if old["version"] != version:
        # Every source file has the same date in both versions, so nothing in the old output can be trusted.
        print(f"output is from {old['version']}, building {version} from scratch")
        shutil.rmtree(out)
        os.makedirs(out)
        old["files"] = {}
    now, files = time.time_ns(), {}
    for name in sorted(patched_files() | set(old["files"])):
        full, before = os.path.join(src, name), old["files"].get(name)
        new = {"hash": digest(full), "mtime": now}
        if before and before["hash"] == new["hash"]:
            new = before
        files[name] = new
        if new["hash"]:
            os.utime(full, ns=(new["mtime"], new["mtime"]))
        print("unchanged" if new is before else "changed  ", name)
    with open(path, "w") as f:
        json.dump({"version": version, "files": files}, f, indent=1)


def sources():
    print("\n".join(sorted(f for f in patched_files() if f.endswith((".cc", ".mm", ".c", ".m")))))


if __name__ == "__main__":
    {"apply": apply, "stamp": stamp, "sources": sources}[sys.argv[1]](*sys.argv[2:])
