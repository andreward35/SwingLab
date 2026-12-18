"""Sums up the body model check: what another 3D body model says about professional swings.

Reads the ROWBM lines measure.py printed and gives, for each camera angle, the middle
professional and the spread (10th to 90th of a hundred) of each number, beside what motion
capture of tour players reports and what the phone's own model read on the same clips
(Tools/pose3d; Docs/swing-knowledge.md has that table).
usage: report.py <log with ROWBM lines>
"""
import sys

rows, names = [], None
for line in open(sys.argv[1], errors="replace"):
    at = line.find("ROWBM\t")
    if at < 0:
        continue
    fields = line[at:].rstrip("\n").split("\t")[1:]
    if fields[0] == "id":
        names = fields
    elif names:
        rows.append(dict(zip(names, fields + [""] * (len(names) - len(fields)))))


def number(row, key):
    try:
        return float(row.get(key, ""))
    except ValueError:
        return None


def spread(values):
    values = sorted(v for v in values if v is not None)
    if not values:
        return "nothing"
    pick = lambda share: values[min(len(values) - 1, int(share * len(values)))]
    return "%6.1f  (%6.1f to %6.1f, %d swings)" % (pick(0.5), pick(0.1), pick(0.9), len(values))


# number, what motion capture of tour players finds, what the phone's own model read down the line
keys = [("addressBend", "30 to 40", "31"),
        ("topPelvis", "45 to 55", "45"),
        ("topChest", "90 to 105", "48"),
        ("topDifference", "35 to 55", "2"),
        ("topPelvisSteady", "45 to 55", ""),
        ("topChestSteady", "90 to 105", ""),
        ("topBend", "", ""),
        ("topSide", "", ""),
        ("impactPelvis", "about -40 (open)", "-1"),
        ("impactChest", "about -25 to -30 (open)", ""),
        ("impactDifference", "", ""),
        ("impactBend", "", ""),
        ("impactSide", "about 30", "3"),
        ("jitter", "", "")]
for view in ["down-the-line", "face-on"]:
    some = [r for r in rows if r["view"] == view]
    whole = [r for r in some if number(r, "topChest") is not None]
    print("\n%s: %d clips, body found at address and the top in %d" % (view, len(some), len(whole)))
    print("  %-17s %-42s %-26s %s" % ("", "this model: middle (10th to 90th)", "motion capture", "the phone's own model" if view == "down-the-line" else ""))
    for key, taught, phone in keys:
        print("  %-17s %-42s %-26s %s" % (key, spread([number(r, key) for r in whole]), taught, phone if view == "down-the-line" else ""))
    # How many swings land where a professional's should: a number is only worth showing if
    # most do.
    def share(key, low, high):
        values = [number(r, key) for r in whole if number(r, key) is not None]
        return "%d of %d" % (sum(1 for v in values if low <= v <= high), len(values))
    print("  chest turned 70 to 120 at the top: %s; chest 20 to 70 more than pelvis: %s; pelvis 15 to 65 open at impact: %s"
          % (share("topChest", 70, 120), share("topDifference", 20, 70), share("impactPelvis", -65, -15)))
# The app's way (applike) says which swings it took for left-handed and showed the model
# flipped: they should read like the rest.
if any(r.get("flipped") for r in rows):
    for mark, what in (("0", "shown as filmed"), ("1", "shown flipped (read as left-handed)")):
        some = [r for r in rows if r.get("flipped") == mark and number(r, "topChest") is not None]
        if some:
            print("\n%s: %d swings" % (what, len(some)))
            for key in ("topPelvis", "topChest", "topDifference", "addressBend"):
                print("  %-17s %s" % (key, spread([number(r, key) for r in some])))
            if len(some) <= 12:
                print("  clips: " + ", ".join("%s (chest %s, pelvis %s)" % (r["id"], r["topChest"], r["topPelvis"]) for r in some))
# The 3D screen's rules for a reading it will not show (Kinematics.topTurn): chest hardly
# further round than the hips, or a turn further than a body goes. They should catch
# readings that are plainly wrong and few others.
if any(r.get("oneBlock") for r in rows):
    read = [r for r in rows if number(r, "topChestSteady") is not None]
    rest = [r for r in read if r.get("oneBlock") == "0" and r.get("beyond", "0") == "0"]
    for mark, what in (("oneBlock", "read as one block"), ("beyond", "read further than a body goes")):
        caught = [r for r in read if r.get(mark) == "1"]
        print("\n%s (no turn shown): %d of %d swings" % (what, len(caught), len(read)))
        print("  their chest turn: " + ", ".join(sorted((r["topChestSteady"] for r in caught), key=float)))
        if mark == "oneBlock":
            print("  of them, chest 70 or more (a believable reading thrown away): %d" % sum(1 for r in caught if number(r, "topChestSteady") >= 70))
    print("\nthe rest, whose turn is shown: %d of %d swings" % (len(rest), len(read)))
    for key in ("topPelvisSteady", "topChestSteady"):
        print("  %-17s %s" % (key, spread([number(r, key) for r in rest])))
    print("  of them, chest under 60 (a poor reading shown): %d" % sum(1 for r in rest if number(r, "topChestSteady") < 60))
print("\nBODY MODEL REPORT: %d rows" % len(rows))
if not rows:
    sys.exit("no swing was read: the check did not run")
