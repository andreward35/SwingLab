"""Checks a dress rehearsal of the video analysis (see the `rehearsal` option in analyze.yml).

The analysis is run on a few professional reference clips, whose key moments were marked by
hand, and on copies of one of them shaped like an iPhone recording. This says whether each
came through whole: a summary, the measurements, every picture, the swing timed where the hand
labels put it, and the phone-shaped copies measured the same as the clip they were made from.
Each clip is also analyzed flipped side to side, which makes a left-handed swing of it: the app
is told nothing about which hand, and has to read it as left-handed and measure it the same.
usage: rehearsal_check.py <results folder> <labels.tsv>          (standard library only; macOS)
"""
import glob
import json
import os
import re
import subprocess
import sys

results, labels_path = sys.argv[1], sys.argv[2]
FPS = 29.97         # every reference clip is broadcast video at this rate
labels = {}
for line in open(labels_path).read().split("\n")[1:]:
    cells = line.split("\t")
    if len(cells) >= 7:
        labels[cells[0]] = [int(v) / FPS for v in cells[6].split(",")]

failures = 0


def check(ok, message):
    global failures
    print(("  ok    " if ok else "  FAIL  ") + message)
    if not ok:
        failures += 1


def size(path):
    """Width and height of a picture, from the Mac's own `sips`."""
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path], capture_output=True, text=True).stdout
    w, h = re.search(r"pixelWidth: (\d+)", out), re.search(r"pixelHeight: (\d+)", out)
    return (int(w.group(1)), int(h.group(1))) if w and h else (0, 0)


folders = sorted(d for d in glob.glob(os.path.join(results, "*")) if os.path.isdir(d))
check(len(folders) >= 5, "%d clips analyzed (three reference clips and at least two phone-shaped copies)" % len(folders))
for crashed in glob.glob(os.path.join(results, "*-CRASHED.txt")):
    check(False, "the analysis crashed: " + os.path.basename(crashed))

measured = {}
for folder in folders:
    name = os.path.basename(folder)
    print(name)
    summary_path = os.path.join(folder, "summary.txt")
    check(os.path.exists(summary_path), "a summary was written")
    summary = open(summary_path).read() if os.path.exists(summary_path) else ""
    try:
        m = json.load(open(os.path.join(folder, "metrics.json")))
    except (OSError, ValueError):
        m = {}
    check(bool(m), "the measurements were written")
    found = m.get("tempoRatio") is not None
    check(found, "a full swing was found" + (" (tempo %.2f to 1)" % m["tempoRatio"] if found else ""))
    measured[name] = m

    clip = re.match(r"pro-(\d+)", name)
    if found and clip and clip.group(1) in labels:
        t = labels[clip.group(1)]
        back, down = t[3] - t[0], t[5] - t[3]
        check(abs(m["topTime"] - t[3]) <= 0.15 * back and abs(m["impactTime"] - t[5]) <= 0.5 * down,
              "top %.2f s and impact %.2f s, against %.2f and %.2f marked by hand" % (m["topTime"], m["impactTime"], t[3], t[5]))

    for pattern, wanted, what in (("position-*.jpg", 6, "key positions"), ("club-downswing-*.jpg", 8, "downswing pictures"),
                                  ("label-*.jpg", 16, "clean pictures for labelling")):
        pictures = glob.glob(os.path.join(folder, pattern))
        whole = [p for p in pictures if os.path.getsize(p) > 2000]
        check(len(whole) == wanted, "%d of %d %s" % (len(whole), wanted, what))
    try:
        listed = len(json.load(open(os.path.join(folder, "label-frames.json"))))
    except (OSError, ValueError):
        listed = 0
    check(listed == 16, "the list of pictures to label has %d entries (16 expected)" % listed)

    address = os.path.join(folder, "position-1-address.jpg")
    w, h = size(address) if os.path.exists(address) else (0, 0)
    phone = "upright" in name or "phone" in name or "mirror" in name
    if phone:
        check(h > w > 0, "pictures come out upright: %d x %d" % (w, h))
    else:
        check(w > 0 and h > 0, "pictures are %d x %d" % (w, h))
    check("3D MODEL:" in summary, "the 3D step ran" + (" (and returned nothing)" if "returned nothing" in summary else ""))
    took = re.search(r"Total time ([\d.]+) s", summary)
    check(took is not None and float(took.group(1)) < 300, "took %s s" % (took.group(1) if took else "?"))

