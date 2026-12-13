"""Turns the public GolfDB label file into a plain table (one swing per line).

GolfDB (McNally et al., CVPR Workshops 2019) is 1,400 swings by professional golfers, each with
eight key moments marked by hand. It is fetched when this runs; nothing from it is stored here.
usage: labels.py <golfDB.mat> <labels.tsv>
"""
import sys
import scipy.io

rows = scipy.io.loadmat(sys.argv[1])["golfDB"][0]
with open(sys.argv[2], "w") as out:
    out.write("id\tview\tslow\tclub\tsex\tplayer\tevents\tframes\n")
    for r in rows:
        ev = [int(v) for v in r["events"][0]]
        rel = [e - ev[0] for e in ev[1:9]]      # address, toe-up, mid-backswing, top, mid-downswing, impact, mid-follow-through, finish
        out.write("\t".join([
            str(int(r["id"][0][0])), str(r["view"][0]), str(int(r["slow"][0][0])), str(r["club"][0]),
            str(r["sex"][0]), str(r["player"][0]), ",".join(map(str, rel)), str(ev[9] - ev[0] + 1)]) + "\n")
print(len(rows), "swings")
