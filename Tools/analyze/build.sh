#!/bin/bash
# Builds the video analysis tool from the app's own source. Run from the top of this repository:
#   Tools/analyze/build.sh /tmp/analyze
# A second argument builds another tool from the same files in place of Tools/analyze/main.swift
# (the 3D check: Tools/analyze/build.sh /tmp/pose3d Tools/pose3d/main.swift).
# Used here by .github/workflows/analyze.yml and build.yml, and by the private SwingLab-videos
# repository, which holds the owner's own swing videos.
#
# The files that turn tracking into measurements come from the one list in Tools/checks.sh, so a
# new file the analysis needs cannot be forgotten here (it was once: the tool stopped building
# the day the owner's first videos arrived). Only the Apple-only files are listed below, and
# build.yml builds this tool on every Mac build so a missing one shows before a video does.
set -euo pipefail
out="${1:-/tmp/analyze}"
main="${2:-Tools/analyze/main.swift}"
measure=$(Tools/checks.sh measure-files)
xcrun swiftc -O -o "$out" $measure \
  SwingLab/Analysis/PoseExtractor.swift \
  SwingLab/Analysis/LumaReader.swift SwingLab/Analysis/ClubTracker.swift \
  SwingLab/Analysis/ClubDetector.swift \
  SwingLab/Analysis/Pose3D.swift SwingLab/Analysis/Kinematics.swift \
  SwingLab/Models/BodyModelMaths.swift SwingLab/Analysis/BodyModel3D.swift \
  SwingLab/Models/OverlayGeometry.swift SwingLab/Analysis/OverlayExport.swift \
  SwingLab/Analysis/SoundStrip.swift SwingLab/Analysis/ImpactSound.swift \
  SwingLab/Models/BallFlight.swift SwingLab/Analysis/BallFinder.swift \
  SwingLab/Analysis/SyntheticBall.swift SwingLab/Analysis/BallMeasure.swift \
  "$main"
# The second 3D body model goes beside the tool, which looks for it there.
if [ -d SwingLab/Resources/PoseLandmarks.mlpackage ]; then
  rm -rf "$out.PoseLandmarks.mlpackage"
  cp -R SwingLab/Resources/PoseLandmarks.mlpackage "$out.PoseLandmarks.mlpackage"
fi
echo "tool built: $out"