# A phone-shaped copy shows the same swing, so it has to measure about the same.
print("phone-shaped copies against the clip they were made from")
copies = [n for n in measured if "upright" in n or "phone" in n]
mirrors = sorted(n for n in measured if "mirror" in n)
for name in copies:
    base = re.match(r"(pro-\d+)", name).group(1)
    a, b = measured.get(base, {}), measured[name]
    if a.get("tempoRatio") is None or b.get("tempoRatio") is None:
        check(False, "%s: nothing to compare" % name)
        continue
    spine = abs((a.get("spineAngleAddress") or 0) - (b.get("spineAngleAddress") or 0))
    check(abs(a["topTime"] - b["topTime"]) <= 0.07 and abs(a["impactTime"] - b["impactTime"]) <= 0.07,
          "%s: top %.2f s and impact %.2f s (the original: %.2f and %.2f)" % (name, b["topTime"], b["impactTime"], a["topTime"], a["impactTime"]))
    check(abs(b["tempoRatio"] / a["tempoRatio"] - 1) <= 0.2, "%s: tempo %.2f (the original: %.2f)" % (name, b["tempoRatio"], a["tempoRatio"]))
    check(spine <= 5, "%s: spine at address %.0f degrees (the original: %.0f)" % (name, b.get("spineAngleAddress") or 0, a.get("spineAngleAddress") or 0))
if not any("hdr" in n for n in copies):
    print("  --    no HDR-style copy was made, so that kind of file was not rehearsed")



def remarks(m):
    return sorted(f.get("title", "?") for f in m.get("findings", []) if f.get("severity") not in ("good", None))


# A mirror image is a left-handed golfer making the same swing.
print("mirror images (left-handed swings) against the clip they were made from")
check(len(mirrors) >= 3, "%d mirror images analyzed" % len(mirrors))
for name in mirrors:
    base = name.replace("-mirror", "")
    # The upright copy is the same size of picture as the mirror image, so the fairer match.
    upright = re.match(r"(pro-\d+)", name).group(1) + "-upright"
    against = upright if measured.get(upright, {}).get("tempoRatio") is not None else base
    a, b = measured.get(against, {}), measured[name]
    if a.get("tempoRatio") is None or b.get("tempoRatio") is None:
        check(False, "%s: nothing to compare" % name)
        continue
    check(b.get("detectedLeftHanded") is True and a.get("detectedLeftHanded") is not True,
          "%s: read as left-handed without being told (%s: right-handed)" % (name, against))
    check(abs(a["topTime"] - b["topTime"]) <= 0.07 and abs(a["impactTime"] - b["impactTime"]) <= 0.07,
          "%s: top %.2f s and impact %.2f s (%s: %.2f and %.2f)" % (name, b["topTime"], b["impactTime"], against, a["topTime"], a["impactTime"]))
    check(abs(b["tempoRatio"] / a["tempoRatio"] - 1) <= 0.2, "%s: tempo %.2f (%s: %.2f)" % (name, b["tempoRatio"], against, a["tempoRatio"]))
    spine = abs((a.get("spineAngleAddress") or 0) - (b.get("spineAngleAddress") or 0))
    check(spine <= 5, "%s: spine at address %.0f degrees (%s: %.0f)" % (name, b.get("spineAngleAddress") or 0, against, a.get("spineAngleAddress") or 0))
    # Positions as a share of the body, in points: the two are different files, so not identical.
    for key, what, limit in (("hipDriftPct", "hips toward the ball", 8), ("headRisePct", "head rise", 8),
                             ("postureChange", "posture change", 6), ("swayPct", "sway", 8),
                             ("hipShiftImpactPct", "hips toward the target", 8)):
        if a.get(key) is None and b.get(key) is None:
            continue
        both = a.get(key) is not None and b.get(key) is not None
        check(both and abs(a[key] - b[key]) <= limit,
              "%s: %s %s (%s: %s)" % (name, what, "%.0f" % b[key] if b.get(key) is not None else "not measured",
                                      against, "%.0f" % a[key] if a.get(key) is not None else "not measured"))
    print("        remarks: %s (%s: %s)" % (", ".join(remarks(b)) or "none", against, ", ".join(remarks(a)) or "none"))

