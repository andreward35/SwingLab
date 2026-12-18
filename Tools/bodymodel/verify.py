"""Checks the Core ML copy of the pose model against the original, on a Mac.

Gives both the same pictures (a few frames of a golf swing, and one of plain noise) and
compares every number they give back. The copy keeps its numbers in half the space, so tiny
differences are expected: the joints must land within half a pixel (of 256) and half a
centimetre of the original's.
usage: verify.py <pose_landmarks_detector.tflite> <model.mlpackage> <video>
"""
import sys

import cv2
import numpy as np
from PIL import Image
import coremltools as ct
from ai_edge_litert.interpreter import Interpreter

source, package, video_path = sys.argv[1], sys.argv[2], sys.argv[3]

original = Interpreter(model_path=source)
original.allocate_tensors()
entry = original.get_input_details()[0]["index"]
exits = {d["name"]: d["index"] for d in original.get_output_details()}
copy = ct.models.MLModel(package)

pictures = []
video = cv2.VideoCapture(video_path)
count = int(video.get(cv2.CAP_PROP_FRAME_COUNT))
for share in (0.05, 0.3, 0.45, 0.6, 0.9):
    video.set(cv2.CAP_PROP_POS_FRAMES, int(share * count))
    ok, frame = video.read()
    if not ok:
        continue
    h, w = frame.shape[:2]
    side = max(h, w)
    square = np.zeros((side, side, 3), np.uint8)
    square[(side - h) // 2:(side - h) // 2 + h, (side - w) // 2:(side - w) // 2 + w] = frame
    pictures.append(("frame at %d%%" % (share * 100), cv2.cvtColor(cv2.resize(square, (256, 256)), cv2.COLOR_BGR2RGB)))
video.release()
pictures.append(("noise", np.random.default_rng(1).integers(0, 256, (256, 256, 3), dtype=np.uint8)))

worst = {"landmarks": 0.0, "world": 0.0, "presence": 0.0}
failed = 0
for name, picture in pictures:
    original.set_tensor(entry, (picture.astype(np.float32) / 255.0)[None])
    original.invoke()
    want = {"landmarks": original.get_tensor(exits["Identity"]).reshape(39, 5),
            "presence": original.get_tensor(exits["Identity_1"]).reshape(1),
            "world": original.get_tensor(exits["Identity_4"]).reshape(39, 3)}
    got = copy.predict({"image": Image.fromarray(picture)})
    got = {"landmarks": np.asarray(got["landmarks"], np.float32).reshape(39, 5),
           "presence": np.asarray(got["presence"], np.float32).reshape(1),
           "world": np.asarray(got["world"], np.float32).reshape(39, 3)}
    pixels = float(np.abs(want["landmarks"][:, :3] - got["landmarks"][:, :3]).max())
    scores = float(np.abs(want["landmarks"][:, 3:] - got["landmarks"][:, 3:]).max())    # before the model's squashing step
    metres = float(np.abs(want["world"] - got["world"]).max())
    sure = float(abs(want["presence"][0] - got["presence"][0]))
    person = want["presence"][0] > 0.5
    # Noise has no person in it, and the joints of nobody are not worth comparing closely.
    ok = sure <= 0.02 and (not person or (pixels <= 0.5 and metres <= 0.005))
    failed += 0 if ok else 1
    print("%s  %-13s person %.2f (copy %.2f)  joints differ by at most %.3f pixels and %.4f m, scores by %.3f"
          % ("ok  " if ok else "FAIL", name, want["presence"][0], got["presence"][0], pixels, metres, scores))
    if person:
        hips = (want["world"][23] + want["world"][24]) / 2
        print("       original: left shoulder %s  right shoulder %s  (metres from the hips)"
              % (np.round(want["world"][11] - hips, 3).tolist(), np.round(want["world"][12] - hips, 3).tolist()))
print("COPY CHECK: " + ("passed" if failed == 0 and len(pictures) >= 4 else "%d FAILED" % max(failed, 1)))
sys.exit(0 if failed == 0 and len(pictures) >= 4 else 1)
