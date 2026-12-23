# What makes a good golf swing, and what ruins it

This is SwingLab's working knowledge of the golf swing. It has two sources, and the difference
matters:

- **Measured**: numbers the app's own body tracking produced on GolfDB, a public research set of
  professional swings (see "Where the numbers come from"). These are marked *measured*.
- **Taught**: what golf instruction broadly agrees on. Nothing in this repository has tested these
  claims; they are here so the app's wording and priorities make sense.

**How well each taught claim is supported.** In December 2026 the taught claims were checked
against published golf research (`Docs/evidence-review.md`; searches only, no full paper could
be opened, so treat the grades as a first pass). A second review, of what good swings share
whatever their style (`Docs/swing-fundamentals.md`), could check papers' abstracts and some
full texts; its conclusions are in "What every good swing shares, and what is the golfer's
own" below. Each taught claim below now carries a grade:

- **Well supported**: measured, published and repeated.
- **Partly supported**: measured, but thinly, or true on average and not for everyone.
- **Disputed**: published measurements point against it or disagree with each other.
- **Unsupported**: no published test was found. It is coaching convention, which can still be
  right, but nobody has shown it.

The short of it: research backs the descriptions of what good players do far better than the
explanations of why a ball missed or the drills that are meant to fix it. The app's wording
follows that (see "How the wording follows the evidence").

All descriptions are for a right-handed golfer. "Lead" is the side nearer the target (left for a
right-hander), "trail" is the other.

## The short version

A good swing is one that returns the club to the ball the same way every time, with speed.
Professionals look very different from each other and still do that. What they share is less a
set of positions than a few things that stay constant:

1. **They set up the same way every time**, bent forward from the hips with a fairly straight
   back. *Disputed as "one right posture"*: studies disagree on how much good players bend, and
   one research group finds setup more repeatable in low handicappers while others find body
   positions vary as much in good players as in poor ones.
2. **They turn around a centre that moves the same way each time.** The hips turn more than they
   slide; the head sinks a little rather than lifting. *"A still head" and "no move off the
   ball" are disputed*: skilled heads move and skilled hips drift a few centimetres away from
   the target and come back. What repeats is the pattern.
3. **Seen from behind the ball they look as if they keep their forward bend.** *Disputed as
   literally true*: by impact the pelvis has tucked under and the trunk bends sideways, and
   rising through the lead leg goes with more speed. Only movement of the hips toward the ball
   is plausibly what good players avoid (*partly supported at best*).
4. **The downswing starts from the ground.** Pressure moves toward the target first, then hips,
   chest, arms and club follow, each faster than the last. *Partly supported on average*: a
   sizeable minority of golfers at every level, professionals included, move pressure back
   toward the trail foot through impact, and neither style is an error.
5. **Their rhythm repeats.** The backswing takes about three to four times as long as the
   downswing, and for any one player that ratio barely changes. *Partly supported.* That a
   quick backswing is a fault is *unsupported*: where measured, better golfers are quicker.
6. **They finish in balance**, facing the target. *Unsupported (untested).*
7. **They deliver the club to the ball the same way each time.** *Well supported*, and the one
   thing on this list a body-tracking camera cannot see.

What coaches say ruins a swing is the opposite of one of these: a changing setup, a slide
instead of a turn, standing up through the ball, starting down with the shoulders and arms, a
changing rhythm, or falling backward at the finish. No published study was found that ties any
of those body movements to a particular miss (*unsupported*).

## What every good swing shares, and what is the golfer's own

The owner asked what the core of a good swing is whatever the style, so that the app's
direction applies to anybody. The full answer, with its sources and how far each was
checked, is `Docs/swing-fundamentals.md` (18 December 2026). This is what the app takes
from it.

**Good swings differ almost everywhere except where the club meets the ball.** What marks a
good golfer is speed and sameness: the club delivered fast enough and the same way every
time. Sorted by how well each is supported:

| What good swings share | How well supported | Can one phone see it? |
|---|---|---|
| Enough club head speed; a face pointing close to where the club travels; a strike near the middle of the face | *Well supported* | No |
| The same delivery of the club every time (every delivery measure is steadier in better golfers) | *Well supported* | No: only the body's and the hands' sameness |
| Ball before ground with an iron | Taught by every system, thinly measured | No, least of all on a mat |
| A hard push on the ground, pressure moving toward the target early in the downswing | *Well supported*, for speed only | No; hips toward the target, face-on, is a stand-in |
| The body may vary while hands and club narrow toward impact | Measured in skilled golfers | Partly: the hands |
| A backswing much longer than the downswing, in the golfer's own steady rhythm | *Measured* by the app; published work thin | Yes: the camera's best measurement |
| Posture inside a broad fence, head not rising | *Measured* by the app; published work thin | Yes, in the flat of the picture |
| The same set-up each time, and a grip that does not leave the face open | Thinly measured (the only experiments on one golfer) | Partly: posture and distance from the ball |

**What is the golfer's own (style), and so never a fault by itself:** the shape and length of
the backswing, the plane, how far the chest winds against the hips at the top (not linked
with speed among good players), when and how the wrists release (four measured styles, the
same speed), how pressure moves through impact (a third of golfers at every level move it
back toward the trail foot), the strict order in which the body's parts reach top speed
(true of the group, not shown for each golfer), a lead arm that is not straight, grip
style, and tempo as a number.

### Measured: most of a professional's swing is a personal signature

*Measured* (`Tools/research/signature.py` over the real-swing check's measurements; players
with three or more clips from one camera angle). Each measure's spread among the
professionals is split into the part that differs between players and the part that differs
between one player's own swings. Down the line (percentages are of a torso length):

| Measure | Middle professional | 10th to 90th | One player's own spread | Share that is the player's own |
|---|---|---|---|---|
| Backswing time | 0.83 s | 0.67 to 1.17 | 0.12 s | 82% |
| Forward bend at impact | 26° | 17 to 36 | 3.5° | 76% |
| Forward bend at the top | 26° | 18 to 33 | 3.0° | 74% |
| Posture change, address to impact | 3° more upright | 10 more upright to 4 more bent | 2.7° | 73% |
| Tempo ratio | 3.3 | 2.6 to 4.7 | 0.5 | 72% |
| Head lower at impact | 16% | 4 to 28 | 5% | 69% |
| Forward bend at address | 29° | 22 to 36 | 3.1° | 68% |
| Trail knee flex at address | 23° | 15 to 33 | 3.6° | 68% |
| Downswing time | 0.26 s | 0.21 to 0.31 | 0.02 s | 66% |
| Pause at the top | 0.16 s | 0.11 to 0.23 | 0.03 s | 64% |
| Hips toward the ball | 1% | 8 away to 10 toward | 4% | 59% |
| Hands coming down outside | 9% | 11 inside to 31 outside | 11% | 52% |