# The app's "clip with body lines", made from every rehearsal clip. It has to hold every
# picture, stand the same way up, carry the lines, and look like the original on a screen:
# an HDR clip (an iPhone camera's default) copied carelessly comes out flat and grey.
print("the clip with body lines, made from each video")
exports = 0
for name in sorted(measured):
    path = os.path.join(results, name, "export.json")
    if not os.path.exists(path):
        check(False, "%s: no clip with body lines was made" % name)
        continue
    e = json.load(open(path))
    if "failed" in e:
        check(False, "%s: the clip could not be made (%s)" % (name, e["failed"]))
        continue
    exports += 1
    check(e["sourceFrames"] > 0 and abs(e["frames"] - e["sourceFrames"]) <= 1,
          "%s: %d pictures (the original: %d)" % (name, e["frames"], e["sourceFrames"]))
    check(abs(e["seconds"] - e["sourceSeconds"]) <= 0.1,
          "%s: %.2f s long (the original: %.2f)" % (name, e["seconds"], e["sourceSeconds"]))
    if "width" not in e:
        check(False, "%s: no picture could be taken from the copy" % name)
        continue
    check((e["width"], e["height"]) == (e["sourceWidth"], e["sourceHeight"]),
          "%s: the same way up and the same shape, %d x %d (the original: %d x %d)"
          % (name, e["width"], e["height"], e["sourceWidth"], e["sourceHeight"]))
    check("HLG" not in e["curve"] and "PQ" not in e["curve"] and "2084" not in e["curve"],
          "%s: ordinary colour, not HDR (%s; the original: %s)" % (name, e["curve"], e["sourceCurve"]))
    check(abs(e["brightness"] - e["sourceBrightness"]) <= 12 and
          abs(e["spread"] - e["sourceSpread"]) <= 0.2 * max(1.0, e["sourceSpread"]),
          "%s: as bright and as contrasty as the original (%.0f varying by %.0f; the original: %.0f by %.0f)"
          % (name, e["brightness"], e["spread"], e["sourceBrightness"], e["sourceSpread"]))
    check(e["joints"] >= 8 and e["white"] >= 0.75 * e["joints"] and e["white"] > e["sourceWhite"],
          "%s: the body lines are in the picture, where the body is (white dots at %d of %d joints; the original is white at %d)"
          % (name, e["white"], e["joints"], e["sourceWhite"]))
check(exports >= 3, "%d clips with body lines made" % exports)

