# SwingLab

A native iPhone app for analyzing your golf swing from down-the-line video.
Everything runs on the phone: no account, no upload.

## What's in it

- **Swings** – import a clip from Photos or record one, grouped by range session.
- **Swing review** – slow motion (1×, ½×, ¼×, ⅛×), frame-by-frame stepping, jump to
  address / top / impact, draw lines and measure angles on the video.
- **Body tracking** – Apple's Vision body-pose model draws a skeleton and measures tempo,
  spine angle, posture change, hip movement toward the ball (early extension), head movement
  and trail-knee flex. Dashed yellow guides freeze your address position for comparison.
- **Compare** – two swings side by side, lined up at address, top or impact.
- **Trends** – each metric over time, plus average ± spread over your last 10 swings.

## Added in version 2

- **Range mode** – prop the phone up and hit balls. The app records continuously (up to 240 fps),
  spots each full swing, trims it to a short clip, measures it and loops a slow-motion replay.
  Idle footage is discarded. Full swings only: chips and half swings aren't picked up, and a
  full-speed practice swing counts as a swing. If recording fails at 240 fps on your phone,
  pick 120 or 60 from the fps menu.
- **Hand path** – blue trace going back, orange coming down.
- **Swing plane line** – choose Plane, jump to address, drag along the shaft. The app extends
  it and adds a line from the clubhead through your shoulders. Two hand-position numbers
  appear under Numbers. These describe your hands, not the club, so they aren't graded.
- **Swing sequence** – share menu > Swing sequence image: six key positions in one picture.
- **Ghost overlay** – in Compare, lay one swing semi-transparent over the other.
- **Drills** – each remark comes with one drill coaches commonly use for it (none has been
  tested; see "Wording that follows the evidence").
- **Voice-over** – share menu > Record voice-over captures the screen and your microphone
  while you scrub, draw and talk, then gives you a video to send. iOS asks permission each time.

## Added in version 3

- **Face-on analysis** – set Camera angle to Face-on before importing (or change it on a swing).
  Measures sway, hip shift toward the target, head movement, side tilt at impact, lead-arm
  bend at the top and stance width, with feedback and drills.
- **3D body view** – ⋯ menu > 3D body view. Builds a rotatable 3D figure (as filmed, quarter
  turn, from above). Takes a little while the first time, then it's saved. It first used
  Apple's built-in 3D pose model, which turned out to measure forward bend and hip turn at
  the top and little else; a second body model now makes the figure and adds chest turn at
  the top (see "The 3D view beside the clip").