So the professionals' range is wide because it is many different repeatable swings side by
side, not because each professional wanders across it. **A golfer inside the range but
wandering is less like a professional than one outside it who repeats.** "One player's own
spread" has different clubs, camera spots, years and the tracking's own noise inside it, so
it is the most a professional varies, not how much. Face-on the player's share is lower
(20 to 67%), more likely because those crowded pictures track worse than because style
matters less; lead-arm angle (20%) and the pause at the top (9%) are mostly noise there.

### Measured: the short list nearly every professional swing shares

| Nearly every professional swing… | View | Share of swings |
|---|---|---|
| has a backswing at least twice as long as the downswing | Down the line | 99.7% of 310 |
| has a backswing at least two and a half times the downswing | Down the line | 93.9% of 310 |
| has a downswing of 0.18 to 0.35 s | Down the line | 96.5% of 310 |
| is bent forward 20 to 40° at address | Down the line | 93.0% of 585 |
| keeps that bend within 10° at the top / at impact | Down the line | 94.4% / 90.4% of 585 |
| has the knees flexed at address | Down the line | 97.6% of 585 |
| has the head no more than 5% of a torso length above its address height at impact | Down the line | 98.9% of 567 |
| has the hips nearer the target at impact than at address | Face-on | 95.6% of 435 |
| has the upper body tilted away from the target at impact | Face-on | 98.7% of 454 |

And what is **not** shared, so not a fundamental: hips nearer the ball at impact (58% of
swings, the rest farther away); hands coming down outside the way they went up (73%); the
head behind its address spot at impact (75%); hips moving away from the target going back
(85%). Each shared item is a fence almost no professional breaks. None says where inside
the fence to stand, and no study shows that moving an amateur inside one improves the ball.

### What follows for the app's direction

1. **Two yardsticks with two jobs.** The golfer's own usual measures the thing that
   separates skill levels, sameness. The professionals' range is useful only at its far
   edge, as a fence round the few habits almost nobody breaks. The limits already sit at
   that edge (`Reference.swift`); the session summary already describes a "tendency".
2. **What the app can honestly speak about:** rhythm (was it your usual; was the backswing
   clearly the longer), set-up sameness, posture staying inside the fence with the head not
   rising, and, face-on only, finishing nearer the target and leaning away from it at
   impact.
3. **Describe, never judge:** tempo as a number, backswing length, the pause, which side
   of the backswing path the hands come down, the plane line, sideways head movement, the
   move away from the target going back, stance width, lead-arm bend, turn at the top
   ("about"), and rising through the lead side before impact (the visible trace of the
   push on the ground that goes with speed).
4. **Say what is unseen, not that it is unremarkable:** face, path, strike, ground contact,
   club head speed, pressure under the feet, the order of the body's parts, the wrists.
   These are the best-supported fundamentals, and "My miss is…" already leads with them.
5. **One pointer at a time, about the club, the ground or the ball.** A cue about a body
   part was the worst option, or no better than none, in both full-swing experiments. So
   the drill for hands coming down outside is worded about the club head's path (it used
   to name the trail elbow, the very cue that did worst in the study of changing path). The
   gain from the outward cue is modest or nil once publishing bias is allowed for. For an
   established golfer two small putting studies found saying nothing did best, which fits
   the quiet default; a beginner did better with any single cue than with none.
6. **Not built, worth building:** the only published links between what a golfer does and
   what the club delivers are within one golfer. Letting the golfer mark a swing as a good
   one or a poor one, and showing what differed between their own marked swings from one
   session and camera spot, would bring the ball into the record without pretending to
   measure it. It is an idea drawn from the review, not a tested design.
7. **No left-hander was measured in any of 92 studies of body movement**, and none in the
   studies of instruction. Impact physics mirrors exactly; that body movement mirrors is
   an untested assumption. The owner's own record is the best yardstick there is.
8. **Nothing proves an app of this kind improves anybody.** No controlled trial of pose-
   based or AI swing feedback was found. Promise nothing about how fast a change comes.

## The swing, stage by stage

### Setup (address)

*Taught. Unsupported as a list (no trial of setup advice was found); the grip and clubface
line rests on ball-flight physics, which is well supported.* Coaches say most faults start
here, before the club moves.

- **Posture**: bend forward from the hips, not the waist; back fairly straight; knees slightly
  flexed; arms hanging under the shoulders; weight over the middle of the feet.
- **Stance**: about shoulder width for irons, wider for the driver.
- **Ball position**: off the lead heel for the driver, moving back toward the middle for shorter
  clubs.
- **Alignment**: feet, hips and shoulders parallel to the target line.
- **Grip**: in the fingers, hands working together. The grip controls the clubface more than
  anything else does. SwingLab cannot see it.

### Backswing

*Taught. Disputed where it says "without moving off the ball" or "head centred": skilled
golfers drift a little away from the target and their heads move. The rest is unsupported
(untested), and elite players differ from each other most in the backswing.* The job of the
backswing is to turn and load without sliding off the ball.

- Shoulders turn roughly 90 degrees, hips about half that.
- The hips turn inside the trail foot. They do not slide away from the target.
- The trail knee keeps some flex. The lead arm stays fairly straight (see the measured note on
  this below: the camera reads it as more bent than it is).
- Forward bend from address is kept. The head stays roughly centred.

### Transition and downswing

*Taught. The order of movement and the early move of pressure toward the target are partly
supported (measured for clubhead speed, on average). The club dropping behind the hands rests
on one simulation and a sensor maker's data. "Forward bend is kept" is disputed as literally
true.* Coaches say this is where good and poor swings differ most.

- The lower body starts toward the target while the club is still finishing the backswing.
- Order of movement: hips, then chest, then arms, then club. Each reaches its top speed later than
  the one before.
- The club flattens slightly ("shallows") as it starts down and approaches the ball from inside
  the target line.
- The angle between lead arm and club is kept until late, then released through the ball.
- Forward bend is still kept. The hips stay back from the ball.

### Impact

*Taught. "Most of the weight on the lead foot" is partly supported on average and disputed as
a rule (two pressure styles exist at every level). The rest is unsupported (untested).* With
an iron: hands slightly ahead of the ball, most of the weight on the lead foot,
hips turned open to the target, head level with or behind the ball, ball struck before the ground.
With a driver the head stays further behind the ball and the club is travelling slightly upward.

### Finish

*Taught. Unsupported (untested).* Chest facing the target, nearly all the weight on the lead foot, trail foot up on its
toe, and balanced enough to hold the pose. A finish you cannot hold usually means something
earlier went wrong.

## What ruins it

Each fault below lists what it is, what coaches commonly say it does to the shot (*taught*),
how well research supports that, and whether SwingLab measures it. The "what coaches link it
with" column is never shown to the golfer as a fact: the app says "coaches commonly link this
with…".

