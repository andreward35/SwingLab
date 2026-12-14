# Reference swing measurements

Numbers SwingLab's own body tracking and swing analysis produced on professional golf swings.
They are used to set and test the app's idea of a good swing. There is no video here.

- `poses.tar.gz`: body-joint positions for every frame of each clip, from Apple's Vision framework.
- `labels.tsv`: for each clip, the camera angle, club, and the eight hand-marked moments of the swing.
- `metrics.jsonl`: what the app's analysis measured on each swing.
- `report.txt`: a summary of the above.

## Credit

The clips and the hand-marked moments come from **GolfDB**:

> William McNally, Kanav Vats, Tyler Pinto, Chris Dulhanty, John McPhee, Alexander Wong.
> "GolfDB: A Video Database for Golf Swing Sequencing." CVPR Workshops, 2019.
> https://github.com/wmcnally/golfdb

GolfDB is licensed under Creative Commons Attribution-NonCommercial 4.0 (CC BY-NC 4.0).
`labels.tsv` is a reformatted copy of its annotations, and the other files are derived from its
clips, so all files on this branch are shared under the same licence: free to use with credit,
not for commercial use.