# Taking the sound out of a clip, which the app does to every clip unless told to keep it.
# The copy must have no sound, and every picture exactly where it was: the moments already
# measured point at pictures by their time.
print("sound removal, from each video that has sound")
silenced = 0
for name in sorted(measured):
    path = os.path.join(results, name, "sound.json")
    if not os.path.exists(path):
        continue
    s = json.load(open(path))
    if not s.get("had"):
        continue
    if "failed" in s:
        check(False, "%s: the sound could not be removed (%s)" % (name, s["failed"]))
        continue
    silenced += 1
    check(s["left"] == 0, "%s: %d sound tracks left (the original: %d)" % (name, s["left"], s["had"]))
    check(s["sourceFrames"] > 0 and s["frames"] == s["sourceFrames"],
          "%s: %d pictures (the original: %d)" % (name, s["frames"], s["sourceFrames"]))
    check(abs(s["first"] - s["sourceFirst"]) <= 0.001 and abs(s["last"] - s["sourceLast"]) <= 0.001,
          "%s: first picture at %.3f s and last at %.3f s (the original: %.3f and %.3f)"
          % (name, s["first"], s["last"], s["sourceFirst"], s["sourceLast"]))
    check(s["sameTurn"], "%s: stands the same way up" % name)
    check(0 < s["bytes"] < s["sourceBytes"], "%s: %d bytes (the original, with sound: %d)" % (name, s["bytes"], s["sourceBytes"]))
if silenced == 0:
    check(False, "no clip with sound was rehearsed")

# Impact timed by the sound of the strike. One copy has a click put where the hand labels have
# impact (as heard a few metres away); one has sound with no click in it, which is what a
# practice swing sounds like; the rest have no sound at all.
print("the strike, by sound")
heard_any = False
for name in sorted(measured):
    path = os.path.join(results, name, "strike.json")
    s = json.load(open(path)) if os.path.exists(path) else {}
    clip = re.match(r"pro-(\d+)", name)
    if "strike" in name:
        heard_any = True
        marked = labels[clip.group(1)][5] if clip and clip.group(1) in labels else None
        ok = s.get("heard") is True and marked is not None and abs(s["time"] - marked) <= 0.010
        check(ok, "%s: strike heard at %s (marked by hand: %s; by the pictures alone: %s), %s dB above the background"
              % (name, "%.3f s" % s["time"] if s.get("heard") else "no time", "%.3f s" % marked if marked is not None else "?",
                 "%.3f s" % s["pictureImpact"] if "pictureImpact" in s else "?", "%.0f" % s["strength"] if s.get("heard") else "?"))
        check(s.get("used") is True and measured[name].get("ballStruck") is True,
              "%s: the swing was timed from the sound and counted as a real shot" % name)
    elif "sound" in name:
        check(s.get("heard") is False and measured[name].get("ballStruck") is False,
              "%s: sound with no click in it is not a strike (a practice swing)" % name)
    else:
        check("heard" not in s and measured[name].get("ballStruck") is None,
              "%s: no sound, so nothing is said about a strike" % name)
if not heard_any:
    check(False, "no clip with a strike in its sound was rehearsed")

# The second 3D body model, run as the app's 3D view runs it. It has to read the whole swing
# (the app keeps a model only if it starts at address and reaches impact), and a left-hander,
# who is shown to it flipped, has to come back reading like the same swing right-handed: on
# the reference swings the model read a left-handed picture as chest and hips in one block.
print("the second 3D body model")
body = {}
for name in sorted(measured):
    path = os.path.join(results, name, "body3d.json")
    if not os.path.exists(path):
        check(measured[name].get("tempoRatio") is None, "%s: the second 3D body model was run" % name)
        continue
    b = json.load(open(path))
    body[name] = b
    # The model is asked at 79 moments; a clip with fewer pictures than that in its swing has
    # only so many to give (these are 30 a second). The phone's own 3D model is asked at the
    # same moments, so it says how many pictures there were.
    try:
        text = open(os.path.join(results, name, "summary.txt")).read()
    except OSError:
        text = ""
    own = re.search(r"^3D MODEL: (\d+) of", text, re.M)
    # The app reads its first picture on the graphics chip and on the plain processor, and
    # keeps to the processor if they differ. Either answer is the app working; say which.
    chips = re.search(r"^3D body model: (.*)$", text, re.M)
    check(chips is not None, "%s: the two chips were compared (%s)" % (name, chips.group(1) if chips else "no word of it"))
    there = int(own.group(1)) if own else b.get("asked", 1)
    whole = b.get("frames", 0) >= 0.9 * there and abs(b.get("startsLate", 9)) <= 0.1 and b.get("reachesImpact") is True
    top, start = b.get("top", {}), b.get("address", {})
    check(whole and "chestTurn" in top and "pelvisTurn" in top,
          "%s: %d pictures read (the phone's own model: %d), from address to impact, in %.0f s%s"
          % (name, b.get("frames", 0), there, b.get("seconds", 0), " (shown flipped)" if b.get("flipped") else ""))
    if "chestTurn" in top and "pelvisTurn" in top:
        ahead = top["chestTurn"] - top["pelvisTurn"]
        said = ("at the top chest %.0f and pelvis %.0f, so chest %.0f further; forward bend at address %.0f"
                % (top["chestTurn"], top["pelvisTurn"], ahead, start.get("forwardBend", 0)))
        if "faceon" in name:
            print("        %s: %s (face-on, where no number is shown)" % (name, said))
        else:
            # What this model is in the app for. The two down-the-line clips read 48 and 60
            # further when this was written; one block, the phone's own model's fault, is about 2.
            check(ahead >= 25, "%s: %s" % (name, said))