| Fault | What happens | What coaches link it with | Evidence | Does SwingLab measure it? |
|---|---|---|---|---|
| **Early extension** | Hips move toward the ball in the downswing; the body stands up | Blocks, hooks, thin shots; arms get trapped | The description: partly supported at best. The shot results: unsupported (the same move is blamed for opposite misses) | Yes, down the line: hips toward ball |
| **Loss of posture** | Forward bend is lost before impact | Thin and topped shots, uneven contact | "Professionals hold their bend": disputed. The shot results: unsupported | Yes, down the line: posture change |
| **Head lifting** | Head rises before impact ("looking up") | Thin and topped shots | Unsupported. Measured only as a difference from the professionals, who almost never rise | Yes, down the line: head rise |
| **Dipping** | Head drops a long way in the downswing | Fat shots (ground first) | Unsupported | Yes, down the line: head rise, when far below the professional range (watch only) |
| **Sway** | Hips slide away from the target going back instead of turning | Fat and thin shots; hard to get back to the ball | "Good players don't move off the ball": disputed. The shot results: unsupported (the one faint signal is this project's own look at CaddieSet, below) | Yes, face-on: sway |
| **Hips staying back** (taught as "hanging back") | Hips no closer to the target at impact than at address | Fat shots, weak high shots | On average partly supported; as a rule for everyone disputed (a second pressure style is normal). The shot results: unsupported. A camera cannot see weight | Yes, face-on: hips toward the target at impact (watch only, worded about the hips) |
| **Head sliding forward** | Head moves toward the target ahead of the ball | Steep, glancing contact | Unsupported | Yes, face-on: head shift at impact |
| **Over the top** | Downswing starts with shoulders and arms; club comes down steep and from outside | Slices and pulls | The club half (face open to path curves the ball) is well supported. The body half is partly supported at best, and the hands' path explains only about a third of the club's | Partly, down the line: hand path (only a large shift is flagged) and club steepening (experimental) |
| **Changing tempo** | Rhythm differs from swing to swing | Everything, unpredictably | Tempo as the golfer's own: partly supported. A quick backswing as a fault: unsupported | Yes: tempo against the golfer's own usual, and its swing-to-swing spread. Never marked down against the professionals |
| **Reverse pivot** | Upper body leans toward the target at the top | Weak contact | Unsupported (no link from swing technique to back pain was found either) | Partly, face-on: head sway at the top |
| **Casting** | Wrist angle thrown away from the top | Lost distance, fat shots | Not reviewed | No. Needs reliable club tracking |
| **Scooping / flipping** | Hands behind the ball at impact, wrists flick | High weak shots, thin shots | Not reviewed | No |
| **Chicken wing** | Lead elbow bends and pulls away after impact | Weak slices | Not reviewed | No |
| **Open or closed clubface, poor grip** | Face not square to the club's path at impact | Slices, hooks | Well supported: the face and the path decide where the ball starts and curves | No. The face is too small and fast for a phone camera |

Things a camera on a tripod cannot judge at all: grip pressure, where on the face the ball was
struck, and the ball's flight. Those need the golfer's own eyes or a launch monitor.

## What the professionals actually measure

*Measured.* SwingLab's own tracking and analysis, run on 1,046 GolfDB swings (585 down the line,
461 face-on). Percentages are of torso length (shoulders to hips), which is how the app sizes
every movement so that distance from the camera doesn't matter. "Nearly all" means 19 in 20.

### Both camera angles

| Measurement | Middle professional | Nearly all are between | SwingLab says "watch" | SwingLab says "fault" |
|---|---|---|---|---|
| Tempo (backswing time ÷ downswing time) | 3.3 | 2.4 and 5.3 | never: described as quicker or slower than tour players under 2.4 or over 5.5, and judged only against the golfer's own usual | never |
| Head travel, address to impact | 21% | 9% and 35% | over 38% | never (a moving head is not a fault; lifting is graded below) |

| Pause at the top, share of the swing | 14% | 7% and 22% | not judged | not judged |

In real time the whole swing, takeaway to impact, takes the middle half of professionals 1.0 to
1.3 seconds, and the downswing 0.2 to 0.3 seconds. The pause at the top (the hands staying within
a tenth of a torso length of their highest point) is 0.13 to 0.19 seconds for the middle half.

### Down the line

| Measurement | Middle professional | Nearly all are between | "Watch" | "Fault" |
|---|---|---|---|---|
| Forward bend at address | 29° | 20° and 38° | under 20° or over 42° | never |
| Forward bend at impact minus address | −3° | −11° and +6° | below −11° | below −16° |
| Hips toward the ball by impact | +1% | −11% and +14% | over 12% | over 20% |
| Head higher (+) or lower (−) at impact | −16% | −32% and +1% | over +5%, or below −36% | over +12% |
| Hands coming down outside (+) their backswing path | +9% | −24% and +41% | over 40% | never |

Forward bend depends on the club: about 28° with a driver and 34° with an iron.

### Face-on

| Measurement | Middle professional | Nearly all are between | "Watch" | "Fault" |
|---|---|---|---|---|
| Hips sliding away from the target by the top (sway) | 6% | −7% and +19% | over 18% | over 28% |
| Hips toward the target at impact | 15% | 0% and 26% | under 0% | never |
| Head toward the target at impact | −10% | −31% and +14% | over 15% | never |
| Upper body leaning away from the target at impact | 16° | 7° and 23° | not judged | not judged |
| Stance width ÷ shoulder width | 1.6 (driver), 1.3 (iron) | 1.2 and 2.0 | not judged | not judged |

### What these numbers taught us

1. **A professional's head does not stay still. It sinks.** By impact the middle professional's
   head is 16% of a torso length lower than at address, and only 1 in 20 finishes higher than
   they started. The app used to count all head movement as bad and so criticised three in four
   tour players. It now grades a head that *rises*; one that travels unusually far or sinks
   unusually far is something to watch at most, since research disputes that a still head marks
   a good swing.
2. **"3 to 1" tempo is a centre, not a rule.** Professionals range from about 2.4 to 5.3. What
   they share is repeatability: the same player's tempo varies about a third as much from swing
   to swing as tempo varies between players.
3. **Good players lose a little posture.** The middle professional is 3° more upright at impact
   than at address, seen from behind the ball. Losing more than about 11° is rare. Their turn
   alone accounts for about that much ("Posture and side bend" below).
4. **Hips barely move toward the ball.** The middle professional's hips are within 1% of where
   they started. That makes early extension one of the clearest differences to look for.
5. **Good players do shift a little off the ball, then well past it.** Hips drift about 6% away
   from the target going back, and are 15% toward the target by impact. Almost none are behind
   their starting point at impact.
6. **The head stays back.** Face-on, the middle professional's head is 10% *behind* where it
   started at impact.
7. **One camera cannot judge a straight lead arm.** The lead arm at the top measures 129° on the
   middle professional (180° would be straight), because an arm pointing toward or away from the
   lens looks bent. The app measures it but no longer criticises it.

8. **Professionals' hands come down outside their backswing path too.** The middle professional
   is 9% of a torso length outside, and one in four is over 20%. "Over the top" therefore cannot
   be read off the hands alone unless the shift is very large; the club matters, and club
   tracking is still experimental. The app flags only what is beyond nearly all professionals.
9. **The pause at the top is personal, like tempo.** It differs about twice as much between
   players as it does between one player's swings. Nothing in the data says a short or long
   pause is better, so the app shows it and does not judge it.

### How far to trust one swing's numbers

