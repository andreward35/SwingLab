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
| **Sway** | Hips slide away from the target going back instead of turning | Fat and thin shots; hard to get back to the ball | Yes, face-on: sway |
| **Hanging back** | Weight stays on the trail foot at impact | Fat shots, weak high shots | Yes, face-on: hip shift at impact |
| **Head sliding forward** | Head moves toward the target ahead of the ball | Steep, glancing contact | Yes, face-on: head shift at impact |
| **Over the top** | Downswing starts with shoulders and arms; club comes down steep and from outside | Slices and pulls | Partly, down the line: hand path and club steepening (experimental) |
| **Rushed or changing tempo** | Rhythm differs from swing to swing | Everything, unpredictably | Yes: tempo, and its swing-to-swing spread |
| **Reverse pivot** | Upper body leans toward the target at the top | Weak contact, back strain | Partly, face-on: head sway at the top |
| **Casting** | Wrist angle thrown away from the top | Lost distance, fat shots | No. Needs reliable club tracking |
| **Scooping / flipping** | Hands behind the ball at impact, wrists flick | High weak shots, thin shots | No |
| **Chicken wing** | Lead elbow bends and pulls away after impact | Weak slices | No |
| **Open or closed clubface, poor grip** | Face not square at impact | Slices, hooks | No. The face is too small and fast for a phone camera |

Things a camera on a tripod cannot judge at all: grip pressure, where on the face the ball was
struck, and the ball's flight. Those need the golfer's own eyes or a launch monitor.

## What the professionals actually measure

*Measured.* Filled in from the GolfDB run; see the tables in the next section of this file once
the run is complete.

## Where the numbers come from

- **GolfDB** (McNally et al., 2019): 1,400 swings by tour professionals taken from broadcast and
  coaching video, each with eight moments marked by hand (address, toe-up, mid-backswing, top,
  mid-downswing, impact, mid-follow-through, finish). Licensed CC BY-NC 4.0, which allows
  non-commercial use with credit. None of its clips or labels are stored in this repository; the
  `Reference swings` workflow fetches them for a run and keeps only measurements.
- The clips are small (160 pixels square) and come from many camera positions. Phone footage is
  far sharper, so tracking noise in these numbers is an upper limit, not a prediction.
- Every swing in the set is a good swing. The data shows where good players sit; it cannot show
  how a fault looks on an amateur. The fault thresholds are therefore set from the outside edge of
  the professional range, and remain unverified on amateur swings until real footage exists.
