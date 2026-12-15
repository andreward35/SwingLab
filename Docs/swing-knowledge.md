# What makes a good golf swing, and what ruins it

This is SwingLab's working knowledge of the golf swing. It has two sources, and the difference
matters:

- **Measured**: numbers the app's own body tracking produced on GolfDB, a public research set of
  professional swings (see "Where the numbers come from"). These are marked *measured*.
- **Taught**: what golf instruction broadly agrees on. Nothing in this repository has tested these
  claims; they are here so the app's wording and priorities make sense.

All descriptions are for a right-handed golfer. "Lead" is the side nearer the target (left for a
right-hander), "trail" is the other.

## The short version

A good swing is one that returns the club to the ball the same way every time, with speed.
Professionals look very different from each other and still do that. What they share is less a
set of positions than a few things that stay constant:

1. **They set up the same way every time**, bent forward from the hips with a fairly straight back.
2. **They turn around a steady centre.** The hips turn instead of sliding; the head stays roughly
   where it started, and sinks a little rather than lifting.
3. **They keep their forward bend** until the ball has gone. The hips stay back and the chest stays
   over the ball.
4. **The downswing starts from the ground.** Weight moves toward the target first, then hips,
   chest, arms and club follow in that order, each one faster than the last.
5. **Their rhythm repeats.** The backswing takes about three to four times as long as the
   downswing, and for any one player that ratio barely changes from swing to swing.
6. **They finish in balance**, weight on the lead foot, facing the target.

What ruins a swing is nearly always the opposite of one of these: a changing setup, a slide
instead of a turn, standing up through the ball, starting down with the shoulders and arms, a
rushed or changing rhythm, or falling backward at the finish.

## The swing, stage by stage

### Setup (address)

*Taught.* Most faults start here, before the club moves.

- **Posture**: bend forward from the hips, not the waist; back fairly straight; knees slightly
  flexed; arms hanging under the shoulders; weight over the middle of the feet.
- **Stance**: about shoulder width for irons, wider for the driver.
- **Ball position**: off the lead heel for the driver, moving back toward the middle for shorter
  clubs.
- **Alignment**: feet, hips and shoulders parallel to the target line.
- **Grip**: in the fingers, hands working together. The grip controls the clubface more than
  anything else does. SwingLab cannot see it.

### Backswing

*Taught.* The job of the backswing is to turn and load without moving off the ball.

- Shoulders turn roughly 90 degrees, hips about half that.
- The hips turn inside the trail foot. They do not slide away from the target.
- The trail knee keeps some flex. The lead arm stays fairly straight (see the measured note on
  this below: the camera reads it as more bent than it is).
- Forward bend from address is kept. The head stays roughly centred.

### Transition and downswing

*Taught.* This is where good and poor swings differ most.

- The lower body starts toward the target while the club is still finishing the backswing.
- Order of movement: hips, then chest, then arms, then club. Each reaches its top speed later than
  the one before.
- The club flattens slightly ("shallows") as it starts down and approaches the ball from inside
  the target line.
- The angle between lead arm and club is kept until late, then released through the ball.
- Forward bend is still kept. The hips stay back from the ball.

### Impact

*Taught.* With an iron: hands slightly ahead of the ball, most of the weight on the lead foot,
hips turned open to the target, head level with or behind the ball, ball struck before the ground.
With a driver the head stays further behind the ball and the club is travelling slightly upward.

### Finish

*Taught.* Chest facing the target, nearly all the weight on the lead foot, trail foot up on its
toe, and balanced enough to hold the pose. A finish you cannot hold usually means something
earlier went wrong.

## What ruins it

Each fault below lists what it is, what it usually does to the shot (*taught*), and whether
SwingLab measures it.

| Fault | What happens | Typical result | Does SwingLab measure it? |
|---|---|---|---|
| **Early extension** | Hips move toward the ball in the downswing; the body stands up | Blocks, hooks, thin shots; arms get trapped | Yes, down the line: hips toward ball |
| **Loss of posture** | Forward bend is lost before impact | Thin and topped shots, inconsistent contact | Yes, down the line: posture change |
| **Head lifting** | Head rises before impact ("looking up") | Thin and topped shots | Yes, down the line: head rise |
| **Dipping** | Head drops a long way in the downswing | Fat shots (ground first) | Yes, down the line: head rise, when far below the professional range |
| **Sway** | Hips slide away from the target going back instead of turning | Fat and thin shots; hard to get back to the ball | Yes, face-on: sway |
| **Hanging back** | Weight stays on the trail foot at impact | Fat shots, weak high shots | Yes, face-on: hip shift at impact |
| **Head sliding forward** | Head moves toward the target ahead of the ball | Steep, glancing contact | Yes, face-on: head shift at impact |
| **Over the top** | Downswing starts with shoulders and arms; club comes down steep and from outside | Slices and pulls | Partly, down the line: hand path (only a large shift is flagged) and club steepening (experimental) |
| **Rushed or changing tempo** | Rhythm differs from swing to swing | Everything, unpredictably | Yes: tempo, and its swing-to-swing spread |
| **Reverse pivot** | Upper body leans toward the target at the top | Weak contact, back strain | Partly, face-on: head sway at the top |
| **Casting** | Wrist angle thrown away from the top | Lost distance, fat shots | No. Needs reliable club tracking |
| **Scooping / flipping** | Hands behind the ball at impact, wrists flick | High weak shots, thin shots | No |
| **Chicken wing** | Lead elbow bends and pulls away after impact | Weak slices | No |
| **Open or closed clubface, poor grip** | Face not square at impact | Slices, hooks | No. The face is too small and fast for a phone camera |