- **Finding the swing.** Down the line the app finds the swing and agrees with the hand-marked
  top and impact on 99% of clips. Face-on it is 94%; most misses are clips with several people
  in the picture, or where the tracker loses a wrist in these small pictures.
- **Tempo** on one swing differs from the hand-marked value by about 14% for the middle swing.
  Two people marking the same swing differ by about 7%, so some of that is the marking. Read
  tempo to the nearest half (3.0, 3.5, 4.0), and trust a session's middle value over one swing.
- **Hand path.** The same professional's reading varies by about 10% from clip to clip, so one
  swing means little; the limit is far enough out to allow for that.
- **Positions.** The same professional's readings vary swing to swing by about 2° for forward
  bend, 2.5° for posture change and 4% for hips and head. Differences smaller than that between
  two swings are noise.

### How big a fault has to be before the app says so

Every reference swing is a good one, so none of them shows whether the app would notice a bad
one. The nearest test without amateur video: take each professional's tracked swing, add a
fault of known size to the joints (the pelvis moved toward the ball through the downswing, the
chest turned upright about the hips, and so on) and run the same analysis again. Sizes are % of
torso length (shoulders to hips, about half a metre, so 10% is about 5 cm) or degrees.

| Fault added to a professional's swing | The reading moves by | Remarked on in half the swings at | In nine of ten at |
|---|---|---|---|
| Hips toward the ball by impact (early extension) | 96% of what was added | 11% (6 cm) | 22% (11 cm) |
| Standing up out of posture by impact | 95% | 9 degrees | 17 degrees |
| Hips sliding away from the target going back (sway, face-on) | 97% | 12% (6 cm) | 24% (12 cm) |
| Hips left behind at impact (hanging back, face-on) | 95% | 16% (8 cm) | 26% (13 cm) |
| Hands outside their backswing path coming down (over the top) | 87% | 36% (18 cm) | 60% (30 cm) |
| Head lifting by impact | 95% | 23% (11 cm) | more than 35% |
| Head moving toward the target by impact (face-on) | 95% | 28% (14 cm) | more than 35% |

Tempo was tested by making the backswing of each real-time swing take longer or shorter, so
the true ratio is known. Down the line: a true 1.8 to 1 reads as quicker than the tour range
(under 2.4) in 93% of swings and 2.1 in 78%; at the edge itself (2.4) it is a coin toss, as it
must be. A true 6.5 to 1 reads as slower than the range in 56% and 7.5 in 73%; the app reads
slow backswings about a tenth low. (Since the evidence review, being outside the range is
described and no longer marked down.)

What this says:

- **The measuring works.** The reading follows the body almost one for one, the swing is still
  found and timed right with the fault in it, and nothing in the cleaning-up of the tracking
  smooths a fault away.
- **Small faults are let through on purpose.** The limits sit at the outer edge of what
  professionals do, so the fault has to carry the reading from the middle professional to
  beyond nearly all of them. A fault half that size is remarked on about half the time on any
  one swing. That is the price of not criticising good swings, and the reason the app compares
  a swing with the golfer's own usual: a change of a few percent shows there long before it
  crosses a limit.
- **The head and the hand path are the blunt ones.** Professionals' heads sink 16% on the way
  down, so "lifting" is only said when the head finishes higher than it started: the table adds
  the lift to a head that was sinking. The hand path has no fault level at all (see above).
- **Which way the golfer faces** used to be read from the hands going back, and three clips of
  a left-handed professional with a very upright backswing were read as right-handed, which
  turned his forward bend into "upright at address (-27 degrees)". Down the line it is now read
  from the lean toward the ball at address (12 degrees or more), with the hands as the fallback.
  The seven left-handers in the reference set now read left-handed in 26 of 27 clips, and 2 of
  1,009 clips of everybody else do (both face-on swings that are also mistimed).

What it does not say: a professional's swing with one thing moved is not an amateur's swing,
where several things are off at once and the tracking may behave differently. And the sizes
are what the tracker saw, added to what the tracker saw: they say nothing about how well the
tracker follows a real hip or a real head.

### A whole session is held to tighter limits

A fault half the size in the table is missed on about half the swings, but it shows in the
middle swing of a session, which one odd swing cannot move. So the session summary holds that
middle swing to a second, tighter set of limits (`Reference.swift`, "Session limits"): the
line nine in ten professionals' own averages stay inside. It needs five measured swings, and what it reports is a
"tendency" ("Hips tend toward the ball"), never a fault, and only in the summary: nothing is
said during the session.

| Measurement | One swing remarked on beyond | Session's middle swing named a tendency beyond |
|---|---|---|
| Hips toward the ball | 12% | 10% |
| Posture lost by impact | 11 degrees | 9.5 degrees |
| Head travel | 38% | 32% |
| Hand path outside | 40% | 28% |
| Sway going back (face-on) | 18% | 13% |
| Hips toward the target at impact (face-on) | less than 0% | less than 8% |

Tempo has no tendency: where a tempo sits against the professionals is never the thing to work
on (see below).

How much it helps is uneven, and less than one might hope. Professionals genuinely differ from
each other about as much as one player differs from swing to swing, so their session averages
spread nearly as wide as their single swings. Adding a fault to every clip of each professional
with five or more clips from one angle (34 down the line, 28 face-on), the size needed before
the summary says anything, for nine of ten of them:

| Fault | One swing (nine in ten) | A session (nine in ten players) |
|---|---|---|
| Sway going back | 24% | 12% |
| Hanging back at impact | 26% | 15% |
| Hand path outside | 60% | 40% |
| Hips toward the ball | 22% | 20% |
| Standing up out of posture | 17 degrees | 16 degrees |

So the session limits roughly halve the size needed for the two face-on faults, help the hand
path, and barely help hips and posture. For those two the golfer's own usual remains the more
sensitive measure.

What it costs: treating each of those 62 groups of clips as a professional's practice session,
7 (11%) are told of a tendency and nothing worse, never more than three for any one measurement.
Three (5%) lead with a repeating body fault under the older rule (off in at least half the
swings). Every build checks these shares.

Tempo is the exception, because it is each golfer's own. Under the same rules thirteen of the
62 would have been told about tempo, and for ten of them the readings were right and steady:
players known for an unusually slow or quick backswing, which the hand-marked moments confirm.
Telling them so after every session is noise. So a session's tempo that is outside the
professionals' range but steady (swing-to-swing spread under 18% of its middle value; three in
four professionals' sets of clips vary less than 16%) is called the golfer's own rhythm: its
line says so and one sentence explains it, but it is never the headline. What can still lead
is a tempo that is outside the range on at least half the swings and not steady, and then the
summary says "Tempo kept changing" and gives the range it ran over: the changing is what to
work on, never the number, quick or slow. Three of the 62 (5%)
lead with tempo that way, two of them mistimed face-on swings.