- **Club tracking (experimental)** – runs automatically on down-the-line imports and from
  ⋯ > Track club. No trained model: it looks for motion along straight lines out from your
  hands (`Analysis/ClubTracker.swift` explains how). Shows the shaft in yellow and the
  clubhead path in white, and compares shaft steepness going back and coming down (shown as
  a number, with no verdict: see "A picture that moves, and a club reading without a
  verdict"). Under 50% "Club found in", no number is given.
- **Ball tracer (experimental)** – choose Ball, jump to address, tap the ball. The app tries
  to follow it after impact and draws a red trace. Since the ball's own measuring was added
  (see "The ball: speed, launch and direction from the video") the app looks for the ball by
  itself first and this tap is the fallback, for the drawing only. Expect it to lose the ball
  against bright sky or at distance.

Club tracking and the ball tracer are the least proven parts of the app. If they misbehave,
the tunable numbers are at the top of the scoring functions in their files.

## Added in version 4: techniques borrowed from other apps and research

- **Handedness detected automatically.** Published fault-detection work orients every swing
  by its backswing direction so results don't depend on handedness or camera side. SwingLab
  now does the same; the Left-handed switch is only a fallback.
- **Camera-shake correction.** Hip and head movement are measured relative to the ankles,
  the reference that work uses for hip displacement.
- **Eight-position checkpoints.** Mid-backswing, mid-downswing (lead arm level) and finish are
  found as well as address, top and impact, following the GolfDB event definitions. The swing
  sequence image uses them.
- **Tour-style tempo.** Tempo is also shown in 30 fps frames (for example 27/9) with the
  nearest tour pattern and total swing time, and Trends has a tempo trainer that plays
  start / top / impact tones at 18/6, 21/7, 24/8 or 27/9.
- **3D positions and kinematic sequence.** The 3D view had a table of pelvis turn, chest
  turn, their difference, forward bend and side bend at address, top and impact, and a chart
  of when pelvis, chest and hands reach peak speed in the downswing. Most of it has since been
  taken off the screen: measured on professional swings, only forward bend and hip turn at the
  top held up (see "The 3D view beside the clip").
- **Sharper capture.** Range mode caps the shutter at 1/1000 s and body tracking samples at up
  to 120 fps, the minimums swing-timing guides recommend.

What the research says we can't copy without training a model: reliable clubhead and ball
detection. The published over-the-top detector fine-tuned an object detector on 700
hand-labelled frames; ball tracers pair a trained detector with a Kalman filter. SwingLab's
club and ball tracking remain motion-based and experimental.

Sources: GolfDB (McNally et al., CVPR Workshops 2019, arXiv 1903.06528); "Detecting Common
Golfing Faults Using AI and Video-Derived Biomechanical Features" (arXiv 2611.11515); TPI,
"Measuring the timing of the golf swing from video" and "Kinematic Sequence Revisited"
(mytpi.com); Tour Tempo (Novosel); Zhang et al., golf ball detection with CNNs and a Kalman
filter (arXiv 2012.09393).

## Added in version 5: hands-free at the range

- **Spoken scorecard.** After each swing the phone says the verdict on what you're working
  on, then at most one other thing that's off. The "Voice" setting chooses between never, only when something's off (the default) and after every swing.
- **Focus.** "Working on" sets the area the scorecard and voice lead with. Automatic picks
  the fault flagged most often in your last ten swings.
- **Setup checks.** Range mode shows Body, Steady, Light and Sound ticks and tells you what
  to fix (step into frame, prop the phone, dim light).
- **Impact by sound.** The strike is found in the clip's soundtrack, which times impact far
  more finely than video frames. No strike means a practice swing; "Keep real shots only"
  skips those. Rehearsed on a cloud Mac with a click added to a clip at the known moment of
  impact (heard within a thousandth of a second) and a clip with sound but no click (read as
  a practice swing); never yet with a real strike through a phone's microphone.
- **Apple Watch app (experimental).** Wear the watch on your lead wrist, tap Start on the
  watch and start range mode on the phone. The watch feels each swing, measures a wrist
  tempo, and shows the phone's verdict with a tap on the wrist. The club can be changed and
  the session ended from the watch, so the phone can stay where it is. It runs a golf workout to
  stay awake, so it asks for Health access. If you change the iPhone app's bundle identifier
  for signing, change the watch target's identifier and its "companion app" setting to match.

## How accurate is it

Every push to GitHub runs the app's real analysis code (`SwingAnalyzer.swift`) through two checks.

**On real professional swings.** The app's own body tracking was run once over 1,046 swings by
tour professionals from GolfDB, a public research set in which people marked the key moments of
every swing by hand. The tracking is saved as numbers (no video), and each build measures it
again with the current analysis (`Tools/baseline`). On those swings:

- Down the line, the app finds the swing and agrees with the hand-marked top and impact on 99%
  of clips. Face-on it is 94%.
- Tempo on a single swing differs from the hand-marked value by about 14% for the middle swing,
  leaning less than 5% either way overall. Two people marking the same swing differ by about 7%. Treat
  differences smaller than about 0.5 between two swings as noise.
- The limits for "watch" and "fault" are set from what those professionals measure
  (`SwingLab/Models/Reference.swift`, explained in `Docs/swing-knowledge.md`). About 1 in 5
  professionals still get one "watch" remark and about 1 in 50 a "fault".
- What this does not show: these clips are small broadcast pictures of good swings. Nothing has
  been checked on phone video or on amateur faults yet.

**On simulated swings** with known timings (`Tools/swifttest`): invented motions that show the
logic is sound in situations the professional clips don't cover.

- Takeaway, top and impact are found in every simulated clip: 30, 60 and 120 fps, with a
  waggle, with a practice swing first, in 8× slow motion, and with 30% of wrist detections missing.
- Tempo is within about 3% on average at every frame rate.
- Early extension, loss of posture, sway and the left-handed direction flip all read the
  values the simulation put in.

Bugs these checks found and fixed: takeaway detection broke under tracking jitter, a practice
swing before the real one corrupted the timing, the top of the backswing was located early, club
tracking locked on to steady background motion, 30 fps downswings were smoothed away, a person
walking behind the golfer was mistaken for a swing, one misplaced wrist hid the swing, the
follow-through was mistaken for the backswing, and the start of the backswing read about a fifth
of a second late from behind.

The same cloud run launches the app in an iPhone simulator with simulated swings loaded and
saves screenshots to the `ci-screenshots` branch.

Not covered: the camera and range mode, video decoding on a phone, club tracking on real
footage, the ball tracer and the 3D view. Those need a real phone and real video.

## Build it

**Without a Mac:** the "Send to TestFlight" job builds, signs and uploads the app from the cloud,
and it installs through Apple's TestFlight app. It needs a paid Apple Developer account; the
steps are in `Docs/testflight-setup.md`. Signing and upload have not been run yet.

**With a Mac:** needs **Xcode 16 or newer** and an iPhone on **iOS 17 or newer**.

1. Open `SwingLab.xcodeproj`.
2. Click the SwingLab project > target **SwingLab** > **Signing & Capabilities**,
   pick your Team (a free Apple ID works) and change the bundle identifier to something unique.
3. Plug in your iPhone, select it as the run destination, press Run.

Use a real phone: the simulator has no camera and body tracking is unreliable there.

**If the project file won't open:** create a new iOS App project in Xcode named SwingLab
(SwiftUI, Swift), delete the two Swift files it generates, drag the four folders inside
`SwingLab/` into the project, and add `NSCameraUsageDescription` and
`NSMicrophoneUsageDescription` under target > Info.

## Filming

- Down the line: camera behind you on your hand line, pointing at the target, about hand height.
- Tripod or propped phone. A moving camera ruins the hip and head numbers.
- Phone upright, whole body in frame.
- One swing per clip; start a second or two before takeaway. If a clip has several swings,
  the app measures the one with the fastest downswing.
- Set left-handed before importing if that's you (it can be changed per swing later).

## How the measurements work

`Analysis/SwingAnalyzer.swift` finds the swing from the path of your hands: still at address,
up to shoulder height, back down through the address position (impact). Then:

| Metric | Definition |
| --- | --- |
| Tempo | backswing time ÷ downswing time |
| Spine angle | tilt of the hips-to-shoulders line from vertical |
| Posture change | spine angle at impact minus at address |
| Hips toward ball | sideways hip travel address→impact, % of torso length |
| Head movement | head travel from address, % of torso length |

Limits worth knowing: this is a 2D estimate from one camera, the limits for "watch" and "fault"
come from professional swings (`Models/Reference.swift`) and have not been checked on amateur
faults, and it tracks your body, not the club or ball. Slow-motion
clips stretch the seconds shown but leave the tempo ratio intact, as long as the whole swing
is inside the slowed section.

## Version 6: quiet sessions, session summary, your own baseline

- **Quiet results in range mode** (on by default). After a swing you get one line you can read
  from where you stand (verdict, number, and how it compares with your usual). It fades after
  eight seconds and no replay starts unless you tap it.
- **Voice only when something's off.** Silence means the thing you're working on was fine.
- **Session summary.** Closing a range session shows what kept happening across all its swings.
  A fault counts as repeating when it shows in at least half the swings (and at least two, or
  three in sessions of six or more), so one bad swing isn't treated as a pattern. Numbers are the
  middle swing of the session. The last session also appears on the Trends tab.
- **Personal baseline.** Once you have five measured swings, results say whether a swing was
  better than, about, or worse than your own usual, from your last 30 swings. Tempo is compared
  with your own usual tempo rather than 3 : 1.
- **Headphone coaching** (on by default). When wired or Bluetooth headphones are connected in
  range mode, every swing gets a spoken verdict and one pointer for the next swing, heard only by
  you. It follows measuring, so it arrives a few seconds after the swing. Without headphones the
  "Voice" setting applies.

## Version 7: limits taken from professional swings

- **The app's idea of "good" now comes from real swings.** Its tracking was run over about a
  thousand swings by tour professionals, and every "watch" and "fault" limit was reset to what
  they actually measure. Before this, the app criticised 96% of those professionals.
- **Head movement is judged differently.** A professional's head sinks a little on the way down,
  so sinking is no longer a fault. A head that rises is, and so is one that travels very far.
- **Tempo has a wider "fine" range** (2.4 to 5.5), because that is where tour players sit. Your
  own swing-to-swing repeatability is what the session summary and "your usual" look at.
- **Swing detection holds up on real footage:** 30 fps clips, a person walking behind you, a
  misplaced wrist and a late-read backswing start were all fixed against the professional clips.
- **Every change is now tested on those swings** by the cloud build, not only on simulated ones.
- `Docs/swing-knowledge.md` explains what makes a good swing, what ruins it, which of those the
  app can see, and the professionals' numbers.

## Version 8: the dark look

- **One style for the whole app**, taken from the app icon: near-black background, off-white
  type, a lime accent. It lives in `SwingLab/Views/Theme.swift`. Dark is the default; Light and
  System are under Settings.
- **The home screen leads with "Start a range session".** Recording a single clip and importing
  from Photos sit under it, then the club, what you're working on and the camera angle.
- **A swing opens as a short scorecard**: one verdict on what you're working on, one line for
  each other area. "Full feedback and drills" opens the explanations, drills and every number.
- **Settings** (the gear on the home screen) holds what rarely changes: spoken results,
  headphone coaching, left-handed, theme, membership and privacy.

## Version 9: ready for a real phone

- **Diagnostics** (Settings > Diagnostics): a short record of what the app did, such as the
  camera settings it got, whether a swing was found and how long measuring took. It holds events
  and numbers only, stays on the phone, and is there to copy or share when something goes wrong.
- **Swings stay out of backups** and measurements get the same file protection as video (see
  Privacy below).
- **TestFlight** from the cloud build: `Docs/testflight-setup.md`.
- **Finds the golfer, not the biggest person.** Everybody in the picture is followed through the
  clip and the golfer is the one who swings, so a playing partner or someone in the next bay no
  longer takes over the measurements. Range mode's live camera does the same as the pictures
  arrive: it keeps to one person, the one near the middle, instead of the biggest in each
  picture. On the reference swings that keeps it on the golfer in 99% of clips (97% before),
  and in 96% of the clips with other people in them (75% before).
- **Setup guides in range mode:** corner marks show where to stand until you are framed well,
  and the "Phone" check warns when the phone leans to one side (each degree of lean is a degree
  of error in posture). Not tried on a phone.
- **Export with body lines** (swing screen, ••• menu): a copy of the clip with the lines drawn
  into the picture, without sound, to send to a coach. Tried on a cloud Mac with nine
  rehearsal clips, one of them saved the way an iPhone camera saves HDR video: every copy
  kept every picture, stood the right way up, had the lines on the body and was as bright as
  the original. Not tried on a phone.
- **Range mode picks up where it left off** after a call or a look at another app, instead of
  stopping with an error. It also restarts its rolling recording less often while a golfer is
  standing over the ball, so fewer swings are saved with their start missing. Neither has been
  tried on a phone.

## Before the first real phone: a read-through for what a simulator can't show

Three independent reviews read the camera, video and plumbing code for things that would only
go wrong on a real iPhone or watch. What was fixed as a result (built by the cloud, but like
everything else here never run on a phone):

- **Range mode keeps going.** One failed recording used to end the session until the screen was
  reopened; it now starts again by itself, and gives up, aloud, only after three in a row. A
  camera that sends no pictures says so instead of showing "Step into frame".
- **A swing that lost its beginning is not measured.** Idle footage is thrown away now and then,
  and a swing begun in that moment was being measured from mid-backswing. It is now skipped with
  "Missed the start of that swing", and costs no free analysis. The throwing-away also waits for
  a moment when the golfer is moving about rather than standing over the ball.
- **Sound in range mode.** Music from another app carries on, the "got it" tick is heard with the
  microphone on, and spoken results are heard with the ring switch on silent whether or not the
  microphone is allowed.
- **The screen stays awake** while a clip is measured, exported or turned into the 3D view. A
  phone locking itself halfway made the clip unreadable.
- **Nothing left lying around.** Copies made for sharing are deleted when the share sheet closes,
  the app's temporary folder is emptied when it opens and by "Delete everything", and a clip
  whose sound could not be removed is tried again next time the app opens.
- **Saving a shared clip to Photos no longer closes the app** (a permission text was missing).
- **"Your swings are locked"** now says so only when the phone really is locked; otherwise it says
  the swings couldn't be opened, and either way offers the Diagnostics text.
- **Apple Watch:** old results no longer arrive in a burst when the watch app is opened later,
  and the watch says so if the workout that keeps it running has stopped.
- **Smaller things:** dragging through a clip no longer stutters, a half-built 3D view is not
  kept, the monthly count uses one calendar whatever the phone is set to, and the date check
  keeps no cookies.

## Spotting a swing in range mode, measured on the professionals

Range mode has to notice "that was a swing" as it happens, from where the hands are in each
picture, so it knows which few seconds of the recording to keep. That piece had never seen a
real swing. It now lives in one file (`SwingLab/Analysis/SwingSpotter.swift`) and the saved
tracking of the reference swings filmed at normal speed is replayed through it, fed the way the
camera feeds it: one person followed, about twenty pictures a second.

| The whole swing would be kept | Before | Now |
|---|---|---|
| Down the line (310 swings) | 97.7% | 99.7% |
| Face-on (246 swings) | 84.6% | 94.7% |
| False alarms, both views | 33 | 8 |

- **What was wrong.** It waited for the hands to be seen back down at hip height within a third
  of a second. Near impact the hands as the tracker sees them often stay a little higher than
  that, and only for a picture or two, so one face-on swing in seven was never noticed. And a
  single picture with the wrists in the wrong place could look like a swing.
- **What it does now.** Hands low, then up for at least a moment, then quickly down to below a
  third of the way from hips to shoulders, then up again into a follow-through. A waggle, a
  club lowered slowly, a club rested on a shoulder, a slow rehearsal and hands that drop and
  stay down are not swings.
- **The start of the swing.** On these swings the hands reach that height 0.6 to 0.7 seconds
  after the club starts back, and within 1.4 seconds in nearly all. So a swing is now skipped
  as "Missed the start" when the recording had been running for under 1.5 seconds (was 1.2)
  when the hands went up.
- **Every build checks it** (`Tools/baseline/check.py`): it fails if fewer than 98% of the
  down-the-line swings or 92% of the face-on ones would be kept.

### Slower swings and a slower phone

Every reference swing is a professional's: about 1.1 seconds from takeaway to impact. An
amateur's is often half as long again. And nobody knows yet how often a real phone manages to
look at the picture while it is also recording (the app asks for twenty times a second). So
what the live camera followed in each clip is replayed slowed down, and looked at less often,
by blending the pictures either side of each moment.

| The whole swing would be kept | Down the line | Face-on |
|---|---|---|
| As filmed, 20 looks a second | 99.7% | 93.5% |
| Half as long again (1.5 times slower) | 99.0% | 91.9% |
| Twice as long | 96.8% | 87.0% |
| Three times as long (a slow-motion drill) | 73.9% | 68.7% |
| As filmed, only 10 looks a second | 99.4% | 87.4% |

- **Slower swings are fine** up to about twice as long. Past that the hands are "up" for longer
  than the two seconds allowed before it is taken for a club resting on a shoulder, and the
  2.5 seconds kept before the hands go up no longer reach back to the address position.
- **A slower phone was a weakness, now smaller.** At ten looks a second a quick backswing shows
  the hands up in only two pictures, and three were being asked for. The time is now counted
  through to the first picture with the hands down again. Down the line at ten looks a second
  went from 97.7% to 99.4%; face-on from 84.6% to 87.4%. The cost is one more face-on false
  alarm at normal speed (the table further up).
- **The clip that is kept measures the same as the whole clip.** Analysing only the seconds
  range mode would keep, top and impact agree with the hand labels in 99.4% of the
  down-the-line swings (99.7% on the whole clip) and tempo comes out the same.
- **Every build checks the first, second and last rows** (the second and last by the same rule
  as above: at least 97% down the line; 89% and 84% face-on).

What this does not show: these are professionals on broadcast pictures, and a slowed-down
professional is not an amateur: the positions are still a professional's. A practice swing counts
as a swing, as it always did. Nothing here has seen a real range, or what
the hands of somebody walking about with a club do. On the first phone session the Diagnostics
text says how often the body was checked each second; under about twelve matters face-on. The swings still missed are mostly clips
where the tracker loses the hands at the top for several pictures.

## How big a fault the app notices, measured by adding one

Every reference swing is a good one, so a fault of known size is added to each professional's
tracked swing and the same analysis is run again (`Bender` in `Tools/baseline/evaluate`). The
reading follows what was added almost one for one, and the swing is still found and timed
right. Because the limits sit at the edge of what professionals do, a fault has to be big to be
remarked on in nine swings of ten: hips about 22% of torso length toward the ball (11 cm),
standing up 17 degrees, sway 24%, hanging back 26%. Half those sizes are caught about half the
time on one swing. The table and what follows from it are in `Docs/swing-knowledge.md`, "How
big a fault has to be before the app says so". Every build now adds four of these faults and
fails if the app stops remarking on them.

It also turned up a real mistake: three clips of a left-handed professional were read as
right-handed. Down the line, which way the golfer faces is now read from the lean toward the
ball at address, and every build checks the reference set's seven left-handers.

### A session is held to tighter limits than one swing

A moderate fault is missed on about half the swings but shows in a session's middle swing. The
session summary now names a "tendency" ("Hips tend toward the ball") when that middle swing is
inside the one-swing limit but past a tighter one: the line nine in ten professionals' own
averages stay inside. It needs five measured swings, is never called a fault, and is only said
in the summary. Measured by adding a fault to every clip of each professional with five or more
clips: the size needed for nine in ten of them halves for sway (24% to 12%) and hanging back
(26% to 15%), drops for the hand path (60% to 40%), and barely moves for hips (22% to 20%) and
posture (17 to 16 degrees), because professionals differ from each other nearly as much as one
swing differs from the next. Treating those groups of clips as practice sessions, 11% of
professionals would be told of a tendency. Every build checks that share.

Tempo is treated as the golfer's own: quick or slow but steady from swing to swing is shown as
"your own rhythm" and never leads the summary. A tempo that is outside the tour range on most
swings and would not repeat leads as "Tempo kept changing". There is no "quick side" or "slow
side" tendency.

## Left-handers, measured on mirror images

Every reference clip is measured a second time as its mirror image, which is the same swing
made left-handed (1,040 swings). Two differences turned up and were fixed: swing timing that
shifted by a few hundredths of a second, and face-on swings where the hands are hidden at the
top, which were measured by the Left-handed switch alone (one in twenty-five; a left-hander who
had not set it was told they hung back). A left-handed copy now measures exactly the same as
its original, and reads as left-handed without the switch in all 585 down-the-line clips and
454 of 455 face-on. No remark, drill or spoken pointer names a side. Every build checks this.
Apple's body tracking itself has now seen mirrored video too: three reference clips flipped
side to side (two down the line, one face-on) were each read as left-handed without being
told, and timed and measured like the original. Not shown: a real left-hander on phone video.

## Range mode speaks up about the setup, and looks after the phone

The phone is propped up a few metres away, and its setup checks were only text on a screen
nobody can read from the mat. They are now spoken, sparingly (`SwingLab/Models/RangeMinder.swift`):

- "Ready. I can see all of you." once, two seconds after the golfer comes to rest in a good spot.
- A problem (cut off, too far, too close, off centre, phone moving, phone not upright) only after
  it has lasted three seconds with the golfer standing in one place, once more forty seconds
  later if it is still there, and then dropped. "That's better. Ready." when it is fixed.
- Nothing while the golfer is walking about, right at the phone, out of the picture, or while a
  swing is being measured or read out. Nothing at all with Voice set to Never.
- A phone getting hot is dropped to 60 pictures a second for the rest of the session before it
  takes the camera away, and says so; too hot, and battery at 20 and 10 percent, are said once.

The rules are tested without a camera. On a phone they have never run: how often the lines are
actually heard, and whether "Ready" comes at the right moment, are things to learn at the range.

## A range session that looks after itself

Four more things so the phone can be left alone (rules in `SwingLab/Models/RangeMinder.swift`,
tested without a camera; the wiring into the range screen, the watch and Settings has never run
on a phone or a watch):

- **It rests and ends by itself.** With nobody in the picture for three minutes the camera drops
  to 60 pictures a second (a cooler phone, less battery) and the screen says "Resting". Whoever
  steps back in gets the chosen speed back and hears "Ready" again. With nobody there for fifteen
  minutes, or no swing for forty-five (a neighbour in the picture can keep it awake), the session
  ends: the summary is kept on screen, nothing is said, and the phone is allowed to lock.
- **Club changes from the wrist.** The watch shows the club and a list to change it. The phone
  takes only a club from its own list, files the next swings under it, and says it back
  ("Pitching wedge"). Without a watch, the club is changed on the phone as before.
- **A spoken summary.** "End" on the watch ends the phone's session too, and the phone says the
  summary in one sentence ("Session over. 24 swings. Hips moved toward the ball in 14 of 24
  swings."). The same is said when headphones are connected. The watch shows the headline, and
  stops with the phone however the session ended.
- **Storage.** Range mode says once when the phone has under 2 GB free. Settings has "Keep swing
  videos": for ever (the default), 3 months or 1 month. With a period chosen, swings older than
  that lose their video the next time the app opens; their measurements, trends and body lines
  are kept, and so is the video of any swing with notes or drawings, or one saved for replay
  only. A swing without its video says so, and is left out of Compare.

## A dress rehearsal for the owner's own videos

The owner's swing videos go to a private repository, where a job measures them with the app's
real analysis. That job had only ever run with no videos in it. Run by hand with its
"rehearsal" option, the same job in this repository now measures three professional reference
clips, and copies of one of them shaped like an iPhone recording: portrait, HEVC in a .mov,
stored on its side with a "turn me" note as the iPhone camera does, and one in 10-bit HDR
(HLG), the camera's default. A checker (`Tools/analyze/rehearsal_check.py`) then goes through
what came out. The cloud run passed:

- All six produced a summary, the measurements, and every picture (6 key positions, 8 of the
  downswing, 16 to label).
- Top and impact fell within two video frames of the moments marked by hand.
- The phone-shaped copies measured the same swing as the clip they were made from (spine at
  address 33 degrees against 34), and their pictures came out upright.
- About a minute a clip on a cloud Mac.

What it does not show: these are tiny broadcast pictures blown up, not a phone's. A real
recording is sharper, 60 pictures a second, perhaps 4K, with sound and the phone's own colour
handling. And nobody looked at the pictures: the clips are fetched for the run and nothing made
from them is published, so they were checked for number and size only.

## Version 10: start from your miss

- **"My miss is…"** in the "Working on" menu: pick slice, hook, fat or thin and the scorecard
  leads with whichever of the body movements coaches link with that miss showed on the swing,
  with a line saying so. When none did, it says so and points at what a camera cannot see (clubface, grip).
  The links from a movement to a ball flight are what golf teaching says; nothing here has
  measured them.
- **Tempo in four parts:** the ratio, the backswing, the pause at the top and the downswing.
  The pause is how long the hands stay within a tenth of a torso length of their highest point:
  about 0.16 s for the middle professional, 14% of the swing. It is shown next to the
  professionals' range and never graded.
- **"Over the top" is graded**, cautiously. Professionals' hands also come down a little outside
  the path they went back on (9% of torso length for the middle one), so only a shift beyond
  nearly all of them (over 40%) is flagged, as "watch" and never "fault".
- **Hips toward the target** (face-on; first called "weight shift") and **hand path** have their
  own scorecard lines and trend charts.

## Wording that follows the evidence

The app's swing advice was checked against published golf research
(`Docs/evidence-review.md`; from searches only, since no full paper could be opened). Research
backs the app's descriptions of what good players do far better than its explanations of why a
ball missed or its drills. So the wording was changed, and the Swift tests hold it there:

- **Describe, don't diagnose.** A remark says what was seen against the professionals the app
  measured. A shot consequence is "coaches commonly link this with…", a drill is "A drill
  coaches commonly use for this:", and "My miss is…" adds "That link is taught, not measured".
- **Hips, not weight.** "Weight shift" and "Hung back at impact" became "Hips to target" and
  "Hips behind their start": a camera cannot see weight, and some professionals move
  pressure back through impact. It is "watch" at most.
- **Tempo is your own.** A quick or slow backswing is described ("Quicker than tour tempo")
  and never marked down. A swing is compared with your own usual ("Off your usual rhythm"),
  and "Take the club back slower" is gone.
- **Spoken pointers are about the club, the ground or the ball**, not a body part: "Push off
  the ground under your lead foot", "Brush the ground where the ball was". The body description
  stays in the written scorecard. These wordings are themselves untested.
- **The head moves.** "Steady head" is gone. Lifting is graded against the professionals;
  travelling or sinking further than they do is "watch" at most.
- **Your own usual first.** The session summary shows how the session sat against your own
  usual directly under the headline; the tour range is an outer fence, never "wrong".

With these changes fewer professionals are remarked on: 22% down the line (31% before) and 18%
face-on, and 2% and 1% are given a "fault". Every build fails if those shares climb back.

This makes the wording more honest. It does not show the advice works: that needs the owner's
own swings, a coach's eye, and whether the ball improves.

### Posture and side bend

The review asked that the "came up" remark never fire on side bend, which skilled golfers add
plenty of by impact. It does not. Seen from behind the ball, bending toward the trail side with
the chest turned open carries the shoulders toward the ball, so the line from hips to shoulders
looks more bent, never more upright (held by the Swift tests). And on the 585 professional
swings filmed down the line, those whose shoulders tilt most by impact are remarked on no more
than those who tilt least (9 against 13 of 195); the reading goes with the hips moving toward
the ball instead. Every build checks that. The opposite can happen: side bend and turn can
stand in for forward bend that has gone, so "Posture held" means the line looked held from
behind the ball. The wording now says so: "Seen from behind the ball…", "Chest came up a
little", never "forward bend" or "spine". The spoken line "Also, came up a little." became
"Also, chest came up a little.", so it says what came up.

## The swing drawn as one line

The swing screen draws the swing as one glowing line over the video: blue going back, lime
coming down, white through the ball and fading to the finish. While a clip plays the line
grows with it over a faint copy of the whole; paused at the start, all of it shows. Three
marks are frozen where the golfer stood at address, as fine white dots: a box at the head, a
line behind the backside (outside the trail hip when filmed face-on) and the line of the
spine. They are the pictures of what the app measures: head lifting, hips toward the ball,
sway and posture. "Swing trace picture" in the ••• menu makes one still of the golfer at
address with the whole line on it, to keep or share. (The plane line is described below.)

The line follows the hands (the middle of the two wrists, smoothed). It follows the club head
only when the head itself was found in the pictures, in seven of ten from address to impact
with no long hole, which needs the trained clubhead detector the app does not have yet. The
experimental motion tracking finds which way the shaft points but only guesses its length:
on the first real phone clips its guess stopped short of the club head and made a line full
of kinks, so it is no longer drawn as one. The legend on the video says which is shown. The
hands are only a rough guide to the club: the same shape, smaller. The line is not graded. It is there to look at
and to compare with your own swings.

All of it is worked out in `SwingLab/Models/SwingTrace.swift` and drawn by
`SwingLab/Views/TraceDrawing.swift`. On the reference swings every one of the 1,040 swings
found gets a line with all three parts; down the line the hip line is behind the backside in
582 of 585; the head box is round the head in 1,038; and every clip's mirror image (a
left-hander) gets exactly the mirror image of the line and marks. Every build checks those.

### The plane line

Down the line there is a fourth mark: the plane line coaches draw, from the ball up through
the elbows at address and on past the head. Golfers read "over the top" off it: a downswing
that comes down outside it, toward the ball. The app shows the line and says how coaches read
it; it does not grade the swing against it (the scorecard's Hand path line is the measurement).

The line needs the ball's spot, and the app takes the best it has:

1. the club-head end of the shaft line the golfer drew with the Plane tool (exact),
2. the ball they tapped with the Ball tool (exact),
3. the head of a club tracked confidently at address (experimental),
4. otherwise an estimate: the ball is put where a club of that kind would meet the ground,
   running down from the hands at that club's lean (driver 48 degrees, mid irons 60, wedges
   63: round figures as commonly taught), with the ground 0.12 of a torso below the ankles.

A small ring marks the spot: dotted for an estimate, solid when the golfer marked it, and the
note under the switches says which. On the 585 reference swings down the line every one gets
a plane line; the middle driver's is 52 degrees up from the ground with the ball 1.47 torso
lengths out from the hands, the middle iron's 63 degrees and 0.94. Those reaches are what real
clubs of those lengths give (a driver about 110 cm, an iron about 91), which is the only check
on the estimate so far: nothing says where the ball really was in those clips. Every build
holds the estimate to those figures, and to a left-hander getting the mirror image.

Not shown by any of this: the lines over real video. The backside line is placed from body
proportions (0.22 of the torso behind the hip joints) and the ball from the figures above;
neither has been looked at on a real golfer. The simulator has no video, so its screenshots
show the lines on a black stage.

## The 3D view beside the clip, and marks on the timeline

The 3D body view (••• menu on a swing) now shows the clip and the 3D figure together, moved by
one slider: an upright clip stands beside the figure, a wide one sits above it. The figure has
some body to it (limbs, a filled chest, a head, the nearer parts lighter), stands on a ring of
ground, and carries a lime line through the hips and a blue one through the shoulders. Drag it
to turn it, or tap "As filmed", "Quarter turn" or "From above". Down the line, one tile gives
forward bend for the moment the slider is on and another the hip turn at the top, as "about";
forward bend at address, top and impact is underneath. The clip plays at quarter speed
between the first and last 3D picture. A swing whose video was removed still shows its saved
figure.

The 3D model is read at 79 moments of the swing, so between two of them the figure and its
numbers are slid evenly from one to the other (`Pose3DTrack.frame(at:)`, `Kinematics.angles`
with a time).

The swing screen's playback bar marks where to look: a coloured dot above the slider for each
scorecard line that is off, and a "Look at" row of buttons that jump there. Sway is marked at
the top; hips toward the ball, posture, head and hip shift at impact; the hand path and the
club's plane halfway down. Tempo has no one moment, so it gets no mark. A line that is in
range gets none either (`SwingMetrics.timelineMarks`).

Which numbers are shown was decided by measuring. The phone's built-in 3D body model was read
on 300 of the professional swings, 150 from each camera angle
(`.github/workflows/pose3d.yml`, `Tools/pose3d`; an hour of cloud Mac time). Down the line:

- **Forward bend holds up.** 31 degrees at address, and swing by swing it follows the app's 2D
  measurement (r = 0.84).
- **Hip turn at the top is roughly right.** The middle swing reads 45 degrees, four in five
  between 30 and 58; motion capture puts good players at about 45 to 55.
- **Chest turn does not.** It reads 48 degrees where motion capture finds 90 to 105, only two
  degrees more than the hips: the model turns chest and hips as one block.
- **Nothing at impact does.** The hips read square (-1) where they are about 40 degrees open,
  and side bend reads 3 where it is about 30.

Face-on, on those small pictures, nothing held (forward bend even changes sign), so a swing
filmed face-on shows the figure and no number. Enlarging the pictures changed nothing, and the
four sharp phone clips showed the same pattern, so it is the model and not the picture.

So the screen no longer shows chest turn, the difference between chest and hips, side bend,
the turn at impact or the kinematic sequence (the last was built from the chest and hip
speeds this model cannot tell apart). It says so under the figure, and no remark or advice is
made from any 3D number. The figure itself shows what the model sees, which is the shoulders
turning about half as far as they do. `Docs/swing-knowledge.md`, "What the phone's 3D body
model can and cannot measure", has the table.

Checked so far: the sliding between pictures, the live angles, the marks and which numbers
are shown, by the Swift tests on Linux (with a made-up 3D swing,
`SwingLab/Analysis/Synthetic3D.swift`, which the demo swings also carry so the cloud build
can take a picture of the screen). The Mac build compiles the screen and takes a picture of it
(figure only) and of a swing with its "Look at" buttons. Not checked: it has never been seen
with a real clip beside the figure, and the dots above the slider cannot be pictured in the
cloud because the simulator has no video.
Not built: a club in the figure's hands, club head speed, "casting" and a "make a fuller
turn" remark. The first three need the club head found; the last needs a body model trained
for golf, which is what the 3D apps' makers built.

### A second body model for the figure, and chest turn

The figure is now made by a second body model, MediaPipe's pose model (by Google, used under
the Apache License 2.0; rewritten for the iPhone by `Tools/bodymodel/convert.py`, 27 MB,
`SwingLab/Resources`). It runs on the phone like everything else. Measured on the same 300
professional swings, it sees what the phone's own model cannot: down the line the middle
professional's chest is turned 103 degrees at the top and the pelvis 44, where motion
capture has them. So down the line the screen shows a third tile, chest turn at the top, as
"about" like hip turn. Nothing is judged or advised from it.

