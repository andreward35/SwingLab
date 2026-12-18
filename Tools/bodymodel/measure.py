"""Reads a different 3D body model on the reference swings: is it better than the phone's own?

The phone's built-in 3D body model turns chest and hips as one block (Tools/pose3d, and
Docs/swing-knowledge.md, "What the phone's 3D body model can and cannot measure"), so the app
shows no chest turn. This runs Google's MediaPipe pose model (BlazePose GHUM, Apache 2.0, made to
run on a phone) over the same clips and measures the same things the same way: turn of the hip
line and the shoulder line about the vertical since address, and the bend of the spine.

What motion capture of tour players reports, to hold the numbers against: at the top, chest
turned about 90 to 105 degrees and pelvis about 45 to 55, so chest 35 to 55 more than pelvis;
at impact, pelvis about 40 open, chest about 25 to 30 open, and about 30 of side bend
(McTeigue et al. 1994; Myers et al. 2008).

Runs on Linux. The clips are never kept: only these numbers are printed.
usage: measure.py <folder of clips named <id>.mp4> <labels.tsv> <model.task> [clips per view, 0 = all] [mirrored]
"""
import math
import os
import sys

import cv2
import mediapipe as mp
from mediapipe.tasks import python as tasks
from mediapipe.tasks.python import vision

clips, labels_path, model_path = sys.argv[1], sys.argv[2], sys.argv[3]
per_view = int(sys.argv[4]) if len(sys.argv) > 4 else 0
# "mirrored": every picture flipped side to side, which is the same swing made left-handed (or
# right-handed, for the set's left-handers). A model with no favourite side reads the same turn.
mirrored = len(sys.argv) > 5 and sys.argv[5] == "mirrored"

L_SHOULDER, R_SHOULDER, L_HIP, R_HIP = 11, 12, 23, 24


def find(folder, name):
    for root, _, files in os.walk(folder):
        if name in files:
            return os.path.join(root, name)
    return None


def read(path, first, last):
    """World landmarks (metres, x across the picture, y down, z away from the camera) for
    frames first...last, or None where no body was found."""
    options = vision.PoseLandmarkerOptions(
        base_options=tasks.BaseOptions(model_asset_path=model_path),
        running_mode=vision.RunningMode.VIDEO, num_poses=1,
        min_pose_detection_confidence=0.3, min_pose_presence_confidence=0.3, min_tracking_confidence=0.3)
    out = {}
    video = cv2.VideoCapture(path)
    with vision.PoseLandmarker.create_from_options(options) as landmarker:
        index = 0
        while True:
            ok, frame = video.read()
            if not ok or index > last:
                break
            if index >= first:
                if mirrored:
                    frame = cv2.flip(frame, 1)
                # The reference clips are small (160 pixels); the model looks at 256, so give
                # it a picture at least that big.
                h, w = frame.shape[:2]
                if min(h, w) < 480:
                    scale = 480.0 / min(h, w)
                    frame = cv2.resize(frame, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_CUBIC)
                image = mp.Image(image_format=mp.ImageFormat.SRGB, data=cv2.cvtColor(frame, cv2.COLOR_BGR2RGB))
                found = landmarker.detect_for_video(image, int(index * 1000 / 30))
                if found.pose_world_landmarks:
                    out[index] = [(p.x, p.y, p.z, p.visibility) for p in found.pose_world_landmarks[0]]
            index += 1
    video.release()
    return out


def mean(frames, around, spread=1):
    """The landmarks at a moment, averaged over the pictures either side of it."""
    near = [frames[i] for i in range(around - spread, around + spread + 1) if i in frames]
    if not near:
        return None
    return [tuple(sum(f[j][k] for f in near) / len(near) for k in range(4)) for j in range(len(near[0]))]


def line(pose, a, b):
    return (pose[b][0] - pose[a][0], pose[b][2] - pose[a][2])       # across and away: seen from above