Things a camera on a tripod cannot judge at all: grip pressure, where on the face the ball was
struck, and the ball's flight. Those need the golfer's own eyes or a launch monitor.

## What the professionals actually measure

*Measured.* SwingLab's own tracking and analysis, run on 1,046 GolfDB swings (585 down the line,
461 face-on). Percentages are of torso length (shoulders to hips), which is how the app sizes
every movement so that distance from the camera doesn't matter. "Nearly all" means 19 in 20.

### Both camera angles

| Measurement | Middle professional | Nearly all are between | SwingLab says "watch" | SwingLab says "fault" |
|---|---|---|---|---|
| Tempo (backswing time ÷ downswing time) | 3.3 | 2.4 and 5.3 | under 2.4 or over 5.5 | never |
| Head travel, address to impact | 21% | 9% and 35% | over 38% | over 47% |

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
   tour players. It now flags a head that *rises*, or that travels unusually far.
2. **"3 to 1" tempo is a centre, not a rule.** Professionals range from about 2.4 to 5.3. What
   they share is repeatability: the same player's tempo varies about a third as much from swing
   to swing as tempo varies between players.
3. **Good players lose a little posture.** The middle professional is 3° more upright at impact
   than at address. Losing more than about 11° is rare.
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
the true ratio is known. Down the line: a true 1.8 to 1 is called "quick" in 93% of swings and
2.1 in 78%; at the limit itself (2.4) it is a coin toss, as it must be. A true 6.5 to 1 is
called "slow" in 56% and 7.5 in 73%; the app reads slow backswings about a tenth low.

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
line nine in ten professionals' own averages stay inside (for tempo, which can be off either
way, nineteen in twenty on each side). It needs five measured swings, and what it reports is a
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
| Tempo | under 2.4 or over 5.5 | under 2.6 or over 5.0 |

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
line says so and one sentence explains it, but it is never the headline, as a fault or as a
tendency. What can still lead is a tempo that is outside the range and not steady, and when it
is quick on some swings and slow on others the summary says "Tempo kept changing". Three of
the 62 (5%) still lead with tempo, two of them mistimed face-on swings.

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
  measured backwards and was told "Hung back at impact". The farthest the hands reach to the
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

## Starting from the miss

*Taught.* The app's "My miss is…" choice leads the scorecard with these, in this order, and
names what it cannot see. The order is the app's judgment of what teaching blames most often.

| Miss | Body causes the app measures, in order | Usual causes it cannot see |
|---|---|---|
| Slice | Hands coming down outside; club steepening (experimental) | Open clubface, weak grip |
| Hook | Hips toward the ball; standing up through impact | Closed clubface, strong grip |
| Fat (ground first) | Sway; hanging back; head dropping a long way | Casting |
| Thin or topped | Head lifting; standing up; hips toward the ball; sway | Scooping |

A lifting head counts toward a thin shot and a dropping head toward a fat one, not the reverse.
A slice, hook or thin shot is best filmed down the line and a fat shot face-on.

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
  flight. The remarks describe habits that make a miss more likely over many swings, which is
  why "My miss is…" says "usual causes", why the session summary matters more than one card,
  and why nothing ball-related is graded as a fault from the body alone.
- **Between golfers** the set is too small (eight people) to say anything.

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
- Club tracking was not run on these clips, so the over-the-top (club steepening) limit is still
  a rule of thumb.
- **CaddieSet** (Jung, Hong, Jeong, Jeong, Choi, Kim and Lee, "CaddieSet: A Golf Swing Dataset
  with Human Joint Features and Ball Information", CVPR Workshops 2025; github.com/damilab/CaddieSet,
  MIT licence). Used once, for the analysis above. Nothing from it is stored in this repository.
- Every swing in GolfDB is a good swing. The data shows where good players sit; it cannot show
  how a fault looks on an amateur. The fault thresholds are therefore set from the outside edge of
  the professional range, and remain unverified on amateur swings until real footage exists.