One swing needs a wider limit than a session, because one tempo reading is only good to about
15%. Against each professional's own middle value, 16% of their single swings down the line
read more than 18% away and 8% more than 25% away (face-on: 27% and 17%). So a single swing is
called "off your usual rhythm" only beyond a quarter of the golfer's usual
(`Reference.tempoOffUsual`), and the quiet voice says it only to a golfer who chose tempo as
the thing to work on. Written out in `Docs/session-script.md`.

### Left-handers

The owner is left-handed, and only 27 of the 1,046 reference swings are a left-hander's. A
left-handed swing is a right-handed one seen in a mirror, so every reference clip is measured a
second time as its mirror image (joints flipped left to right, left and right names swapped).
That gives 1,040 left-handed swings with a known right answer: the same as the original.

What it found, and what was changed:

- **Timing differed slightly.** Half the mirrored swings started a few hundredths of a second
  earlier or later, which moved tempo by up to 0.2. The cause was picking the "middle" of an
  even-sized list by taking the upper of the two middle values, which is the other one in a
  mirror. It now takes halfway between them, and a mirrored swing measures exactly the same.
- **Face-on, the Left-handed switch decided about one swing in twenty-five.** Which way a
  face-on golfer faces was read from where the hands are at the top compared with address. In
  19 of 455 clips the hands finish hidden behind the head, back above where they started, so
  the app fell back on the switch; a left-hander who had not set it had sway and weight shift
  measured backwards and was told they had hung back at impact. The farthest the hands reach to the
  side on the way to the top is now used when the top itself says nothing: 454 of 455 read
  correctly with the switch off, and the one face-on clip of a left-handed professional that
  used to read right-handed now reads left-handed (27 of 27).
- **Everything else was already even-handed**: the measurements, the remarks, what range mode
  spots, following the golfer among other people, and what an added fault does.

The wording was checked the same way: no remark, drill or spoken pointer names a side. They say
"trail hip", "lead arm", "toward the target", "curves away", which read correctly for both.

Every build now runs the mirror images and fails if a left-handed copy is measured or remarked
on differently from its original, and the Swift tests walk each common fault through
right-handed and left-handed (`Tools/swifttest/main.swift`, "A left-hander's walk-through").

Not shown by any of this: a mirror image is a perfect left-hander. Apple's body tracking was
never run on mirrored video, so if the tracker itself follows a left-hander's body less well,
this test cannot see it. The 27 real left-handed clips track and time as well as the rest, but
that is a small sample.

### Posture and side bend

The evidence review asked that the "came up" remark never fire on side bend, which skilled
golfers add plenty of by impact. Posture, down the line, is the line from hips to shoulders as
a camera behind the ball sees it, so the question is what side bend does to that line.

- **By geometry, it cannot.** With the chest turned open toward the target, bending toward the
  trail side carries the shoulders toward the ball, so the line looks more bent, never more
  upright. The Swift tests hold this for 20 to 40 degrees of forward bend, up to 50 degrees
  open and up to 40 degrees of side bend. Turn alone does tip the line a little upright (about
  3 degrees at 30 open, 8 at 45), which is about what the middle professional shows, and it
  does not reach the 11-degree limit until past 50 degrees with no side bend at all.
- **On the professionals, it does not.** One camera sees side bend and turn together as the
  shoulders tilting. Of the 585 swings down the line, 35 (6%) get a posture remark: 13 of the
  195 whose shoulders tilt least by impact, 13 of the middle 195 and 9 of the 195 who tilt
  most. The reading and the tilt are barely related (+0.11). What the reading does go with is
  the hips moving toward the ball (-0.48): the remarked professionals' hips finish 5% toward
  the ball against 1%, and their heads sink half as far. The real-swing check holds both.
- **The opposite can happen.** Side bend and turn can stand in for forward bend that has gone:
  10 degrees of forward bend lost, with 25 of side bend and the chest 35 open, reads as held.
  So "Posture held" means the line looked held from behind the ball, not that the spine kept
  its bend, and the wording now says "seen from behind the ball" and "chest came up", never
  "forward bend" or "spine".
- **Limits of this.** The tracker's shoulders on small broadcast pictures are noisy (it often
  swaps which is which from behind), so the tilt is taken without regard to which shoulder is
  lower. No 3D measurement was used, and no amateur swing.

### What the phone's 3D body model can and cannot measure

The 3D body view uses the 3D body model built into the iPhone. It was read on 300 of the
reference swings, 150 from each camera angle, at address, the top and impact
(`Tools/pose3d`, the "3D check" job; one hour of cloud Mac time). Middle value, with the range
that holds four swings in five:

| Down the line | The 3D model | Motion capture of good players |
|---|---|---|
| Forward bend at address | 31 (24 to 38) | agrees with the app's 2D figure, r = 0.84 |
| Pelvis turn at the top | 45 (30 to 58) | about 45 to 55 |
| Chest turn at the top | 48 (33 to 60) | about 90 to 105 |
| Chest minus pelvis at the top | 2 (-1 to 6) | about 35 to 55 |
| Pelvis turn at impact | -1 (-14 to 15) | about 35 to 45 open |
| Side bend at impact | 3 (-7 to 14) | about 25 to 35 toward the trail side |

So the model gets the bend of the spine and, roughly, how far the hips have turned by the
top. It turns the chest and the hips as one block, and by impact it has them back square: it
does not see the shoulders out-turning the hips going back or the hips opening coming down,
which are the two things the 3D apps make most of. The same pattern showed on the four sharp
phone clips (pelvis 29 to 40 at the top, chest 44 to 46, both about 5 at impact), and making
the small reference pictures six times bigger changed nothing, so it is the model, not the
picture. Where the hips are in space was no better: how far it has them move across the
picture has nothing to do with the 2D measurement of hips toward the ball (r = 0).

Face-on, on the small broadcast pictures, nothing held: forward bend changes sign (25 at
address, -7 at the top), pelvis turn at the top is 37 with four in five anywhere from 15 to
58, and turn at impact runs from -66 to 66. Whether a sharp phone clip filmed face-on does
better is not known.

How wide the shoulders look in the 2D tracking tells the same story about what one camera
behind the ball can see: at the top they look 0.53 of the torso wide (0.44 to 0.62), against
about 0.58 for shoulders seen square, which is anything from 65 degrees of turn upward. From
behind the ball the last 30 degrees of shoulder turn barely changes the picture. From face-on
it changes it a lot, which is why turn is better judged from there.

That was then tried on the 449 face-on reference swings with shoulders and hips tracked at
address and at the top: shoulder turn read from how far the shoulder line narrows across the
picture. It does not hold on these small pictures. The middle reading is 71 degrees trusting
the tracker's left and right, 85 taking the lower shoulder at the top as the lead one, and four
in five readings run from about 50 to 125. The readings fall in two heaps (about 60 and about
110), which is what a tracker that sometimes swaps the shoulders with the back turned would
give; the two ways of telling the shoulders apart disagree in 64 clips. The shoulder points
also do not move like the ends of a bar: the lead shoulder should drop by about half a
shoulder width at the top and the tracker has it drop a tenth. Above all, one player's clips
differ from each other by about 20 degrees, as much as different players differ, so a single
reading says nothing about the golfer. Hip turn read the same way is no better (middle 32,
four in five from 8 to 95). So no shoulder-turn or hip-turn number is taken from the 2D
tracking either. Whether sharp phone video filmed face-on would do better is not known; it
could be tried on the first such clips without building anything.

