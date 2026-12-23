#!/usr/bin/env python3
"""One golfer, one club, one camera spot, several swings: how much do the app's numbers move?

The honest test of any number the app shows is whether the same swing reads the same twice.
This reads the results the analysis tool writes for each clip (`metrics.json`, and where
they exist `body3d.json`, `ball.json` and `strike.json`: the folders of the private
`results` branch, or of a dress rehearsal) and prints, for each measure, every clip's value,
the middle one and the spread, beside how much one professional's own swings differ on the
reference clips (`Tools/research/signature.py`, "within"). The professionals' figure has
different clubs, camera spots, years and small broadcast pictures in it, so sharp phone
clips of one golfer from one spot should come out well under it. A measure that does not is
one the app should not judge a single swing by.

It prints numbers only: nothing about who is in the clips or where.

Usage: python3 Tools/research/same_swing.py <results folder> [clip name ...]
       (no clip names: every folder with a metrics.json)
"""
import json
import os
import statistics as st
import sys

# One professional's own spread (standard deviation) on the reference clips, by camera angle.
PROFESSIONALS_OWN = {
    'down-the-line': {
        'backswingDuration': 0.12, 'downswingDuration': 0.02, 'topPauseDuration': 0.03, 'tempoRatio': 0.49,
        'handPathShiftPct': 11.1, 'headMoveImpactPct': 5.0, 'headMoveTopPct': 4.6, 'headRisePct': 5.0,
        'hipDriftPct': 4.2, 'hipLiftPct': 3.6, 'postureChange': 2.7, 'spineAngleAddress': 3.1,
        'spineAngleImpact': 3.5, 'spineAngleTop': 3.0, 'trailKneeFlexAddress': 3.6,
    },
    'face-on': {
        'backswingDuration': 0.18, 'downswingDuration': 0.05, 'headMoveImpactPct': 7.3, 'headMoveTopPct': 8.5,
        'headRisePct': 9.3, 'headShiftImpactPct': 10.5, 'headSwayTopPct': 9.8, 'hipLiftPct': 4.1,
        'hipShiftImpactPct': 5.7, 'leadArmAngleTop': 25.2, 'sideTiltImpact': 3.3, 'stanceWidthRatio': 0.15,
        'swayPct': 5.4,
    },
}
SKIP = {'addressTime', 'finishTime', 'impactTime', 'midBackswingTime', 'midDownswingTime', 'topTime',
        'version', 'impactSoundTime', 'clubTrackQuality'}
# Shown for what they say about the clip, not about the swing.
ABOUT_THE_CLIP = ('sizeChangePct', 'feetMovePct')


