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
    "down-the-line": (500, 99, 98, 16, 8, 28, 4),
    "face-on": (400, 97, 91, 18, 9, 25, 3),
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

# Range mode's live camera follows one person as the pictures arrive. On each clip, count the
# pictures in which that was the golfer (the person the whole-clip choice settles on).
live = [r["liveKept"] for r in rows if r.get("liveKept") is not None]
if live:
    print("live camera: %d clips with everybody in the picture saved" % len(live))
    kept = 100 * sum(1 for v in live if v >= 0.9) / len(live)
    check(kept >= 97, "the live camera stays on the golfer for nine pictures in ten in %.1f%% of clips (needs 97%%)" % kept)

# Range mode also has to notice the swing as it happens, from where the hands are (SwingSpotter).
# Replayed on the clips filmed at normal speed: slow motion is too slow to be a swing, as a slow
# rehearsal is. A swing counts as caught when the clip range mode would keep holds all of it: the
# hands seen going up no later than the top, the address inside the 2.5 s kept before that, the
# hands seen coming down within a quarter second before impact or up to a second after, and no
# false alarm in the four seconds before, which would have ended the recording early.
# The same is asked of two harder replays, because every reference swing is a professional's and
# the clips are looked at fifteen times a second: the swing taking half as long again (an
# amateur's), and the phone only managing ten looks a second.
# (what was replayed, key, how much slower): view: caught at least %
spot_limits = [
    ("at normal speed", "spotted", 1.0, {"down-the-line": 98, "face-on": 92}),
    ("half as long again", "spottedSlower", 1.5, {"down-the-line": 97, "face-on": 89}),
    ("seen ten times a second", "spottedSparse", 1.0, {"down-the-line": 97, "face-on": 84}),
]
for what, key, k, by_view in spot_limits:
    for view, caught_min in by_view.items():
        group = [r for r in rows if r["view"] == view and not r["slow"] and r.get(key) is not None]
        if not group:
            continue
        caught = false_alarms = 0
        for r in group:
            address, top, impact = (k * r["labelTimes"][i] for i in (0, 3, 5))
            good = [s for s in r[key]
                    if s[0] <= top + 0.1 * k and s[0] - 2.5 <= address and impact - 0.25 * k <= s[1] <= impact + 1.0 * k]
            others = [s for s in r[key] if s not in good]
            false_alarms += len(others)
            if good and not any(address - 4 < s[1] < impact for s in others):
                caught += 1
        pct = 100 * caught / len(group)
        print("range mode, %s, %s: %d swings, %d false alarms" % (view, what, len(group), false_alarms))
        check(pct >= caught_min, "range mode would catch the whole swing in %.1f%% (needs %d%%)" % (pct, caught_min))

# Every reference swing is a good one, so nothing above shows the app would notice a bad one. So a
# fault of known size is added to each tracked swing (Bender in evaluate/main.swift) and the same
# analysis run again. The reading has to move by about what was added, and a fault this big has to
# be remarked on in most swings. Sizes are % of torso length (about half a metre), or degrees.
# fault: (what it is, which way the reading moves, is it remarked on, remarked on in at least %)
bends = {
    "hipsToBall": ("hips 25% toward the ball by impact", 1, lambda v: v > 12, 90),
    "standUp": ("standing up 20 degrees by impact", -1, lambda v: v < -11, 91),
    "sway": ("hips sliding 25% away from the target going back", 1, lambda v: v > 18, 85),
    "hangBack": ("hips left 30% behind at impact", -1, lambda v: v < 0, 90),
}
for fault, (what, sign, remarked, remarked_min) in bends.items():
    trials = [r["bent"][fault] for r in rows if r.get("bent") and fault in r["bent"]]
    if not trials:
        continue
    size = trials[0][0]
    moved = median([sign * (now - was) for _, now, was in trials])
    seen = 100 * sum(1 for _, now, _ in trials if remarked(now)) / len(trials)
    already = 100 * sum(1 for _, _, was in trials if remarked(was)) / len(trials)
    print("added fault, %s: %d swings (remarked on in %.0f%% before anything was added)" % (what, len(trials), already))
    check(0.9 * size <= moved <= 1.03 * size, "the reading moves by %.1f on the middle swing (%.0f was added)" % (moved, size))
    check(seen >= remarked_min, "the app remarks on it in %.1f%% of swings (needs %d%%)" % (seen, remarked_min))