What the app does with this: the 3D view shows the figure, forward bend through the swing and
hip turn at the top as "about"; it shows no chest turn, no difference between chest and hips,
no turn at impact, no side bend and no kinematic sequence, and nothing at all face-on
(`Kinematics.shown`, held by the tests). No remark or advice is made from any 3D number. A
"make a fuller turn" remark like the 3D apps give would need a body model trained for it,
which is what those companies built.

### A second 3D body model, tried on the same swings

Google's MediaPipe pose model (BlazePose GHUM; made to run on a phone, Apache 2.0) was read
on the same 300 reference swings, measured the same way (`Tools/bodymodel`, the "Body model
check" job; Linux, no Mac). It is now the model behind the app's 3D figure (how is at the
end of this section). Its "heavy" size, down the line, middle
value with the range that holds four swings in five:

| Down the line | MediaPipe, heavy | The phone's own model | Motion capture of good players |
|---|---|---|---|
| Forward bend at address | 32 (25 to 38) | 31 | 30 to 40 |
| Pelvis turn at the top | 44 (25 to 61) | 45 | about 45 to 55 |
| Chest turn at the top | 103 (56 to 129) | 48 | about 90 to 105 |
| Chest minus pelvis at the top | 59 (25 to 76) | 2 | about 35 to 55 |
| Pelvis turn at impact | -7 (-25 to 13) | -1 | about 35 to 45 open |
| Side bend at impact | 6 (1 to 17) | 3 | about 25 to 35 |

So this model does see the chest out-turn the hips going back, and its middle professional
stands where motion capture has him. Three things keep it from being a measurement of one
swing yet:

- **It only reads a swing that looks right-handed.** The same 150 clips flipped side to side
  (the same swings made with the other hand) read chest 66, pelvis 59: one block again. The
  set's left-handers show it both ways round: as filmed, chest 56 and pelvis 69 (7 clips);
  flipped, so that they look right-handed, chest 108 and pelvis 43. The four sharp phone
  clips did the same (as filmed 83 to 117 for the chest, flipped 54 to 65). The cure is to
  flip a left-hander's pictures before the model sees them and flip its answer back, which
  gives a left-hander exactly the reading a right-hander gets. Anything built on this model
  must do that; the app knows the hand from the 2D tracking.
- **The spread is too wide to be the golfers.** Four in five chest readings run from 56 to
  129, where motion capture has players within about ten degrees of each other. One player's
  clips differ from each other by about 22 degrees, and the "full" size of the same model
  (a fifth as big) reads the same swing a median 23 degrees differently (its middle: chest
  86, pelvis 38). On these small broadcast pictures a single reading says little.
- **Sharp video is steadier, but not proven.** On the four phone clips the reading hardly
  moved when the picture was padded, cropped, brightened or shrunk to a quarter (chest
  within about 3 degrees, pelvis within 2). The four clips, one golfer, read 118, 104, 94
  and 84 for the chest (pelvis 46, 43, 43, 31), which is more than one golfer's swings
  should differ; whether that is the swings, the clubs or where the camera stood is not
  known. Filming the same swing several times from one spot would tell.

Nothing at impact holds (hips read square, as with the phone's own model), and nothing
face-on (chest 45 at the top, pelvis 28).

The model can be run by the iPhone: `Tools/bodymodel/convert.py` rewrites it step by step
in Apple's Core ML format, and on a cloud Mac the copy gave the same joints as the original
to a hundredth of a pixel on five frames of a swing (`verify.py`). A copy that does its sums
in half-size numbers, which is what the Neural Engine would run, put joints up to 10 pixels
and 2.5 cm away, so it is not used. The copy in the app (27 MB) keeps the model's numbers
half-size, as the original file does, widens them when it is loaded and does its sums in
whole numbers: it matches the original exactly as the 53 MB copy does.

**In the app** (`SwingLab/Analysis/BodyModel3D.swift`, sums in
`SwingLab/Models/BodyModelMaths.swift`). The model wants one person, upright, in a square of
256 pixels. The app cuts that square from each picture around the hips, big enough for the
farthest joint of the 2D tracking, leaning as the spine leans; then it looks once more at
the square the model itself asks for, which is the kind it was taught on. A left-hander's
square is flipped side to side on the way in, and the answer flipped back with left and
right changed over, so the figure that comes back is the left-hander. Each joint is then
moved half-way toward the line between the pictures before and after, to take the shake
out. The figure gets feet (heel and toe) and hands (the middle of the knuckles) from the
model's own points for them. If the model cannot read the swing from address to impact, the phone's own model is
used as before.

Run that way on a cloud Mac in the dress rehearsal (three reference clips and their
phone-shaped and mirrored copies):

| Clip | Chest at the top | Pelvis at the top | The same clip mirrored (a left-hander) |
|---|---|---|---|
| Down the line, clip 23 | 97 to 100 | 49 to 52 | 100 and 52 |
| Down the line, clip 55 | 105 | 44 | 95 and 38 |
| Face-on, clip 14 (no number shown) | 43 | 26 | 33 and 18 |

Every picture of every clip was read, in 7 to 19 seconds a clip (the phone's own model took
18 to 30 there). The four sharp phone clips went through the same code on a cloud Mac:

| Phone clip (one golfer) | Second model: chest, pelvis at the top | The phone's own model |
|---|---|---|
| 1 | 110, 43 | 44, 39 |
| 2 | 97, 39 | 45, 40 |
| 3 | 93, 41 | 46, 29 |
| 4 | 84, 34 | 46, 34 |

That is what the model's own maker's code gives on them (117, 102, 94, 83 for the chest),
in 12 to 15 seconds a clip. Mirrored and shown flipped, in a first try of the same sums on
Linux, they read the same again (115, 108, 94, 79).

**The app's way over every down-the-line reference swing** (the Linux "Body model check",
jobs marked "app": `Tools/bodymodel/applike`). The table at the top of this section came
through the model's maker's own code, which finds the golfer itself. The app's way is
different (its own 2D tracking says where to look, and which hand the golfer plays), so the
585 down-the-line clips were read that way too, with the app's own Swift files doing the
sums. One picture at the top moment, as the first version of the screen took it:

| | Chest at the top | Pelvis at the top | Forward bend at address |
|---|---|---|---|
| Motion capture of tour players | 90 to 105 | 45 to 55 | 30 to 40 |
| The model through its maker's code (150 clips) | 103 | 44 | |
| The app's way, middle professional (10th to 90th) | 103 (52 to 129) | 44 (25 to 59) | 32 (25 to 39) |
| The app's way, the 20 it read as left-handed (shown flipped) | 100 (82 to 118) | 43 (33 to 56) | 31 |
| The app's way, every clip mirrored | 103 | 44 | 32 |