def load(path):
    try:
        with open(path) as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return None


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def row(name, values, own=None):
    """One measure across the clips: each value, the middle, the spread."""
    shown = ' '.join('%8s' % ('-' if v is None else '%.2f' % v) for v in values)
    have = [v for v in values if v is not None]
    if len(have) < 2:
        return '%-26s %s' % (name, shown)
    spread = st.stdev(have)
    line = '%-26s %s | middle %8.2f  spread %6.2f  (lowest to highest %.2f)' % (
        name, shown, st.median(have), spread, max(have) - min(have))
    if own:
        line += '  professional\'s own %.2f: %s' % (own, 'under it' if spread <= own else 'OVER it, %.1f times' % (spread / own))
    return line


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    root = sys.argv[1]
    names = sys.argv[2:] or sorted(n for n in os.listdir(root) if os.path.exists(os.path.join(root, n, 'metrics.json')))
    clips = []
    for name in names:
        metrics = load(os.path.join(root, name, 'metrics.json'))
        if metrics is None:
            print('%s: no measurements (no swing found, or not measured yet)' % name)
            continue
        clips.append({'name': name, 'metrics': metrics,
                      'body': load(os.path.join(root, name, 'body3d.json')),
                      'ball': load(os.path.join(root, name, 'ball.json')),
                      'strike': load(os.path.join(root, name, 'strike.json'))})
    if len(clips) < 2:
        sys.exit('Two or more measured clips are needed to compare.')

    print('%d clips, in this order: %s' % (len(clips), ', '.join(c['name'] for c in clips)))

    # What should be the same in every clip before anything else is compared.
    face_on = [any(k in c['metrics'] for k in ('swayPct', 'stanceWidthRatio', 'sideTiltImpact')) for c in clips]
    view = 'face-on' if sum(face_on) * 2 > len(clips) else 'down-the-line'
    if len(set(face_on)) > 1:
        print('NOTE: the clips are not all from one camera angle; compare one angle at a time.')
    hands = [c['metrics'].get('detectedLeftHanded') for c in clips]
    print('read as left-handed: %s%s' % (' '.join('yes' if h else 'no' for h in hands),
                                         '' if len(set(hands)) == 1 else '   <-- NOT THE SAME IN EVERY CLIP'))
    print('a ball was struck:   %s' % ' '.join('yes' if c['metrics'].get('ballStruck') else 'no' for c in clips))
    if any(c['strike'] for c in clips):
        print('strike heard:        %s' % ' '.join(
            '-' if not c['strike'] else ('yes' if c['strike'].get('heard') else 'no') for c in clips))

    print('\n== the swing (%s; percentages are of a torso length)' % view)
    own = PROFESSIONALS_OWN[view]
    keys = sorted({k for c in clips for k, v in c['metrics'].items() if number(v)} - SKIP - set(ABOUT_THE_CLIP))
    over = []
    for key in keys:
        values = [c['metrics'].get(key) if number(c['metrics'].get(key)) else None for c in clips]
        print(row(key, values, own.get(key)))
        have = [v for v in values if v is not None]
        if key in own and len(have) >= 2 and st.stdev(have) > own[key]:
            over.append(key)
    for key in ABOUT_THE_CLIP:
        values = [c['metrics'].get(key) if number(c['metrics'].get(key)) else None for c in clips]
        if any(v is not None for v in values):
            print(row(key + ' (the clip)', values))

    # The remarks: a remark made after some of the same swings and not others sits on a limit.
    print('\n== the remarks (how many of the %d clips each was made in)' % len(clips))
    remarks = {}
    for c in clips:
        for finding in c['metrics'].get('findings') or []:
            if finding.get('severity') == 'good':
                continue
            remarks.setdefault((finding.get('title'), finding.get('severity')), []).append(c['name'])
    if not remarks:
        print('none in any clip')
    for (ident, severity), where in sorted(remarks.items(), key=lambda item: -len(item[1])):
        note = '' if len(where) == len(clips) else '   <-- not in every clip'
        print('%-36s %-8s %d of %d%s' % (ident, severity, len(where), len(clips), note))

    if any(c['body'] for c in clips):
        print('\n== the 3D figure (degrees)')
        print('shown flipped (a left-hander): %s' % ' '.join(
            '-' if not c['body'] else ('yes' if c['body'].get('flipped') else 'no') for c in clips))
        for moment in ('address', 'top', 'impact'):
            for key in ('chestTurn', 'pelvisTurn', 'forwardBend'):
                values = []
                for c in clips:
                    value = ((c['body'] or {}).get(moment) or {}).get(key)
                    values.append(value if number(value) else None)
                if any(v is not None for v in values):
                    print(row('%s at %s' % (key, moment), values))

    if any(c['ball'] for c in clips):
        print('\n== the ball (speed in metres a second, angles in degrees)')
        for key in ('speed', 'launchAngle', 'startDirection', 'curve', 'distance', 'sightings', 'misfit'):
            values = []
            for c in clips:
                value = ((c['ball'] or {}).get('launch') or {}).get(key)
                values.append(value if number(value) else None)
            if any(v is not None for v in values):
                print(row(key, values))
        print('(The ball really does differ from shot to shot, so its spread is the golfer\'s and the')
        print(' measuring\'s together. Start direction\'s spread does not depend on where the phone points.)')

    print('\n== in short')
    if over:
        print('More spread than one professional has across different days and clubs: %s.' % ', '.join(over))
        print('The app should not judge a single swing by these until that is understood.')
    else:
        print('Every measure with a professional figure moved less between these clips than one')
        print('professional\'s own swings do on the reference clips.')


if __name__ == '__main__':
    main()
