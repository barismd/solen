#!/usr/bin/env python3
"""v8_bench.py D8 JETSTREAM OUT: JetStream 3 in V8's shell, one process per test, for every "name=switches" in $CONFIGS."""
import json, math, os, pathlib, re, subprocess, sys, time
d8, js, out = (pathlib.Path(p).resolve() for p in sys.argv[1:4])
out.mkdir(parents=True, exist_ok=True)
configs = [c.strip().split("=", 1) for c in os.environ["CONFIGS"].split(";") if c.strip()]
wanted, limit = re.compile(os.environ.get("TESTS", ".")), int(os.environ.get("SECONDS_PER_TEST", "240"))
listing = subprocess.run([d8, "cli.js", "--", "--dump-test-list", "--no-prefetch"], cwd=js, capture_output=True, text=True).stdout
tests = [t for t in re.split(r"[\s,]+", re.sub(r'[\[\]"\']', " ", listing)) if re.fullmatch(r"[\w.+-]+", t) and wanted.search(t)]
print(len(tests), "tests:", " ".join(tests), flush=True)
result = {}
for test in tests:
    for name, flags in configs:
        start = time.time()
        try:
            p = subprocess.run([d8, *flags.split(), "cli.js", "--", test], cwd=js, capture_output=True, text=True, errors="replace", timeout=limit)
            text = p.stdout + p.stderr
        except subprocess.TimeoutExpired as e:
            text = (e.stdout or b"").decode(errors="replace") + f"\ntimeout after {limit} s"
        (out / f"{name}-{test}.txt").write_text(text)
        m = re.search(r"^\s*" + re.escape(test) + r"\s+Score\s+([\d.]+)", text, re.M) or re.search(r"\bScore:?\s+([\d.]+)", text)
        score = float(m[1]) if m else None
        result.setdefault(test, {})[name] = [score, round(time.time() - start, 1)]
        if score is None: print(f"  {test} {name}:", " | ".join(text.strip().splitlines()[-3:])[:300], flush=True)
    print(f"{test:32}", "  ".join(f"{n} {s if s is not None else '-':>8} ({t} s)" for n, (s, t) in result[test].items()), flush=True)
(out / "results.json").write_text(json.dumps(result, indent=1))
common = [t for t in result if all(v[0] for v in result[t].values())]
print(f"\n{len(common)} tests finished everywhere")
for name, _ in configs:
    mean = lambda ts: round(math.exp(sum(math.log(result[t][name][0]) for t in ts) / len(ts)), 2) if ts else None
    done = [t for t in result if result[t][name][0]]
    print(f"{name:16} geomean of the common ones {mean(common)}, finished {len(done)}")
