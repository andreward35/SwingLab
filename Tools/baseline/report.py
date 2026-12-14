"""Summarises the reference-swing measurements: how well the app's timing agrees with the
hand-labelled moments, and the spread of every measurement among the professionals.
usage: report.py <metrics.jsonl>          (standard library only)
"""
import json
import sys


def pct(values, q):
    s = sorted(values)
    if not s:
        return float("nan")
    k = (len(s) - 1) * q / 100
    lo = int(k)
    hi = min(lo + 1, len(s) - 1)
    return s[lo] + (s[hi] - s[lo]) * (k - lo)


def spread(values):
    return "n=%-4d  5%%: %7.2f  25%%: %7.2f  middle: %7.2f  75%%: %7.2f  95%%: %7.2f" % (
        len(values), pct(values, 5), pct(values, 25), pct(values, 50), pct(values, 75), pct(values, 95))


rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
print("Reference swings measured: %d" % len(rows))
if not rows:
    sys.exit(0)

print("\n== Body tracking ==")
for view in ["down-the-line", "face-on", "other"]:
    group = [r for r in rows if r["view"] == view]
    if not group:
        continue
    body = [100 * r["tracked"] / max(1, r["frames"]) for r in group]
    wrists = [100 * r["wrists"] / max(1, r["frames"]) for r in group]
    found = sum(1 for r in group if r["metrics"].get("tempoRatio") is not None)
    print("%-14s %4d clips, body found in %.0f%% of frames (middle clip), wrists in %.0f%%, full swing found in %d (%.0f%%)" % (
        view, len(group), pct(body, 50), pct(wrists, 50), found, 100 * found / len(group)))

print("\n== Timing against the hand labels (app minus label, in video frames) ==")
names = [("takeaway", "addressTime", 0), ("top", "topTime", 3), ("impact", "impactTime", 5),
         ("mid-backswing", "midBackswingTime", 2), ("mid-downswing", "midDownswingTime", 4), ("finish", "finishTime", 7)]
for slow in [False, True]:
    for view in ["down-the-line", "face-on", "other"]:
        group = [r for r in rows if r["view"] == view and r["slow"] == slow and r["metrics"].get("tempoRatio") is not None]
        if not group:
            continue
        print("%s, %s (%d swings)" % (view, "slow motion" if slow else "real time", len(group)))
        for label, key, index in names:
            errors = [(r["metrics"][key] - r["labelTimes"][index]) * r["fps"] for r in group if r["metrics"].get(key) is not None]
            if not errors:
                continue
            tolerance = 4 if slow else 1
            near = 100 * sum(1 for e in errors if abs(e) <= tolerance) / len(errors)
            close = 100 * sum(1 for e in errors if abs(e) <= 3 * tolerance) / len(errors)
            print("  %-14s middle %+6.1f   5%%..95%%: %+7.1f .. %+7.1f   within %d frame(s): %3.0f%%   within %d: %3.0f%%" % (
                label, pct(errors, 50), pct(errors, 5), pct(errors, 95), tolerance, near, 3 * tolerance, close))
        ratios = [(r["metrics"]["tempoRatio"], (r["labelTimes"][3] - r["labelTimes"][0]) / max(1e-9, r["labelTimes"][5] - r["labelTimes"][3])) for r in group]
        errors = [100 * (a - b) / b for a, b in ratios]
        print("  tempo: app %.2f vs labels %.2f (middle swing); error middle %+.0f%%, 5%%..95%%: %+.0f%% .. %+.0f%%" % (
            pct([a for a, _ in ratios], 50), pct([b for _, b in ratios], 50), pct(errors, 50), pct(errors, 5), pct(errors, 95)))

print("\n== What the professionals measure (the app's own numbers) ==")
skip = {"version", "findings", "addressTime", "topTime", "impactTime", "midBackswingTime", "midDownswingTime",
        "finishTime", "detectedLeftHanded", "impactSoundTime", "ballStruck"}
for view in ["down-the-line", "face-on"]:
    group = [r["metrics"] for r in rows if r["view"] == view and r["metrics"].get("tempoRatio") is not None]
    if not group:
        continue
    print(view)
    keys = sorted({k for m in group for k in m if k not in skip})
    for key in keys:
        values = [m[key] for m in group if isinstance(m.get(key), (int, float))]
        if len(values) >= 5:
            print("  %-28s %s" % (key, spread(values)))
    flagged = {}
    for m in group:
        for f in m.get("findings", []):
            if f["severity"] != "good":
                title = f["title"].split(" (")[0]
                if title.startswith("Tempo"):
                    # "Tempo 2.3:1 — quick backswing": drop the number so the same finding is counted together.
                    title = "Tempo" + (" —" + title.split("—")[-1] if "—" in title else " outside the tour range")
                else:
                    title = title.split(" —")[0]
                flagged[(f["severity"], title)] = flagged.get((f["severity"], title), 0) + 1
    print("  How often today's app would criticise these professionals:")
    for (severity, title), n in sorted(flagged.items(), key=lambda kv: -kv[1]):
        print("    %-5s %-45s %4d (%.0f%%)" % (severity, title, n, 100 * n / len(group)))
