"""Cuts the squares the app would show the second 3D body model, and runs the model on them.

The middle step of the "app's way" check (Tools/bodymodel/applike/main.swift has the story):
the Swift tool says which pictures of each clip and which square of each; this cuts each
square out as the app does (upright, 256 pixels, a left-hander flipped side to side), runs the
model's landmark network on it, works out the square the model asks for next, looks again, and
writes down what the model said both times. The Swift tool then reads those numbers with the
app's own code, and checks this file's copy of the "next square" sums against the app's.

Runs on Linux. The clips are never kept: only the model's numbers are written.
usage: applike.py <folder of clips named <id>.mp4> <squares folder> <pose_landmarks_detector.tflite> <out folder> [mirrored]
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from ai_edge_litert.interpreter import Interpreter

clips, squares, model_path, out = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
# "mirrored": every picture flipped side to side, to go with tracking flipped the same way.
mirrored = len(sys.argv) > 5 and sys.argv[5] == "mirrored"
os.makedirs(out, exist_ok=True)

net = Interpreter(model_path=model_path)
net.allocate_tensors()
feed = net.get_input_details()[0]["index"]
# The network's answers by size: 39 points of 5 numbers in the square, 39 of 3 in metres, and
# one number for "there is a person here".
answers = {int(np.prod(d["shape"])): d["index"] for d in net.get_output_details()
           if int(np.prod(d["shape"])) in (195, 117)}
sure_at = [d["index"] for d in net.get_output_details() if d["name"] == "Identity_1"][0]
SIDE = 256.0


def find(folder, name):
    for root, _, files in os.walk(folder):
        if name in files:
            return os.path.join(root, name)
    return None


def cut(frame, square):
    """The square of the picture, upright, as 256 x 256 pixels."""
    cx, cy, size, angle = square
    # A big square is shrunk first, so that every pixel of it counts (the phone does the same
    # when it draws a picture smaller).
    shrink = size / SIDE
    if shrink > 1.5:
        k = 1.0 / shrink
        frame = cv2.resize(frame, None, fx=k, fy=k, interpolation=cv2.INTER_AREA)
        cx, cy, size = cx * k, cy * k, size * k
    c, s, k = math.cos(angle), math.sin(angle), size / SIDE
    # Square pixel (u, v), counted from pixel centres, to the picture.
    back = np.array([[k * c, -k * s, cx - 0.5 - k * c * 127.5 + k * s * 127.5],
                     [k * s, k * c, cy - 0.5 - k * s * 127.5 - k * c * 127.5]], np.float32)
    return cv2.warpAffine(frame, back, (256, 256), flags=cv2.INTER_CUBIC | cv2.WARP_INVERSE_MAP,
                          borderMode=cv2.BORDER_CONSTANT)


def look(frame, square, flipped):
    picture = cut(frame, square)
    if flipped:
        picture = picture[:, ::-1]
    rgb = cv2.cvtColor(np.ascontiguousarray(picture), cv2.COLOR_BGR2RGB).astype(np.float32) / 255
    net.set_tensor(feed, rgb[None])
    net.invoke()
    return {"square": [float(v) for v in square],
            "landmarks": [round(float(v), 4) for v in net.get_tensor(answers[195]).reshape(-1)],
            "world": [round(float(v), 5) for v in net.get_tensor(answers[117]).reshape(-1)],
            "sure": float(net.get_tensor(sure_at).reshape(-1)[0])}


def next_square(said, square, flipped):
    """The square the model asks for: BodyModelMaths.read's `next`, copied (the Swift tool
    checks every one of these against the original)."""
    cx, cy, size, angle = square
    c, s = math.cos(angle), math.sin(angle)

    def pictured(k):
        u, v = said["landmarks"][k * 5], said["landmarks"][k * 5 + 1]
        if flipped:
            u = SIDE - u
        du, dv = (u / SIDE - 0.5) * size, (v / SIDE - 0.5) * size
        return cx + du * c - dv * s, cy + du * s + dv * c

    (mx, my), (rx, ry) = pictured(33), pictured(34)
    reach = math.hypot(rx - mx, ry - my)
    if not (reach > 1 and math.isfinite(reach)):
        return None
    turn = math.pi / 2 - math.atan2(-(ry - my), rx - mx)
    while turn > math.pi:
        turn -= 2 * math.pi
    while turn < -math.pi:
        turn += 2 * math.pi
    return [mx, my, 2 * reach * 1.25, turn]


done = 0
for name in sorted(os.listdir(squares), key=lambda n: int(n.split(".")[0]) if n.split(".")[0].isdigit() else 0):
    if not name.endswith(".json"):
        continue
    clip = json.load(open(os.path.join(squares, name)))
    path = find(clips, "%d.mp4" % clip["id"]) or find(clips, "%d.mov" % clip["id"])
    if not path:
        continue
    wanted = {entry["index"]: entry for entry in clip["looks"]}
    video = cv2.VideoCapture(path)
    pairs, scale, index = [], None, 0
    last = max(wanted) if wanted else -1
    while index <= last:
        ok, frame = video.read()
        if not ok:
            break
        if index in wanted:
            if mirrored:
                frame = cv2.flip(frame, 1)
            scale = frame.shape[0] / 1000.0
            cx, cy, size, angle = wanted[index]["square"]
            first_square = [cx * scale, cy * scale, size * scale, angle]
            first = look(frame, first_square, clip["flipped"])
            pair = {"index": index, "first": first, "second": None}
            if first["sure"] > 0.5:
                own = next_square(first, first_square, clip["flipped"])
                if own:
                    pair["second"] = look(frame, own, clip["flipped"])
            pairs.append(pair)
        index += 1
    video.release()
    if scale is None:
        continue
    json.dump({"id": clip["id"], "scale": scale, "looks": pairs}, open(os.path.join(out, name), "w"))
    done += 1
    print("read clip %d: %d pictures" % (clip["id"], len(pairs)), flush=True)
print("APPLIKE: %d clips read%s" % (done, ", mirrored" if mirrored else ""))
if not done:
    sys.exit("no clip was read: the check did not run")
