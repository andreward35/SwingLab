#!/bin/bash
# Builds the video analysis tool from the app's own source. Run from the top of this repository:
#   Tools/analyze/build.sh /tmp/analyze
# Used here by .github/workflows/analyze.yml and by the private SwingLab-videos repository, which
# holds the owner's own swing videos. Keep the file list in step with what Tools/analyze/main.swift uses.
set -euo pipefail
out="${1:-/tmp/analyze}"
xcrun swiftc -O -o "$out" \
  SwingLab/Models/Pose.swift SwingLab/Models/Metrics.swift \
  SwingLab/Models/Reference.swift SwingLab/Analysis/SwingAnalyzer.swift SwingLab/Analysis/PoseExtractor.swift \
  SwingLab/Analysis/PersonPicker.swift \
  SwingLab/Analysis/LumaReader.swift SwingLab/Analysis/ClubTracker.swift \
  SwingLab/Analysis/ClubDetector.swift \
  SwingLab/Analysis/Pose3D.swift SwingLab/Analysis/Kinematics.swift \
  Tools/analyze/main.swift
echo "analysis tool built: $out"