# Which way the golfer faces is worked out from the swing itself: down the line from the lean
# toward the ball at address, face-on from the direction of the backswing. The reference set has
# seven left-handed professionals; their clips, and nearly nobody else's, should read as left-handed.
left_handers = {"BUBBA WATSON", "PHIL MICKELSON", "MIKE WEIR", "GREG CHALMERS", "SCOTT LANGLEY",
                "TED POTTER JR", "TIM WILKINSON"}
unsure = {"TIM TEBOW"}      # every clip reads left-handed, but not a touring golfer to look up
sided = [r for r in rows if r.get("player") and r["metrics"].get("detectedLeftHanded") is not None
         and r["player"].strip() not in unsure]
if sided:
    lefties = [r for r in sided if r["player"].strip() in left_handers]
    others = [r for r in sided if r["player"].strip() not in left_handers]
    read_left = sum(1 for r in lefties if r["metrics"]["detectedLeftHanded"])
    wrongly_left = sum(1 for r in others if r["metrics"]["detectedLeftHanded"])
    print("which way the golfer faces: %d clips of left-handers, %d of everybody else" % (len(lefties), len(others)))
    check(read_left >= len(lefties) - 1, "left-handers read as left-handed in %d of %d clips (one miss allowed)" % (read_left, len(lefties)))
    check(wrongly_left <= 0.005 * len(others), "right-handers read as left-handed in %d of %d clips (limit 0.5%%)" % (wrongly_left, len(others)))