All 32,241 pictures asked for were read. The swings the app read as left-handed are the
ones shown flipped, and they read like everyone else (through the maker's code, as filmed,
left-handers read 56). Mirrored, every swing reads the same to a tenth of a degree, because
the flip puts the very same picture in front of the model: a left-hander gets exactly what
a right-hander gets. Impact is as wrong as before (pelvis -2 where motion capture has -40).
The same tool on the four phone clips on Linux gave what the cloud Mac gave with the app
itself (chest 111, 101, 93, 86 against 110, 97, 93, 84), so the Linux check is a fair
stand-in for the app.

**What the screen makes of a reading** (`Kinematics.topTurn`). One swing in ten read under
52 at the chest, which no professional turns, so three things were changed and measured on
the same readings:

- *The turn is taken from the whole backswing*: the most each line turns between address
  and half-way down, after each reading is replaced by the middle one of the five around
  it. Chosen on 150 swings and tried on the other 435: a swing lands nearer its own
  player's other swings (typically 7 degrees from their middle against 9; nine in ten
  within 29 against 36) and far fewer read under 60 (37 against 62). The price: the middle
  professional reads 5 higher (107 against 102) and more read over 130 (52 against 39). On
  the four sharp phone clips it gave what the single picture gave, to within 3 degrees.
- *No turn is shown for a one-block reading*: chest less than 25 further round than the
  hips, the models' known mistake. Chosen on 150 swings (9 caught, none with a chest over
  50); on all 585 it caught 34, of which 32 had a chest turn of 62 or less and 2 were
  believable readings thrown away (79 and 103).
- *No turn is shown for one further than a body goes*: chest over 140 or pelvis over 80.
  That caught 23 more, among them readings of 198 to 390 where the model lost the golfer.

| On the 585 swings | Chest at the top | Pelvis at the top |
|---|---|---|
| One picture, every swing | 103 (52 to 129) | 44 (25 to 59) |
| Whole backswing, the 528 swings still shown | 107 (78 to 129) | 45 (31 to 59) |

Nine swings in ten are shown. Among them a swing is typically 6.5 degrees from the middle
of its own player's swings and nine in ten are within 24, on these small pictures and with
different clubs and camera spots mixed in; 17 poor readings (chest under 60) are still
shown. So "about" is honest and one swing's number is still not to be judged.

**Cheaper ways of running it, tried and not taken.** Building the figure costs two looks at
every picture (10 to 26 s a clip on a cloud Mac), so three shortcuts and one refinement
were measured on the same 585 swings, by how far a swing lands from the middle of its own
player's swings among those still shown:

| Way of running it | Chest at the top | Read under 60 | From own player's middle |
|---|---|---|---|
| Two looks, every picture, the second look kept (the app) | 107 | 17 | typically 6.5 |
| One look only | 108 | 18 | 8.1 |
| Every other picture | 102 | 26 | 8.2 |
| One look, every other picture | 103 | 24 | 7.7 |
| Two looks, their answers averaged | 107 | 15 | 6.9 |

Neither shortcut is free: each moves one swing's chest turn by about 5 degrees and leaves
it further from the same player's other swings, and half the pictures also reads the turn
5 lower and lets more poor readings through. Averaging the two looks is no steadier than
keeping the second (it changes a reading by 2 degrees typically), so the app stays as it
is. Worth knowing: the square the model asks for is only 4% smaller and 1.4% to one side
of the one the 2D tracking gives, and that alone moves a reading by 5 degrees. On these
small pictures the model is that touchy about where the golfer sits in the square; whether
sharp phone video is calmer is for the owner's own clips to show.

So the 3D screen now shows chest turn at the top beside hip turn, both as "about", down the
line only, says under the figure that one swing's number can be well out, and shows a dash
and the reason where the reading cannot be right. Nothing is
judged or advised from it: the three cautions above stand until one swing has been filmed
several times from one spot. Never run on a phone.

## What the ball's numbers are, and how far to trust them