Two things to know about it:

- **It reads a swing well only when it looks right-handed.** So the app shows a
  left-hander's pictures to it flipped side to side and flips its answer back. The cloud
  rehearsal runs three clips as mirror images (left-handed copies) and fails if one reads
  differently from its original: 100 and 52 against 99 and 50 on one, 95 and 38 against 105
  and 44 on another. Run the app's way over all 585 down-the-line professional swings on
  Linux, the 20 it read as left-handed read like the rest (chest 100, pelvis 43, against
  103 and 44), and every swing mirrored reads the same to a tenth of a degree.
- **One swing's number is not proven.** On the small reference clips the readings spread
  far wider than golfers do, and four sharp phone clips of one golfer read 84 to 118. The
  screen says so. Look for a change across several swings.
- **A reading that cannot be right is not shown.** The turn is taken from the whole
  backswing, not one picture. Where the chest reads hardly further round than the hips (the
  model's known mistake), or further than a body goes, the screen shows a dash and says
  why. On the 585 professional swings that leaves nine in ten shown, with the middle chest
  at 107 and four in five between 78 and 129; without it one in ten read under 52.

The figure it makes has feet and hands (the phone's own model stops at the ankles and
wrists), so it stands on the ground. Drawn from the four phone clips' own readings and looked
at by eye, it is a believable golfer from all three views: bent over the ball at address,
arms up and shoulders well round at the top, upright at the finish.

The figure takes a while to make, so it is begun quietly the first time a swing's clip is
played on its screen, and is usually there by the time the 3D view is opened; a swing that
is only looked at, never played, costs nothing. It waits if the phone is hot or in Low
Power Mode.

At impact and face-on it does no better than the phone's own model, so nothing is shown
there. If it cannot read a swing from address to impact, the phone's own model makes the
figure as before. A figure saved by the older model is made again the next time its swing's
3D view is opened, if the clip is still there.

Checked: the sums around the model by the Swift tests on Linux (the square it is shown, a
left-hander flipped and flipped back, the figure's directions); the copy in the app against
the original on a cloud Mac (the same joints to a hundredth of a pixel); the app built with
the model inside; and the model run as the app runs it in the cloud rehearsal and on four
real phone clips (chest 84 to 110 at the top, where the phone's own model reads 44 to 46).
Not checked: anything on a phone, including how long it takes there, and a real left-hander.

One guard for the phone: only the plain processor's sums have been checked against the
original, and a phone's graphics chip is quicker. So the first picture read after the app
starts is read on both, and if the joints land more than a pixel apart the app keeps to the
processor and says so in the Diagnostics text.

## A picture that moves, and a club reading without a verdict

Two wrong remarks came out of the first real phone clips, and both are gone.

**The picture moving read as the golfer moving.** One clip was a recording of the phone's
screen, and its picture grew by a tenth part-way as the buttons over it hid. The app measures
the head and hips from where they are in the picture, so it said the head lifted 13% of the
torso when it had not. It now looks for two signs that the picture itself moved between
address and impact, each of which has to last a tenth of a second:

- **the feet seem to travel** more than a quarter of the torso length. Planted feet read 4 to
  6% on three steady phone clips and 26% on that one. This is the sign of a camera knocked or
  following the swing.
- **the shins, the thighs and the torso all grow, or all shrink, together** by more than 5%.
  A body that moves changes them different ways; only a picture that zooms changes them all
  one way. Steady clips read 0 to 1.4%, that one 8%.

When either shows, the swing's head, hip and hand positions are not shown at all (no number,
no remark), the scorecard and the findings say the picture moved and why, range mode's line
reads "Picture moved", and tempo and the angles, which a moving picture does not change, are
measured as usual. That clip now gets no remark about its head.

On the reference swings 18 of 585 down the line and 20 of 455 face-on are flagged: broadcast
cameras do pan and zoom. Every build fails if that passes 6%, or if any position is kept from
a flagged clip, and the Swift tests zoom and knock a simulated swing to see it noticed, with
a blip of a few pictures ignored and a left-hander's mirror image treated the same. What it
cannot see: a zoom of a few percent, which looks the same as legs straightening.

**"Club steepens" had a limit nobody had measured.** The experimental club tracking compares
how upright the shaft is going back and coming down, and anything over 8 degrees steeper was
remarked on as "over the top" with a drill. That 8 was a rule of thumb, club tracking was
never run on the professional swings, and three of the first four real clips read 25 to 29.
The number is now shown without a verdict: no remark, no drill, no mark on the timeline, no
range drawn in Trends, and it says so. Setting a real limit means running the club tracking
over the reference clips, which has not been done.

## The ball: speed, launch and direction from the video

The owner asked what tracks the ball, and for it to come as close to a launch monitor as a
phone can. Until now nothing measured the ball: the tracer drew a red line where the golfer
tapped. The app now finds the ball by itself and works out four numbers from the first tenth
of a second of its flight. They are shown on the swing screen in a card marked
"Ball (experimental)", every one as "about", and nothing is judged, spoken or advised from
them.

| Number | Camera angle | How far to trust it |
|---|---|---|
| Start direction | down the line | against where the camera points, not against the target |
| Curve | down the line | only what shows in the first fraction of a second |
| Launch angle | both | needs to know how the phone leans; range mode measures that |
| Ball speed | both | "about" when the ball crosses the picture's long side, "roughly" otherwise |

**How it works** (`SwingLab/Models/BallFlight.swift`, `SwingLab/Analysis/BallFinder.swift`).
The ball at rest is found without a tap: the ground near the feet is compared before and
after impact, and the small bright spot that was there and is gone is the ball. Its width in
the picture gives how far away it is, because every golf ball is 42.67 mm across. Each picture
after impact then gives one sighting of the ball, and the flight is fitted as a straight ray
leaving the rest spot, bent by gravity, drag and an ordinary amount of backspin. It needs
the ball in at least five pictures down the line (four at 60 pictures a second, three
face-on). A candidate that is seen again in
the same place later (a shoe, a tee, a shadow) is not the ball, and if nothing leaves the
spot (a practice swing) nothing is shown.

**No side is named.** Direction reads "to your side" or "to the far side" of the camera's
line, and curve "toward you" or "away from you", so the card reads the same for a left-hander.
The tests measure each made-up shot again as its mirror image.

**What a phone cannot get, and the app does not pretend to.** Spin, carry and total distance
need the whole flight or a radar. A launch monitor measures spin; the app assumes an ordinary
amount, which moves the launch angle by about a degree and the speed by about 4% for a shot
with very little or very much.

**The phone's own weaknesses, each measured on made-up shots:**

- *How the phone reads a picture.* A phone reads its picture strip by strip along the long
  side, so a ball that crosses the strips is caught a little early or late. Face-on with the
  phone upright, and down the line with the phone on its side, a driver at 74 m/s read 84 one
  way and 67 the other. So those speeds are worded "roughly", with a note saying about a tenth
  fast or slow. Opposite hands read opposite ways. Launch angle is not affected. Down the
  line with the phone upright (how range mode films) is not affected either: 61.1 of 62.
- *A phone that leans.* Tipped back 8 degrees and ignored, a 14 degree launch read 22. Range
  mode knows the lean; an imported clip is assumed upright and the card says so.
- *The lens.* Range mode asks the camera for its angle of view; an imported clip gets an
  ordinary one (63 degrees). Down the line, a lens a tenth wider or narrower than assumed
  moved a 62 m/s shot to 55.5 or 68.4, its 14 degree launch to 17.0 or 11.8 and its 2 degree
  start to 2.2 or 1.8. Face-on the lens hardly matters (55.3 of 55): the ball's own width is
  the ruler.
- *60 pictures a second.* Works on made-up shots (60.8 of 62 m/s from 8 pictures), but a
  driver leaves the picture after a handful, so 240 is much the better footing.
- *The pictures' times.* Face-on the ball is in only three or four pictures and moves five
  ball-widths between them, so everything hangs on when each picture was taken. One picture
  timed 0.8 thousandths of a second out read 46.5 of 55 m/s.

**Too little to go on is no answer.** The first cloud Mac run of this showed the fit being
too willing: on two small broadcast clips at thirty pictures a second it took clutter for a
ball and gave it a speed, one of them 207 mph. So nothing is measured from fewer than 50
pictures a second or from a ball under 6 pixels wide, no speed over 88 m/s (197 mph) is
believed, and the dress rehearsal fails if any of its broadcast clips is given a ball
number. On the three real clips, pointed at nine wrong moments (mid-backswing, after the
shot), no ball was invented. That is nine tries, not proof: a wrong reading from a busy
picture at 60 a second remains possible, which is one more reason nothing is judged from it.

**Checked on made-up shots** (every build, on Linux, `Tools/swifttest/main.swift`): a 7 iron at
62 m/s, 14 degrees up, 2 degrees off line read 61.4, 14.3 and 1.97 from pictures; the same for
its mirror image; a sunlit ball lit on one half; a divot's debris; a bright club head passing
through; a wrong guess at when impact was; a ball that never leaves; and face-on at 55 m/s
read 55.3 with launch 17.0 of 17.

**Run on a cloud Mac** (the dress rehearsal, `Tools/ballclip/main.swift`): made-up shots are
written as a phone writes slow-motion video (upright, 240 pictures a second) and measured by
the app's own code through the app's own video reader. Down the line 62.0 of 62 m/s, launch
14.3 of 14, start 1.97 of 2, in about two seconds a clip; the left-hander's mirror image the
same (61.9, 1.98); a sunlit ball with a bright club head and a divot 73.2 of 72; face-on 55.5
of 55 with launch 17.0 of 17; a practice swing, nothing. The card itself is screenshot 20,
from the demo swings' made-up numbers.

**Seen on real video, once.** Three real down-the-line phone clips (60 pictures a second,
phone on its side, bright sun) were put through the same code on Linux. The ball was found
without a tap in all three and the fitted path sat on the ball in the pictures looked at.
The numbers were believable for the clubs (a driver in the high 120s mph, two irons in the
80s) but there was nothing to compare them with. The same clips through the app's own reader
on a cloud Mac gave the same answers for two (driver 57.3 m/s against 57.2 on Linux, launch
and start direction to a tenth of a degree) and, for the third, the same angles but a speed
7% lower (36.9 against 39.8): the two machines unpack the video a little differently, the
ball came out 24 pixels wide on one and 22 on the other, and the ball's width is the ruler
for how far away it is. So on real video speed is good to a tenth at best, before anything
else is counted; the angles held. Those clips taught the finder most of what
it knows: a sunlit ball is half in shadow, white on a shoe looks like a ball, a divot throws
up bright specks, and the ball disappears against sand and sky.

**Not known:** how close any number is to a launch monitor's. That needs the same shots
measured by both, and until then every number is "about". Also never seen: a real clip at
240 pictures a second, a real face-on clip, a real left-hander, a range mat, a net a few
metres away, and how long the ball step takes on a phone (it runs after the swing is
measured and cannot hold a result up).

## What a session sounds like, written out

`Docs/session-script.md` is every line range mode would show and say over six practice
sessions, under each voice setting: a clean session, hips toward the ball, the session after
it, working on a slice, working on tempo, and a face-on sway. It is written by the app's own
code. Range mode asks one place (`SwingLab/Models/SessionScript.swift`) what to show and say
after each swing, and the real-swing check replays professionals' tracked swings through that
same place, as measured or with a fault of known size added.

Every Linux build writes the page again and fails if it differs from the saved copy, so a
change to what the app says has to be read before it goes in. The same run counts how much is
said over all 62 professional sessions (494 swings) and fails if it grows:

| Setting | Swings spoken after | Words a swing | Longest line |
|---|---|---|---|
| Quiet voice (the default), first session | 14% | 0.9 | 7 words |
| Quiet voice, with a usual to compare with | 13% | 0.8 | 7 words |
| Quiet voice, working on tempo | 12% | 1.0 | 8 words |
| Voice after every swing | all | 10.2 | 13 words |
| Headphones in | all | 9.8 | 22 words |

Writing it out found two things, both fixed. With a usual to compare with, the quiet voice
was speaking after 23% of the professionals' swings, not 14%: "Automatic" lands on tempo when
nothing is off, and one swing's tempo reading wobbles enough to be called "off your usual
rhythm" often. Now the quiet voice says nothing about tempo unless tempo is what the golfer
chose to work on, and one swing is only "off your usual rhythm" when it is more than a quarter
from the usual (`Reference.tempoOffUsual`; 8% of the professionals' single swings down the
line are, against 16% at the old limit).

Not shown by it: these are professionals' swings with one thing moved, not an amateur's, and
nobody has heard any of it on a phone at a range.

## On the course: yards to the green, from a course of your own or a fetched one

Off unless "Course mode" is turned on in Settings. The home screen then has "On the course".

**A course of your own** (the owner's choice for their home courses: no internet, nothing to
pay). "Add a course": type the name, the tees, and par and yards for each hole from the
club's scorecard. The first time round, stand in the middle of each green and press "I am on
the green: mark it" (and on the tee, if the card should move to the hole by itself). From
then on the card shows yards to the middle of that green from wherever the golfer stands.
The course is the golfer's own and is kept on the phone until they remove it
(`OwnCourse`, `CourseShelf`). It has no bends, hazards or wind, and a yardage is only as
good as the phone's position was when the green was marked. No course is built into the
app: the only hole-by-hole numbers to hand when this was built were GolfKit's, which its
terms do not let be stored outside the app that fetched them. The club's own printed card
could be built in if the owner sends it.

**A fetched course** (optional, only with the golfer's own GolfKit key typed in Settings:
golfkit.dev, Grassy's course data; fetching costs a few cents from their own balance).

- At the first tee: search for the course by name, pick it, pick the tees. The app fetches
  every hole once (its line from tee to green, the green, any mapped bunkers and water) and
  the wind forecast. After that the yardages need no signal.
- One card per hole: par and card yards; yards from where the golfer stands to the middle of
  the green (front and back when the course has them mapped); how far to a bend and which
  way; each mapped bunker and water ahead as "Bunker, left: 75 to reach, 95 to carry"; the
  wind against the line of the next shot ("12 mph into, from the left"). The card follows
  the golfer from hole to hole, or is stepped by hand.
- "Your game": the miss being worked on and what the last range session kept showing, as a
  reminder. Nothing on the screen is a verdict or advice on what to hit: there are no
  "plays like" yards and no club suggestions (the app's ball numbers have never been
  checked against a launch monitor).
- A course of the golfer's own never causes anything to be sent; without a key the app
  cannot contact GolfKit at all.
- Where the golfer stands never leaves the phone. Every yardage is worked out on the phone
  (`SwingLab/Models/CourseRound.swift`); GolfKit is sent the name searched for, the course
  and tees chosen, and the key (`CourseAsk` is every question there is). The phone is only
  asked where it is while the course screen is open with a round under way.
- A course the golfer played goes on the phone's own shelf ("On this iPhone" on the course
  screen), and is played from there with nothing asked of GolfKit but the wind. How long it
  stays follows GolfKit's terms, which the app reads from the notice on each answer and
  never decides for itself (`CourseKeeping`): for good where the notice says the course may
  be kept (a course the golfer chose in the app; fetched afresh after a year), otherwise for
  a day, so a round in play survives the app closing. The files are on the phone only, out
  of backups and unreadable while it is locked, like the swings. The owner asked for their
  three home courses to be built into the app; that is not done, because the terms forbid
  GolfKit's answers being stored anywhere but the app that fetched them for its golfer, and
  this repository is public. The key is in the Keychain, for this phone only.

How good it is depends on what is mapped for the course. Spring Lakes (Stouffville, Ontario),
looked up while building this, has each hole's line and the middle of each green, but no
front or back of the greens, and no bunkers or water on the hole that was sampled; the card
says "not mapped" where that is so, never "none".

Checked: the sums, the wording and the reading of GolfKit's answers, on a made-up course in
the Swift tests (Linux, every push), with the keeping rules. Not checked anywhere: an
answer whose notice allows keeping (the owner's key was not tied to an app in GolfKit's
dashboard when this was built, so every notice seen said no, and the fields a "yes" names
are a guess), a phone's GPS on a real course,
how long the fetch takes on a phone signal, the yardages against a rangefinder, and the
Keychain. Not built: the watch (a phone in a pocket stops reporting where it is unless the
app is allowed to follow it in the background, which is a privacy decision of its own),
a map picture of the hole, and scoring.

## Privacy

- Video, sound and measurements stay on the phone. There is no server, account, analytics or ads.
- With course mode off (as it starts), the only internet request is a date check to
  apple.com for the monthly allowance. With it on, the app also asks GolfKit about the
  course the golfer picks, and nothing else: never a position, a swing or a measurement.
  The cloud build fails if network code or an address appears outside those two files, if
  the file that talks to GolfKit mentions a position, or if any file but the course screen
  uses the phone's position ("Privacy check" step).
- Saved clips and measurements use iOS's strongest file protection (unreadable while the phone
  is locked), and both are left out of iCloud and computer backups. A new or erased phone starts
  empty, so export the clips you want to keep.
- Sound is removed from each clip after it has been measured, unless "Keep sound in saved clips"
  is turned on under Privacy and your data. Tried on a cloud Mac with a rehearsal clip given a
  sound track: the copy had no sound and every picture where it was. Not tried on a phone.
- "Delete all swings and videos" is on the same screen.
- The 3D figure's body model is another company's (Google's MediaPipe, Apache License 2.0),
  but it is a file inside the app that runs on the phone: nothing is sent to Google or
  anyone else. The Privacy screen says so under "Built with".
- Both apps ship a privacy manifest (PrivacyInfo.xcprivacy) declaring no tracking and no collected data.