check(len(body) >= 5, "%d clips read by the second 3D body model" % len(body))
for name in mirrors:
    upright = re.match(r"(pro-\d+)", name).group(1) + "-upright"
    against = upright if upright in body else name.replace("-mirror", "")
    a, b = body.get(against), body.get(name)
    if not a or not b or "chestTurn" not in a.get("top", {}) or "chestTurn" not in b.get("top", {}):
        check(False, "%s: nothing to compare" % name)
        continue
    check(b.get("flipped") is True and a.get("flipped") is False, "%s: shown to the model flipped (%s: as filmed)" % (name, against))
    # A mirror image keeps "left" on the body: its shoulder line is the original's with the
    # distance from the camera changed over, and the same across the picture.
    la, lb = a.get("shoulderLine"), b.get("shoulderLine")
    check(bool(la) and bool(lb) and la[0] * lb[0] - la[1] * lb[1] > 0,
          "%s: the figure that comes back is the left-hander, not the flipped picture" % name)
    chest = abs(a["top"]["chestTurn"] - b["top"]["chestTurn"])
    pelvis = abs(a["top"]["pelvisTurn"] - b["top"]["pelvisTurn"])
    bend = abs(a.get("address", {}).get("forwardBend", 0) - b.get("address", {}).get("forwardBend", 99))
    check(chest <= 15 and pelvis <= 15,
          "%s: at the top chest %.0f and pelvis %.0f (%s: %.0f and %.0f)"
          % (name, b["top"]["chestTurn"], b["top"]["pelvisTurn"], against, a["top"]["chestTurn"], a["top"]["pelvisTurn"]))
    check(bend <= 8, "%s: forward bend at address %.0f (%s: %.0f)"
          % (name, b.get("address", {}).get("forwardBend", 0), against, a.get("address", {}).get("forwardBend", 0)))

# The ball. These clips are small broadcast pictures at thirty a second, far too few to
# measure a ball from, and the first rehearsal with the ball step in it gave two of them a
# speed (one 207 mph) from clutter. No number is the right answer for every one of them.
print("the ball")
for name in sorted(measured):
    try:
        text = open(os.path.join(results, name, "summary.txt")).read()
    except OSError:
        text = ""
    said = re.search(r"^Ball: (.*)$", text, re.M)
    check(said is not None, "%s: the ball step ran (%s)" % (name, said.group(1)[:90] if said else "no word of it"))
    check(not os.path.exists(os.path.join(results, name, "ball.json")) and "Ball speed" not in text,
          "%s: no ball is measured from thirty pictures a second" % name)

print("REHEARSAL: " + ("passed" if failures == 0 else "%d FAILED" % failures))
sys.exit(0 if failures == 0 else 1)