def turn(pose, start, a, b):
    """Degrees the line from joint a to joint b has turned, seen from above, since address."""
    (x0, z0), (x1, z1) = line(start, a, b), line(pose, a, b)
    return math.degrees(math.atan2(x0 * z1 - z0 * x1, x0 * x1 + z0 * z1))


def bends(pose, start):
    """Forward and sideways bend of the spine, in degrees, against the hip line at address."""
    ux, uz = line(start, L_HIP, R_HIP)
    size = math.hypot(ux, uz) or 1
    ux, uz = ux / size, uz / size
    mid = lambda p, a, b: tuple((p[a][k] + p[b][k]) / 2 for k in range(3))
    hips, chest = mid(pose, L_HIP, R_HIP), mid(pose, L_SHOULDER, R_SHOULDER)
    sx, sy, sz = chest[0] - hips[0], -(chest[1] - hips[1]), chest[2] - hips[2]      # y up
    side = sx * ux + sz * uz
    forward = sx * -uz + sz * ux
    return math.degrees(math.atan2(forward, sy)), math.degrees(math.atan2(side, sy))


rows = []
for text in open(labels_path).read().split("\n")[1:]:
    cells = text.split("\t")
    if len(cells) >= 7:
        rows.append(cells)

names = ["id", "view", "found", "addressBend", "topPelvis", "topChest", "topDifference", "topBend", "topSide",
         "impactPelvis", "impactChest", "impactDifference", "impactBend", "impactSide", "jitter"]
print("ROWBM\t" + "\t".join(names))
# The same clips the phone's own model was read on (Tools/pose3d): spread evenly through the set.
chosen = []
for view in ("down-the-line", "face-on"):
    every = [(cells, find(clips, cells[0] + ".mp4")) for cells in rows if cells[1] == view]
    every = [(cells, path) for cells, path in every if path]
    if per_view and len(every) > per_view:
        every = [every[k * len(every) // per_view] for k in range(per_view)]
    chosen += every
for cells, path in chosen:
    clip, view = cells[0], cells[1]
    events = [int(v) for v in cells[6].split(",")]
    address, top, impact = events[0], events[3], events[5]
    frames = read(path, max(0, address - 2), impact + 2)
    start, at_top, at_impact = mean(frames, address), mean(frames, top), mean(frames, impact)
    row = {"id": clip, "view": view, "found": "%d of %d" % (len(frames), impact + 2 - max(0, address - 2) + 1)}
    if start and at_top:
        # Turning away from the target counts as positive, whichever way the golfer faces.
        sign = -1 if turn(at_top, start, L_SHOULDER, R_SHOULDER) < 0 else 1
        bend0, _ = bends(start, start)
        lean = -1 if bend0 < 0 else 1
        row["addressBend"] = bend0 * lean
        for name, pose in (("top", at_top), ("impact", at_impact)):
            if pose is None:
                continue
            pelvis = turn(pose, start, L_HIP, R_HIP) * sign
            chest = turn(pose, start, L_SHOULDER, R_SHOULDER) * sign
            forward, side = bends(pose, start)
            row[name + "Pelvis"], row[name + "Chest"], row[name + "Difference"] = pelvis, chest, chest - pelvis
            row[name + "Bend"], row[name + "Side"] = forward * lean, abs(side)
        # How much the chest turn jumps about from one picture to the next.
        series = [turn(frames[i], start, L_SHOULDER, R_SHOULDER) for i in sorted(frames)]
        jumps = sorted(abs(series[i + 1] - 2 * series[i] + series[i - 1]) for i in range(1, len(series) - 1))
        if jumps:
            row["jitter"] = jumps[len(jumps) // 2]
    rows_out = [("%.1f" % row[n] if isinstance(row.get(n), float) else str(row.get(n, ""))) for n in names]
    print("ROWBM\t" + "\t".join(rows_out), flush=True)
