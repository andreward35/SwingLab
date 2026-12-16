"""Sums up the 3D check: what the app's 3D body reading says about professional swings.

Reads the ROW3D lines the pose3d tool printed and gives, for each camera angle and picture size,
the middle professional and the spread (10th to 90th of a hundred) of each number. What motion
capture of tour players reports for the top of the backswing, to hold these against: chest
turned about 90 to 105 degrees, pelvis about 45 to 55, so chest 35 to 55 more than pelvis
(McTeigue et al. 1994; Myers et al. 2008).
usage: report.py <log with ROW3D lines>
"""
import sys

rows, names = [], None
for line in open(sys.argv[1], errors="replace"):
    at = line.find("ROW3D\t")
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


keys = ["addressBend", "topPelvis", "topChest", "topDifference", "topBend", "topSide",
        "impactPelvis", "impactChest", "impactBend", "impactSide"]
for view in ["down-the-line", "face-on"]:
    for size in ["as-is", "enlarged"]:
        some = [r for r in rows if r["view"] == view and r["pictures"] == size]
        whole = [r for r in some if r.get("addressSeen") == "1" and number(r, "topChest") is not None]
        for r in whole:
            r["topDifference"] = str(number(r, "topChest") - number(r, "topPelvis")) if number(r, "topPelvis") is not None else ""
        print("\n%s, pictures %s: %d clips, body found at address and the top in %d" % (view, size, len(some), len(whole)))
        for key in keys:
            print("  %-14s %s" % (key, spread([number(r, key) for r in whole])))
print("\n3D REPORT: %d rows" % len(rows))