The app measures the ball's first tenth of a second and shows four numbers, never judged,
never spoken, never the reason for a remark or a drill (`SwingLab/Models/BallFlight.swift`,
`SwingLab/Analysis/BallFinder.swift`; the README's "The ball: speed, launch and direction
from the video" has how it works).

What each number can tell a golfer, by what coaches and launch-monitor makers teach (taught,
not measured here):

- **Start direction** mostly follows where the club face points at impact (three quarters of it or more,
  by the launch-monitor makers' figures); the club's path decides most of the
  curve. So start direction is the nearest thing the app has to seeing the face, which no
  body measurement shows. The app's number is against where the camera points, so it is only
  as good as the phone's aim; what it can show honestly is the spread from shot to shot in
  one session, with the phone left alone.
- **Curve** is only what shows before the ball is too small to see, a few tenths of a second.
  A slice that starts straight and bends late will read "none seen". "None seen" is not "none".
- **Launch angle** and **ball speed** together are most of how far a shot carries. The app
  does not turn them into a distance: spin decides the rest and it cannot see spin.

Measured on made-up shots (every build): from a clean 240 pictures a second down the line
with the phone upright, speed within about 2%, launch angle within about half a degree,
start direction within a tenth of a degree. Those are the sums' own errors and the least a
real shot can have. What a real phone adds, each tried one at a time:

| What is not known | What it does |
|---|---|
| Spin (much less or much more lift than the sums assume) | speed 63.6 or 59.6 of 62, launch 13.5 or 15.0 of 14 |
| How the phone reads its picture, ball crossing the strips | speed 84 or 67 of 74, opposite ways for opposite hands |
| The phone's lean (8 degrees, ignored) | launch 22 of 14 |
| The lens, a tenth out, down the line | speed 55.5 or 68.4 of 62, launch 17.0 or 11.8 of 14 |
| The lens, a tenth out, face-on | nothing to speak of |
| 60 pictures a second | 60.8 of 62 from 8 pictures; a driver gives fewer |
| The ball's width in the picture, 2 pixels in 22 (one real clip, two video readers) | speed 7% apart, angles the same |
| 200 balls lying on the range | nothing |
| A net 6 m ahead | speed 61.7 of 62, angles right, no curve; 3 m ahead at 60 pictures a second, no numbers |
| A pale sky, the ball darker than it | measured from below the horizon: 61.6 of 62 |
| The next golfer striking as we do | nothing |
| The next golfer striking during our practice swing | read as ours (59 m/s) until the ball had to be in front of our golfer and within reach; now nothing |

So the order of trust is: start direction and its spread (down the line, range mode), then
launch angle (range mode, which knows the lean and the lens), then speed, and an imported
clip last of all. The card words speed as "roughly" where the picture's strips matter and
says when the camera was assumed.

Real video so far: three down-the-line phone clips at 60 pictures a second, phone on its
side, in bright sun. The ball was found without a tap in each and the fitted path lay on the
ball in the pictures; the speeds were believable for the clubs. Nothing was there to compare
them with. No number here has been set against a launch monitor, and until some shots have
been measured by both, none of them should be given a limit, a verdict or a voice.

## Starting from the miss

*Taught.* The app's "My miss is…" choice leads the scorecard with these, in this order, and
names what it cannot see. The order is the app's judgment of what teaching blames most often.
The app words every one as "coaches commonly link it with…" and adds "That link is taught, not
measured", because the review found no study tying a body movement to any of these misses.

| Miss | Body movements coaches link with it, in order | What it cannot see | Evidence for the body link |
|---|---|---|---|
| Slice | Hands coming down outside; club steepening (experimental) | Open clubface, weak grip | Partly supported at best. The open face, the larger part, is well supported and invisible to the app |
| Hook | Hips toward the ball; standing up through impact | Closed clubface, strong grip | Unsupported. Coaching blames the same movement for a block and a hook, two opposite misses |
| Fat (ground first) | Sway; hips staying back from the target; head sinking a long way | Casting | Unsupported, partly contradicted (pressure toward the trail foot through impact is a normal style; skilled heads move) |
| Thin or topped | Head lifting; standing up; hips toward the ball; sway | Scooping | Unsupported. No study of any kind was found |

A lifting head counts toward a thin shot and a sinking head toward a fat one, not the reverse:
a guess from geometry with no published test behind it. A slice, hook or thin shot is best
filmed down the line and a fat shot face-on.

### What amateur data exists, and what it says

*Measured, but not with the app.* No public set of amateur swing videos was found that the app
could be run on. The one study that graded amateur faults from video (arXiv 2611.11515, 62
amateur clips taken from public posts) did not publish its clips. It reports that the best sign
of "over the top" is the clubhead's height above the swing plane, which is the club and not
the hands, and that early extension can be told from body tracking alone, less surely.

**CaddieSet** (Jung et al., CVPR Workshops 2025, MIT licence) is numbers only: 1,757 shots by
eight golfers of mixed ability, each with the ball's speed, curve and direction from a launch
monitor and that study's own body measurements at eight moments of the swing. Its measurements
are defined differently from the app's, so they cannot test the app's limits. Looking only at
how one golfer's shots differ from each other with the same club (about 700 shots down the
line, 800 face-on):

- **The links between body movement and the ball are weak, shot to shot.** Hips toward the
  ball, standing up through impact, hanging back and head movement each explain almost none of
  the difference in curve, direction or ball speed between one shot and the next (correlations
  under 0.15). The largest was sway: more hip slide away from the target at the top went with
  shots farther off line (0.20, in 10 of 11 golfer-and-club groups).
- **What that means for the app.** A body remark on one swing cannot explain that swing's ball
  flight. At most the remarks describe habits that coaches link with a miss over many swings,
  which is why "My miss is…" says "coaches commonly link it with", why the session summary
  matters more than one card, and why nothing ball-related is graded as a fault from the body
  alone.
- **Between golfers** the set is too small (eight people) to say anything.

## How the wording follows the evidence

The rules below came out of the evidence review (`Docs/evidence-review.md`). They are held in
place by the Swift tests, which fail if a cue names a body part, if the hips-to-target wording
says "weight", or if a quick tempo is marked down.

1. **Describe, don't diagnose.** A remark says what was seen against the professionals the app
   measured ("Your hips moved toward the ball more than…"). A shot consequence is only ever
   "coaches commonly link this with…". A drill is "A drill coaches commonly use for this:"
   (`Advice.drill`), because none of the seven has been tested. Nothing promises a fix.
2. **Hips, not weight.** What used to read "Weight tends to stay back" and "Hung back at
   impact" is now about the hips ("Hips behind their start", "Hips tend to stay back
   from the target"). A camera cannot see pressure under the feet, some good players move
   pressure back through impact, and the remark is "watch" at most, never "fault".
3. **Tempo is the golfer's own.** A quick or slow backswing is described ("Quicker than tour
   tempo") and never marked down. A swing is judged against the golfer's own usual ("Off your
   usual rhythm"); a session only leads with tempo when it would not repeat ("Tempo kept
   changing"). "Take the club back slower" is gone.
4. **Spoken cues point outward.** What is said in the ear is about the club, the ground, the
   ball or a picture ("Push off the ground under your lead foot", "Brush the ground where the
   ball was"), not about a body part. The body description stays in the written scorecard.
   These wordings follow the pattern of the published examples and are themselves untested;
   expect a modest gain or none.
5. **The head moves.** "Steady head" and "keep it still" are gone. Lifting is graded against
   the professionals, who almost never rise; travelling or sinking further than they do is
   "watch" at most.
6. **Your own usual first, the tour range as an outer fence.** The session summary shows how
   the session sat against the golfer's own usual directly under the headline; when nothing
   outside the tour range repeated, that comparison is what it has to say. Being outside the
   range is "outside the tour range", never "wrong".
7. **Left as the owner chose them:** spoken coaching after every swing with headphones in
   (untested, not shown harmful), and five swings for a tendency (published answers run from 4
   to 12; a tendency firms up at eight to ten).

Checked since: whether the posture remark fires on side bend (it does not; see "Posture and
side bend" above). Still not acted on: nothing here has been checked by a qualified coach or
against where the ball went. The owner's own record (whether a tendency shrinks and stays
shrunk, and whether the ball improves with it) is the evidence that matters most.

## Where the numbers come from

- **GolfDB** (McNally et al., 2019): 1,400 swings by tour professionals taken from broadcast and
  coaching video, each with eight moments marked by hand (address, toe-up, mid-backswing, top,
  mid-downswing, impact, mid-follow-through, finish). Licensed CC BY-NC 4.0, which allows
  non-commercial use with credit. No video is stored in this repository. The `Reference swings`
  workflow fetches the clips for a run and keeps only numbers (joint positions, the hand-marked
  moments and the app's measurements) on the `ci-baseline` branch, with credit.
- **Where the limits live in the code:** `SwingLab/Models/Reference.swift`. Every screen and the
  voice read from it. `Tools/baseline/check.py` fails the cloud build if a change makes the app
  find fewer of these swings, time them worse, or criticise professionals more often.
- The clips are small (160 pixels square) and come from many camera positions. Phone footage is
  far sharper, so tracking noise in these numbers is an upper limit, not a prediction. It also
  means the "watch" and "fault" limits are on the lenient side and may be tightened once real
  phone footage exists.
- Club tracking was not run on these clips, so there is no professional range for club
  steepening. Its old rule-of-thumb limit (8 degrees) was remarked on in three of the first
  four real clips at 25 to 29, so the number is now shown and not judged
  (`Reference.clubSteepening`). The hand path is the only "over the top" measurement graded.
- **CaddieSet** (Jung, Hong, Jeong, Jeong, Choi, Kim and Lee, "CaddieSet: A Golf Swing Dataset
  with Human Joint Features and Ball Information", CVPR Workshops 2025; github.com/damilab/CaddieSet,
  MIT licence). Used once, for the analysis above. Nothing from it is stored in this repository.
- Every swing in GolfDB is a good swing. The data shows where good players sit; it cannot show
  how a fault looks on an amateur. The fault thresholds are therefore set from the outside edge of
  the professional range, and remain unverified on amateur swings until real footage exists.
