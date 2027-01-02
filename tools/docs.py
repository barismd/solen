#!/usr/bin/env python3
"""Writes docs/FILES.md, the list of every file that the patches change, and checks docs/CHANGES.md and the languages of the interface.

  docs.py          write the list, then check
  docs.py --check  change nothing; fails if a patch has no section, a section has no patch, the list is old,
                   or a language lacks a text or has other placeholders
"""
import pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILES, CHANGES = ROOT / "docs/FILES.md", ROOT / "docs/CHANGES.md"
FOLDERS = {"src": ("Chromium", ""), "v8": ("V8", "v8/")}


def patches(folder):
    return sorted((ROOT / "engine/patches" / folder).glob("*.patch"))


def changed(patch):
    """(file, kind, added lines, removed lines) for each file of a patch."""
    for part in re.split(r"^diff --git ", patch.read_text(errors="replace"), flags=re.M)[1:]:
        lines = part.split("\n")
        body = next((i for i, l in enumerate(lines) if l.startswith("@@")), len(lines))
        head = "\n".join(lines[:body])
        kind = "new" if "\nnew file" in head else "deleted" if "\ndeleted file" in head else ""
        yield lines[0].split(" b/", 1)[1], kind, sum(l[:1] == "+" for l in lines[body:]), sum(l[:1] == "-" for l in lines[body:])


def listing():
    out = ["# Every changed file", "", "Written by `tools/docs.py`; do not edit. What the changes are for is in [CHANGES.md](CHANGES.md). A file with several patches has to be looked at with all of them.", ""]
    for folder, (name, prefix) in FOLDERS.items():
        files = {}
        for patch in patches(folder):
            for path, kind, plus, minus in changed(patch):
                entry = files.setdefault(prefix + path, [False, 0, 0, []])
                entry[0] |= kind == "new"
                entry[1] += plus
                entry[2] += minus
                entry[3].append(patch.name[:4])
        for title, new in ((f"{name}: files that upstream has", False), (f"{name}: files that Solen adds", True)):
            chosen = {f: e for f, e in files.items() if e[0] == new}
            out += [f"## {title} ({len(chosen)})", "", "| File | Lines | Patches |", "| --- | --- | --- |"]
            out += [f"| `{f}` | +{e[1]} -{e[2]} | {', '.join(e[3])} |" for f, e in sorted(chosen.items())] + [""]
    return "\n".join(out)


def problems(files):
    text = CHANGES.read_text()
    chromium, _, v8 = text.partition("\n## V8 ")
    for folder, part in (("src", chromium), ("v8", v8)):
        have, want = re.findall(r"^### (\d{4}-\S+)$", part, re.M), [p.stem for p in patches(folder)]
        yield from (f"docs/CHANGES.md has no section for {folder}/{p}" for p in want if p not in have)
        yield from (f"docs/CHANGES.md describes {folder}/{p}, which does not exist" for p in have if p not in want)
        if sorted(have) != have:
            yield f"docs/CHANGES.md: the sections of {folder} are not in order"
    if not FILES.exists() or FILES.read_text() != files:
        yield "docs/FILES.md is old: run tools/docs.py"
    yield from languages()


def languages():
    texts = lambda file: dict(re.findall(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$', file.read_text(encoding="utf-8"), re.M))
    marks = lambda text: sorted(re.findall(r"%[@ds]", text))
    used = {key for file in (ROOT / "ui/Sources").glob("*.swift") for key in re.findall(r'\bL\("((?:[^"\\]|\\.)*)"\)', file.read_text(encoding="utf-8"))}
    every = {folder.name: texts(folder / "Localizable.strings") for folder in sorted((ROOT / "ui").glob("*.lproj"))}
    keys = used.union(*every.values())
    for name, own in every.items():
        yield from (f"ui/{name} has no text for: {key}" for key in sorted(keys - own.keys()))
        yield from (f"ui/{name} has other placeholders in: {key}" for key, value in own.items() if marks(key) != marks(value))


files = listing()
if sys.argv[1:] != ["--check"]:
    FILES.write_text(files)
found = list(problems(files))
print("\n".join(found) or "documents are complete")
sys.exit(bool(found))
