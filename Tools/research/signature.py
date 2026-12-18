#!/usr/bin/env python3
"""What the professionals share, and what is each player's own.

Reads the real-swing check's output (one line of measurements for each reference swing:
`$CHECKS_TMP/now.jsonl`, written by Tools/checks.sh real-swings) and prints two tables:

1. Each measure's spread split into the part that differs between players and the part that
   differs between one player's own swings (players with three or more clips from the same
   camera angle). The last column is the share that belongs to the player.
2. The share of professional swings in which a plain statement held ("backswing at least
   twice as long as the downswing").

The tables in Docs/swing-knowledge.md ("What every good swing shares") came from this.
Usage: python3 Tools/research/signature.py <now.jsonl>
"""
import collections
import json
import math
import statistics as st
import sys

rows = [json.loads(line) for line in open(sys.argv[1])]
TIMING = {'backswingDuration', 'downswingDuration', 'topPauseDuration', 'tempoRatio'}
SKIP = {'addressTime', 'finishTime', 'impactTime', 'midBackswingTime', 'midDownswingTime', 'topTime',
        'version', 'detectedLeftHanded', 'findings', 'sizeChangePct', 'feetMovePct'}
VIEWS = ('down-the-line', 'face-on')


def pct(values, p):
    values = sorted(values)
    return values[min(len(values) - 1, int(p * len(values)))]


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


for view in VIEWS:
    swings = [r for r in rows if r['view'] == view and r.get('metrics')]
    keys = sorted({k for r in swings for k, v in r['metrics'].items() if number(v)} - SKIP)
    print('\n== %s: %d swings, %d players' % (view, len(swings), len({r['player'] for r in swings})))
    print('%-24s %5s %8s %17s | %7s %7s %6s %7s' % ('measure', 'n', 'middle', '10th..90th', 'between', 'within', 'share', 'players'))
    for key in keys:
        # Slow-motion clips keep the ratio but not the seconds, so they are left out of all timing.
        use = [r for r in swings if number(r['metrics'].get(key)) and not (key in TIMING and r['slow'])]
        values = [r['metrics'][key] for r in use]
        if len(values) < 50:
            continue
        by = collections.defaultdict(list)
        for r in use:
            by[r['player']].append(r['metrics'][key])
        # One wild reading must not own the sums: each value is held to the 2nd..98th percentile.
        low, high = pct(values, .02), pct(values, .98)
        groups = [[min(high, max(low, x)) for x in v] for v in by.values() if len(v) >= 3]
        total = sum(len(v) for v in groups)
        count = len(groups)
        grand = sum(sum(v) for v in groups) / total
        between = sum(len(v) * (st.mean(v) - grand) ** 2 for v in groups) / (count - 1)
        within = sum(sum((x - st.mean(v)) ** 2 for x in v) for v in groups) / (total - count)
        size = (total - sum(len(v) ** 2 for v in groups) / total) / (count - 1)
        players = max(0, (between - within) / size)
        share = players / (players + within) if players + within > 0 else 0
        print('%-24s %5d %8.2f %8.2f..%7.2f | %7.2f %7.2f %5.0f%% %7d' % (
            key, len(values), pct(values, .5), pct(values, .1), pct(values, .9),
            math.sqrt(players), math.sqrt(within), 100 * share, count))

print('\n== what nearly every professional swing does (share of swings)')


def share(view, name, holds, timing=False):
    answers = []
    for r in rows:
        if r['view'] != view or not r.get('metrics') or (timing and r['slow']):
            continue
        try:
            answers.append(bool(holds(r['metrics'])))
        except (KeyError, TypeError):
            pass
    print('%-14s %-62s %5.1f%% of %d' % (view, name, 100 * sum(answers) / len(answers), len(answers)))


D, F = VIEWS
for v in VIEWS:
    share(v, 'backswing at least twice as long as the downswing', lambda m: m['tempoRatio'] >= 2, True)
    share(v, 'backswing at least 2.5 times the downswing', lambda m: m['tempoRatio'] >= 2.5, True)
    share(v, 'downswing between 0.18 and 0.35 s', lambda m: 0.18 <= m['downswingDuration'] <= 0.35, True)
    share(v, 'head lower at impact than at address', lambda m: m['headRisePct'] < 0)
    share(v, 'head no more than 5% above its address height at impact', lambda m: m['headRisePct'] < 5)
    share(v, 'hips no more than 5% higher at impact than at address', lambda m: m['hipLiftPct'] < 5)
share(D, 'forward bend at address 20 to 40 degrees', lambda m: 20 <= m['spineAngleAddress'] <= 40)
share(D, 'forward bend at impact within 10 degrees of address', lambda m: abs(m['postureChange']) <= 10)
share(D, 'forward bend at the top within 10 degrees of address', lambda m: abs(m['spineAngleTop'] - m['spineAngleAddress']) <= 10)
share(D, 'trail knee flexed 10 degrees or more at address', lambda m: m['trailKneeFlexAddress'] >= 10)
share(D, 'hips nearer the ball at impact than at address', lambda m: m['hipDriftPct'] > 0)
share(D, 'hands come down outside the way they went up', lambda m: m['handPathShiftPct'] > 0)
share(F, 'hips nearer the target at impact than at address', lambda m: m['hipShiftImpactPct'] > 0)
share(F, 'head behind its address spot at impact', lambda m: m['headShiftImpactPct'] < 0)
share(F, 'head moved away from the target at the top', lambda m: m['headSwayTopPct'] > 0)
share(F, 'upper body tilted away from the target at impact', lambda m: m['sideTiltImpact'] > 0)
share(F, 'stance between 1.2 and 2.0 shoulder widths', lambda m: 1.2 <= m['stanceWidthRatio'] <= 2.0)
share(F, 'hips moved away from the target in the backswing', lambda m: m['swayPct'] > 0)