# The owner is left-handed and nearly every reference swing is a right-hander's. Each clip is
# measured again as its mirror image, which is the same swing made left-handed. It must read as
# the other hand and otherwise come out the same: every number, every remark, what range mode
# spots, and what an added fault does. A handful of clips are allowed to differ, for arithmetic
# that rounds differently on another machine.
mirrored = [r for r in rows if r.get("mirror") and r["metrics"].get("tempoRatio") is not None]
if mirrored:
    def same(a, b):
        return a is not None and b is not None and abs(a - b) <= 1e-6 * max(1, abs(a))
    def number(v):
        return (1.0 if v else 0.0) if isinstance(v, bool) else v
    print("left-handed copies (each clip as its mirror image): %d swings" % len(mirrored))
    for view, need_unset in (("down-the-line", 99.5), ("face-on", 99.0)):
        group = [r for r in mirrored if r["view"] == view]
        if not group:
            continue
        slack = max(2, len(group) // 200)
        found = [r for r in group if r["mirror"]["numbers"].get("tempoRatio") is not None]
        flipped = [r for r in found if bool(r["mirror"]["numbers"].get("detectedLeftHanded")) != bool(r["metrics"].get("detectedLeftHanded"))]
        unset = [r for r in group if r["mirror"]["unset"].get("tempoRatio") is not None
                 and bool(r["mirror"]["unset"].get("detectedLeftHanded")) != bool(r["metrics"].get("detectedLeftHanded"))]
        differs = 0
        for r in found:
            m, k = r["metrics"], r["mirror"]["numbers"]
            names = {n for n, v in m.items() if isinstance(v, (int, float))} | set(k)
            names.discard("detectedLeftHanded")
            if any(not same(number(m.get(n)), k.get(n)) for n in names):
                differs += 1
        remarks = sum(1 for r in found if sorted(r.get("remarks", [])) != sorted(r["mirror"]["remarks"]))
        check(len(found) == len(group) and len(flipped) >= len(group) - slack,
              "%s: swing found in %d of %d mirror images, read as the other hand in %d" % (view, len(found), len(group), len(flipped)))
        check(differs <= slack, "%s: measured differently from the original in %d (allowed %d)" % (view, differs, slack))
        check(remarks <= slack, "%s: remarked on differently in %d (allowed %d)" % (view, remarks, slack))
        check(100 * len(unset) / len(group) >= need_unset,
              "%s: with the Left-handed switch forgotten, still read as the other hand in %.1f%% (needs %.1f%%)" % (view, 100 * len(unset) / len(group), need_unset))
    watched = [r for r in rows if r.get("mirror") and r.get("spotted") is not None and r["mirror"].get("spotted") is not None]
    if watched:
        agree = sum(1 for r in watched if len(r["spotted"]) == r["mirror"]["spotted"])
        check(agree >= len(watched) - max(2, len(watched) // 200), "range mode spots the same number of swings in %d of %d mirror images" % (agree, len(watched)))
    pairs = [(r["bent"][f], r["mirror"]["bent"][f]) for r in mirrored if r.get("bent") and r["mirror"].get("bent") for f in r["bent"] if f in r["mirror"]["bent"]]
    if pairs:
        agree = sum(1 for was, now in pairs if same(was[1], now[1]))
        check(agree >= len(pairs) - max(2, len(pairs) // 200), "an added fault reads the same on the mirror image in %d of %d trials" % (agree, len(pairs)))

# The session summary holds the middle swing of a session to tighter limits than any one swing
# (Reference.swift, "Session limits"). Each professional's own clips from one angle stand in for
# a practice session: most must come away with nothing said, and a repeating fault must be rare.
try:
    sessions = [json.loads(line) for line in open(sys.argv[1] + ".sessions") if line.strip()]
except FileNotFoundError:
    sessions = []
if sessions:
    told = [s for s in sessions if s["tendencies"] and not s.get("fault")]
    tempo = [s for s in sessions if s.get("fault") == "tempo"]
    faulted = [s for s in sessions if s.get("fault") and s.get("fault") != "tempo"]
    print("sessions: %d professionals with five or more clips from one angle" % len(sessions))
    per_area = {}
    for s in sessions:
        for area in s["tendencies"]:
            per_area[area] = per_area.get(area, 0) + 1
    print("  tendencies named: " + (", ".join("%s %d" % kv for kv in sorted(per_area.items())) or "none"))
    # Tempo is each player's own. A tempo outside the range that repeats is shown as the
    # player's own rhythm and never leads; what is left to lead is a tempo that also changes
    # from clip to clip, which on these clips is mostly a mistimed swing.
    own = [s for s in sessions if s.get("ownRhythm")]
    print("  quick or slow but steady, so called the player's own rhythm: %d" % len(own))
    share = lambda group: 100 * len(group) / len(sessions)
    check(share(faulted) <= 10, "%.0f%% of professionals' sessions lead with a repeating body fault (limit 10%%)" % share(faulted))
    check(share(tempo) <= 8, "%.0f%% lead with tempo (limit 8%%)" % share(tempo))
    check(share(told) <= 25, "%.0f%% are told of a tendency and nothing worse (limit 25%%)" % share(told))

# The swing drawn as one line on the swing screen (SwingTrace): every swing the app finds should
# get a line with all three parts and the marks in the right place, and a left-hander (the
# mirror image) should get the mirror image of it. Set from what these clips gave: a line for
# every swing found, the hip line behind the backside in 582 of 585 down the line.
found_swings = [r for r in rows if r["metrics"].get("tempoRatio")]
if any(r.get("trace") for r in rows) and found_swings:
    lines = [r["trace"] for r in found_swings if r.get("trace")]
    whole = [t for t in lines if min(t[:3]) >= 2]
    print("swing line: drawn for %d of %d swings found" % (len(whole), len(found_swings)))
    check(len(whole) >= 0.99 * len(found_swings), "a line with all three parts for %d of %d swings found (needs 99%%)" % (len(whole), len(found_swings)))
    behind = [r["trace"] for r in found_swings if r.get("trace") and r["view"] == "down-the-line"]
    if behind:
        right = sum(1 for t in behind if t[3] == 1)
        check(right >= 0.98 * len(behind), "down the line the hip line is behind the backside in %d of %d (needs 98%%)" % (right, len(behind)))
    boxed = sum(1 for t in lines if t[4] == 1)
    check(boxed >= 0.98 * len(lines), "the head box is round the head in %d of %d (needs 98%%)" % (boxed, len(lines)))
    same = sum(1 for t in lines if t[5] < 0.005)
    check(same >= 0.99 * len(lines), "a left-hander's line is the mirror image in %d of %d (needs 99%%)" % (same, len(lines)))
    # The plane line, down the line: from where the ball is estimated to be, up through the
    # elbows. Nothing here says where the ball really was, so this only holds the estimate to
    # sense: a line for nearly every swing, about as steep as when it was set (driver 52 degrees,
    # irons 63), and the ball as far from the hands as a real club of that kind reaches (driver
    # about 1.5 torso lengths, irons about 0.9).
    planes = [(r["club"], r["trace"]) for r in found_swings if r.get("trace") and r["view"] == "down-the-line" and len(r["trace"]) >= 8]
    if planes:
        got = [(club, t) for club, t in planes if t[6] >= 0]
        check(len(got) >= 0.98 * len(planes), "a plane line for %d of %d swings down the line (needs 98%%)" % (len(got), len(planes)))
        for club, low, high, near, far in (("driver", 47, 57, 1.2, 1.75), ("iron", 57, 68, 0.75, 1.15)):
            steep = sorted(t[6] for c, t in got if c == club)
            reach = sorted(t[7] for c, t in got if c == club)
            if len(steep) >= 20:
                middle, out = steep[len(steep) // 2], reach[len(reach) // 2]
                print("  plane line, %s: %.0f degrees up from the ground, ball %.2f torso lengths out from the hands (middle of %d)" % (club, middle, out, len(steep)))
                check(low <= middle <= high, "%s plane line %.0f degrees (expected %d to %d)" % (club, middle, low, high))
                check(near <= out <= far, "%s ball %.2f torso lengths from the hands (expected %.2f to %.2f)" % (club, out, near, far))

# Posture, down the line, is the line from hips to shoulders seen from behind the ball. Skilled
# golfers bend toward the trail side and turn open by impact, and that must not be what earns a
# "came up" remark. One camera shows side bend and turn together as the shoulders tilting, so:
# the professionals whose shoulders tilt most by impact must not be remarked on more than the
# rest, and the reading must not fall as the tilt grows. When set: remarked on in 13, 13 and 9
# of each third of 195 (least tilt to most), and the two barely related (+0.11).
tilted = [(abs(r["shoulders"][1]) - abs(r["shoulders"][0]), r["metrics"]["postureChange"]) for r in rows
          if r["view"] == "down-the-line" and r.get("shoulders") and r["metrics"].get("postureChange") is not None]
if len(tilted) >= 90:
    tilted.sort()
    third = len(tilted) // 3
    limit = -11
    least = sum(1 for _, p in tilted[:third] if p < limit)
    most = sum(1 for _, p in tilted[-third:] if p < limit)
    mt = sum(t for t, _ in tilted) / len(tilted)
    mp = sum(p for _, p in tilted) / len(tilted)
    spread = (sum((t - mt) ** 2 for t, _ in tilted) * sum((p - mp) ** 2 for _, p in tilted)) ** 0.5
    together = sum((t - mt) * (p - mp) for t, p in tilted) / spread if spread > 0 else 0
    print("  posture and side bend: remarked on in %d of %d with the least shoulder tilt by impact, %d of %d with the most; the two move together %+.2f" % (least, third, most, third, together))
    check(most <= least + 0.04 * third, "posture is not remarked on more when the shoulders tilt most (%d against %d of %d)" % (most, least, third))
    check(together >= -0.15, "the posture reading does not fall as the shoulders tilt (%+.2f, needs -0.15 or more)" % together)

# A picture that moved. When the feet seem to travel before impact, or every part of the body
# changes size together, the app says the picture moved and leaves out what is measured from
# positions (Reference.pictureMoved, pictureResized). Broadcast cameras do pan and zoom, so some
# reference clips are flagged: 18 of 585 down the line and 20 of 455 face-on when this was set.
# A change that flags many more would be throwing away good swings.
for view in ("down-the-line", "face-on"):
    seen = [r["metrics"] for r in rows if r["view"] == view and r["metrics"].get("feetMovePct") is not None]
    if len(seen) >= 100:
        moved = [m for m in seen if m["feetMovePct"] > 25 or (m.get("sizeChangePct") or 0) > 5]
        kept = [m for m in moved if m.get("headMoveImpactPct") is not None or m.get("hipDriftPct") is not None or m.get("swayPct") is not None]
        share = 100.0 * len(moved) / len(seen)
        print("  picture moved, %s: %d of %d clips (%.1f%%)" % (view, len(moved), len(seen), share))
        check(share <= 6, "%s: the picture is said to have moved in %.1f%% of reference clips (limit 6%%)" % (view, share))
        check(not kept, "%s: no head or hip position is kept from a clip whose picture moved (%d kept)" % (view, len(kept)))

# How much range mode talks. The same sessions are replayed through SessionScript, which is
# what range mode itself calls after every swing. These are good swings, so the quiet voice (the
# default) must stay mostly silent, and no line may grow long. The limits sit a little above
# what was measured when they were set, so a change that makes sessions chattier fails here.
try:
    talk = {t["name"]: t for t in json.load(open(sys.argv[1] + ".talk"))}
except FileNotFoundError:
    talk = {}
if talk:
    print("talk: what is said aloud over the professionals' sessions")
    #         setting            most swings spoken after (%), longest line (words)
    limits = {"quietFirst":      (18, 9),
              "quietReturning":  (18, 9),
              "quietOnTempo":    (16, 9),
              "everySwing":      (100, 14),
              "headphones":      (100, 22)}
    for name, (most, longest) in limits.items():
        t = talk.get(name)
        if not t or not t["swings"]:
            check(False, "no talk measured for " + name)
            continue
        spoken = 100 * t["spokenTo"] / t["swings"]
        print("  %-15s spoken after %3d of %d swings (%.0f%%), %.1f words a swing, longest line %d words"
              % (name, t["spokenTo"], t["swings"], spoken, t["words"] / t["swings"], t["longest"]))
        check(spoken <= most, "%s: spoken after %.0f%% of professional swings (limit %d%%)" % (name, spoken, most))
        check(t["longest"] <= longest, "%s: longest line %d words (limit %d)" % (name, t["longest"], longest))

# The run-through the owner reads (Docs/session-script.md) must be what the app does now.
# After a change to what the app says, copy the fresh one over it, read it, and commit it.
# Only a Linux run fails on a difference: whether a Mac prints every number the same way has
# never been seen, so there it is reported and left.
import os, platform
written, kept = sys.argv[1] + ".script.md", "Docs/session-script.md"
if os.path.exists(written):
    fresh = open(written).read().splitlines()
    saved = open(kept).read().splitlines() if os.path.exists(kept) else []
    differing = [(i + 1, a, b) for i, (a, b) in enumerate(zip(fresh, saved)) if a != b]
    same = not differing and len(fresh) == len(saved)
    if not same:
        print("session run-through differs from %s (%d lines now, %d kept)" % (kept, len(fresh), len(saved)))
        for number, now, before in differing[:8]:
            print("  line %d now:  %s\n  line %d kept: %s" % (number, now[:200], number, before[:200]))
    if platform.system() == "Linux":
        check(same, "the session run-through matches %s (copy %s over it once it has been read)" % (kept, written))
    else:
        print("session run-through %s %s (not held to it on this system)" % ("matches" if same else "differs from", kept))

print("REAL-SWING CHECK: " + ("passed" if failures == 0 else "%d FAILED" % failures))
sys.exit(0 if failures == 0 else 1)
