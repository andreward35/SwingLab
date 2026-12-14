"""Pass/fail check of the app's swing analysis against the reference swings.

Fails the build when a change to the app makes it find fewer real swings, time them worse, or
start criticising professionals more often. The limits sit a little below what the app achieved
when they were set, so ordinary noise passes and a real step backward does not.
usage: check.py <metrics.jsonl>          (standard library only)
"""
import json
import sys


def median(values):
    s = sorted(values)
    return s[len(s) // 2] if s else float("nan")


rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
failures = 0


def check(ok, message):
    global failures
    print(("  ok    " if ok else "  FAIL  ") + message)
    if not ok:
        failures += 1


# view: (clips expected at least, swing found %, top and impact right %, tempo error %, tempo bias %,
#        professionals criticised %, professionals given a fault %)
limits = {
    "down-the-line": (500, 97, 96, 18, 10, 40, 5),
    "face-on": (400, 94, 84, 20, 10, 48, 10),
}
for view, (clips, found_min, right_min, error_max, bias_max, criticised_max, fault_max) in limits.items():
    group = [r for r in rows if r["view"] == view]
    print("%s: %d reference swings" % (view, len(group)))
    check(len(group) >= clips, "at least %d clips to judge from" % clips)
    if not group:
        continue
    found = [r for r in group if r["metrics"].get("tempoRatio") is not None]
    right, errors = [], []
    for r in found:
        m, t = r["metrics"], r["labelTimes"]
        back, down = t[3] - t[0], t[5] - t[3]
        if abs(m["topTime"] - t[3]) <= 0.15 * back and abs(m["impactTime"] - t[5]) <= 0.5 * down:
            right.append(r)
            errors.append(100 * (m["tempoRatio"] / (back / down) - 1))
    found_pct = 100 * len(found) / len(group)
    right_pct = 100 * len(right) / len(group)
    check(found_pct >= found_min, "full swing found in %.1f%% of clips (needs %d%%)" % (found_pct, found_min))
    check(right_pct >= right_min, "top and impact agree with the hand labels in %.1f%% (needs %d%%)" % (right_pct, right_min))
    typical_error = median([abs(e) for e in errors])
    bias = median(errors)
    check(typical_error <= error_max, "tempo differs from the hand labels by %.1f%% on the middle swing (limit %d%%)" % (typical_error, error_max))
    check(abs(bias) <= bias_max, "tempo reads %+.1f%% against the labels overall (limit ±%d%%)" % (bias, bias_max))
    criticised = sum(1 for r in found if any(f["severity"] != "good" for f in r["metrics"]["findings"]))
    faulted = sum(1 for r in found if any(f["severity"] == "fault" for f in r["metrics"]["findings"]))
    check(100 * criticised / len(found) <= criticised_max,
          "%.0f%% of professionals get at least one criticism (limit %d%%)" % (100 * criticised / len(found), criticised_max))
    check(100 * faulted / len(found) <= fault_max,
          "%.0f%% of professionals are told they have a fault (limit %d%%)" % (100 * faulted / len(found), fault_max))

print("REAL-SWING CHECK: " + ("passed" if failures == 0 else "%d FAILED" % failures))
sys.exit(0 if failures == 0 else 1)
