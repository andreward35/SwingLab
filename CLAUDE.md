# SwingLab: handoff notes for Claude Code

SwingLab is a native iPhone app (SwiftUI, iOS 17+) with an Apple Watch companion that analyzes a
golf swing from video recorded at the driving range. Owner: andreward35. Read README.md for the
feature list by version, and its Accuracy and Privacy sections.

## How this project is built and checked

- Nobody has compiled this on a Mac yet. The owner works from a phone and a Windows PC, which
  cannot build iOS apps. GitHub Actions on macOS is the only compiler of the app itself.
- GitHub's Macs are often in short supply: a job that waits fifteen minutes for one is cancelled
  and shown as failed ("not acquired by Runner") without having run, and the owner gets an
  email each time. Never re-run those in a loop; try once more hours later. So everything that
  needs no Mac runs on Linux: `.github/workflows/checks.yml` ("Checks") runs the Swift tests,
  the real-swing check and the privacy check on every push to `main` or a `claude/**` branch,
  in a few minutes. It cannot check the invite signatures (Apple's CryptoKit), compile the
  SwiftUI and camera code, or take screenshots; only `build.yml` on a Mac does.
- `Tools/checks.sh` holds those checks and the one list of pure files, and both workflows call
  it. It also runs in any Linux Swift container (`REFSWINGS=<folder with poses/ and labels.tsv>`
  skips the download).
- `Docs/session-script.md` is what range mode shows and says over six sessions, written by the
  real-swing check from `SwingLab/Models/SessionScript.swift` (the one place range mode asks).
  The Linux check fails if the page it writes differs from that copy, and if the quiet voice
  speaks after more of the professionals' swings than its limit. After changing any wording,
  copy `$CHECKS_TMP/now.jsonl.script.md` over it, read it, and commit it.
- `.github/workflows/build.yml` runs on every push to `main` (and by hand on any branch): Swift
  tests on simulated swings (`Tools/swifttest/main.swift`), the real-swing check (below), the
  Xcode build of both targets, a privacy check, then launches each screen in a simulator and
  pushes screenshots to the `ci-screenshots` branch.
- Real-swing check: the app's body tracking was run once over 1,046 professional swings (GolfDB)
  and saved as numbers on the `ci-baseline` branch. Each build measures that saved tracking again
  with the current `SwingAnalyzer` and `Tools/baseline/check.py` fails it on a step backward.
  `.github/workflows/baseline.yml` republishes the numbers (on Linux) when `Tools/baseline/**`
  changes on a `claude/**` branch; it only re-tracks the clips (15 Mac-hours) when
  `Tools/baseline/run.env` has `TRACK=1`.
- `.github/workflows/testflight.yml` ("Send to TestFlight") builds for real iPhones, signs with
  the owner's Apple Developer account and uploads. It is run by hand. A push that changes that
  file on a `claude/**` branch runs only its rehearsal (device build, no signing, no secrets).
  The owner's steps are in `Docs/testflight-setup.md`.
- Apple only accepts uploads built with Xcode 26 or later, so `build.yml` and `testflight.yml`
  pick the newest Xcode 26 on the machine in their first step (its default is older). The
  screenshots are therefore taken on iOS 26. The command-line jobs (`baseline.yml`,
  `analyze.yml`, `train-test.yml`) stay on the machine's default so the saved body tracking
  keeps matching what produced it.
- `.github/workflows/pose3d.yml` ("3D check") runs Apple's 3D body model over a sample of the
  reference clips from both camera angles (`Tools/pose3d/main.swift`, sample size in
  `Tools/pose3d/run.env`) and prints turn and bend at address, top and impact, as-is and with
  the small pictures enlarged. It needs a Mac and starts on any push that touches
  `Tools/pose3d/**`, so don't touch those files in passing.
- `.github/workflows/bodymodel.yml` ("Body model check") reads another 3D body model
  (MediaPipe's, the one behind the app's 3D figure) on the same sample of reference clips,
  on Linux, and starts on any push that touches `Tools/bodymodel/**` on a `claude/**`
  branch. Its jobs marked "app" read the same clips the app's way (`Tools/bodymodel/applike`:
  the app's Swift files choose the square, the hand and the sums; `applike.py` cuts the
  pictures and runs the model in between, and the tool fails if that script's copy of the
  next-square sums drifts from `BodyModelMaths`). Run by hand with `copy_check` on, it does one thing on a Mac instead: rewrites
  that model in Core ML (`convert.py`) and checks the fresh copy, and the copy inside the
  app, against the original (`verify.py`).
- Downloading Actions artifacts may be blocked; read results from logs (`gh run view --log`) and
  from the `ci-screenshots` and `ci-results` branches instead.
- The Xcode project is hand-written and uses synchronized folders (objectVersion 77): new files
  under `SwingLab/` or `SwingLabWatch/` are picked up without editing `project.pbxproj`.
- Pure logic lives in `SwingLab/Models` and `SwingLab/Analysis` and is compiled into the test tool
  by the file list in `Tools/checks.sh`. Add new pure files to that list and add tests for them.
  They must compile on Linux: Apple-only imports go inside `#if canImport(...)`.
- A check only counts once the cloud has run it: "Checks" for the pure logic, the Mac build for
  anything in the app's screens, camera or project. Say plainly what was and wasn't verified.
- Nobody can attach a debugger to the owner's phone. When something fails there, ask for the text
  from Settings > Diagnostics (`SwingLab/App/Diagnostics.swift`). Add a `Diagnostics.note` to any
  new step that can fail on a real phone: events and numbers only, never video, sound, joint
  positions or typed text, and nothing inside a per-frame loop.
- `Docs/swing-knowledge.md` is the working knowledge of what makes a good swing and what ruins
  it, with the professionals' measured ranges. Read it before changing feedback wording or limits.
  The limits themselves live in one place, `SwingLab/Models/Reference.swift`.
- `Docs/swing-fundamentals.md` is the review of what good swings share whatever their style
  (the owner asked for direction that applies to anybody): the short list at the ball, the
  few shared body habits, what is personal, what one phone can see, and how direction is best
  given. Its conclusions for the app are in `Docs/swing-knowledge.md`, "What every good swing
  shares, and what is the golfer's own", with the app's own split of the professionals'
  spread into "between players" and "one player's own" (`Tools/research/signature.py`, run
  on the real-swing check's `now.jsonl`). It changed no code. Offered from it and not built:
  letting the golfer mark a swing good or poor and showing what differed between their own.

## Not verified anywhere yet

Anything on a real iPhone, Apple Watch or phone video: camera and range mode, club tracking, ball
tracer, 3D pose on real footage, voice and headphone coaching, microphone impact detection, sound
removal from clips, file encryption and backup exclusion (a simulator enforces neither), the
"Your swings are locked" screen, the watch link, the live network date check, range mode's
recovery after a call or app switch, its setup guides (framing marks, phone-lean check), the
spoken setup lines and the slow-down of a hot phone, resting and ending by itself, the watch's
club list and "End", the spoken summary, the nearly-full warning, the removal of old videos
(chosen in Settings) and the screens for a swing without its video, the export of a clip
with body lines, and the swing line and its marks over real video (where the backside line
sits is an estimate, `SwingTrace.backsideBehindHips`, and so is where the plane line's ball
is) and the swing trace picture. The `invite.yml` job has only ever run as far as reporting
that its secret is missing. Signing and uploading to TestFlight have never run (no Apple
Developer account yet); only the unsigned device build has.

Three read-throughs of the phone-only code (camera, clips, plumbing) led to fixes that compile
and pass the cloud build but have never run where they matter: range mode starting again after
a failed recording, the "no camera pictures" warning, skipping a swing whose start was not
recorded, waiting for the golfer to move before throwing idle footage away, the sound settings
(music carries on, voice heard on silent), the watch's "only works while the screen is on"
notice and its dropping of stale messages, the temporary-file sweep, the retry of sound removal
and the "couldn't be opened" version of the locked screen. Questions those reviews could not
settle by reading, to look for in the first Diagnostics text from a phone: whether camera
pictures arrive while recording at 240 fps, whether a recording cut off by a call is reported
as failed, and whether speaking a result makes the phone take the camera away ("camera taken
away" right after a result).

A fourth read-through, of the swing screen (swing line, plane line, 3D view, clip player), led
to fixes that also only compile: the white club-head path is drawn only when the head itself
was found (it was still drawn from the motion method's guess whenever Club was on); the lines
and slider are told the clip's time sixty times a second in slow motion too (the player
counts in the clip's time, so at quarter speed they moved in steps); a paused clip no longer
loops by itself; opening a swing with a plane line no longer measures it again; a touch in
the black bars beside the video is not a drawing; a 3D model that does not start at address
is not kept, and a saved one that no longer fits is built again; and the 3D figure's quarter
turn shows the golfer's front whichever hand they play. Left for the first phone session:
whether the Notes field has room while the keyboard is up, and whether the 3D view's clip
starts at address with the figure ("3D body view:" lines in the Diagnostics text say how the
model was built or why not).

Two more read-throughs (range mode with the watch; the library, import and storage) led to
fixes that also only compile. Range mode: "End" pressed while the last swing is still being
measured stops the camera and waits for that swing, so it is in the summary and its result
does not talk over the summary (a second press on the phone closes without waiting); a call
taken with the app on screen is not counted as the golfer's absence (`cameraAway`); a failed
recording is tried again after a pause, not at once; the camera is stopped even when the
phone has taken it away; a swing is filed under the club in hand when it was hit; a change of
speed waits for a swing under way; the "got it" tick is made by the app and heard on a
silenced phone (`GotItTick`); the voice is always an English one; the watch clicks, not
buzzes, for a result without a verdict. Library: a clip no swing was found in keeps its
video and can be measured again ("Measure again"); a practice swing thrown away by "keep
real shots only" does not use a free analysis; old videos are removed only on a later day
than the one they first looked old enough (`VideoKeeping.decide`: the phone's clock can be
wrong); sound removal cannot bring back a deleted swing's video or forget a waiting clip;
and body tracking that failed on a fifth of the pictures is an error, not a swing with a
hole in it. Seen and left: an imported clip is dated when imported, not when filmed (the
owner has not been asked which they want).

A last read-through (Compare, Trends, invites and free analyses, export) led to fixes that
also only compile. Compare: both clips start at the same point of the swing and Play lines
the second up with the first, counted from impact (they only lined up after the slider was
touched); a chosen swing that was deleted is replaced. Trends: a limit on one side only
draws one line (a second was drawn at a made-up number), described against the
professionals (`Reference.Band.chartLines`, `chartNote`). Measurements already decoded are
kept (`MetricsCache`), so Trends and the library do not decode every swing on each draw. A
swing cannot be measured twice at once (`MeasuringNow`: each screen has its own importer,
and a swing opened again while being measured offered "Analyse" again, two free analyses
for one swing). A new month is asked about when the app comes back to the screen and on
the swing screen ("Check now"), not only at start-up: the phone keeps the app in memory
for days. Photos is asked for the clip as it is (`preferredItemEncoding: .current`), not a
re-made copy. Seen and left, for the owner or the first phone session: the invite and the
phone's code live in the Keychain in a way that travels with a backup to a new phone (kind
to a member who upgrades, but a restored second phone is invited too).

The second 3D body model (item 1c) runs in the same dress rehearsal, from the app's own
files: read "the second 3D body model" lines of `rehearsal_check.py`'s output. On a phone it
has never run; look for "3D body view: built by the second body model, N pictures in S s"
in the first Diagnostics text, or "the second body model failed" / "not the whole swing",
and for "3D body model: graphics chip and processor agree" (or "the processor is used").

Three pieces of phone-only code have run outside a simulator, on a cloud Mac in the dress
rehearsal (`Tools/analyze/main.swift`, two of them under `REHEARSE_EXPORT`, checked by
`rehearsal_check.py`): the clip with body lines (`OverlayExport`), the removal of sound
(`SoundStrip`, the core of `SoundRemover`) and timing impact by the sound of the strike
(`ImpactSound.find(url:near:)`, which the tool calls in the importer's order: listen, then
club tracking, keeping the sound's time and `ballStruck` through it). Impact by sound, on a
clip given a click where the hand labels have impact: heard within a thousandth of a second
of where it was put (so reading a phone's kind of sound file adds no delay of its own),
the swing timed from it and counted as a real shot; a clip with a plain tone and no click
read as no strike (a practice swing); clips without sound said nothing. Not seen: a real
strike through a real microphone, wind, a neighbour's shot, or how late the sound really
arrives (`soundTravelDelay` assumes the phone is 3 m from the ball). Sound removal, on a clip given a sound track (a tone, not a microphone
recording): the copy had no sound track, the same 111 pictures with the first and last shown
at the same times, and the same turn note. The clip with body lines, made from every
rehearsal clip: all
copies held every picture, stood the same way up, had the white dots at 15 of 15 joints and
were as bright as the original, the HDR-style (HLG) clip included: the copy is asked for and
written in ordinary 709 colour. Not seen: a real iPhone HDR clip (Dolby Vision), the share
sheet, how long a 240 fps clip takes on a phone, and sound removal on a clip recorded by
range mode itself (its swap of the silent copy for the original runs only in the app).

Body tracking and swing timing have been checked on real footage: small broadcast clips of
professionals, and four phone clips (open item 1a), looked at by eye, with nothing to compare
the numbers with. Not checked: a fault seen on a real swing that has it, a left-hander on real
video, and a picture that really moved on a phone (seen on one screen recording only; club
steepening has no limit any more). The nearest thing: the
real-swing check adds a fault of known size to each professional's tracked swing and fails if
the app stops remarking on it (`Bender` in `Tools/baseline/evaluate/main.swift`; sizes and what
they showed are in `Docs/swing-knowledge.md`, "How big a fault has to be before the app says
so"). It also checks that the reference set's left-handers read as left-handed, and that every
clip's mirror image (a left-handed copy) measures the same; Apple's body tracking itself
was run on mirrored video for the first time in the dress rehearsal: three reference clips flipped side to side (two down
the line, one face-on) were each read as left-handed without being told, and timed and
measured like the original (`Tools/analyze/rehearsal_check.py`). A real left-hander on phone
video is still to come.

The ball's numbers (the owner asked for "as close to Trackman as possible", then for both
start direction down the line and speed face-on) are built and shown, never judged or spoken:
`SwingLab/Models/BallFlight.swift` (the sums and the wording), `SwingLab/Analysis/BallFinder.swift`
(finding the ball with no tap), `SwingLab/Analysis/BallMeasure.swift` (the phone-side reader),
`SyntheticBall` (made-up shots for the tests). README, "The ball: speed, launch and direction
from the video", has how it works and every measured weakness; `Docs/swing-knowledge.md`,
"What the ball's numbers are, and how far to trust them", has the order of trust. Checked:
the sums on made-up shots on Linux (every build); the phone-side reader on made-up shots
written as phone video on a cloud Mac (`Tools/ballclip`, in the dress rehearsal); the pure
finder on three real 60-a-second down-the-line clips on Linux, by eye (private, scratch
only), and the same three through the Mac reader (private repo, `app_ref`): same launch and
start direction to a tenth of a degree, speed the same on two and 7% lower on the third (the
ball's width read 24 pixels against 22, and width is the ruler for distance). Not checked anywhere: any number against a launch monitor; a real clip at 240 a
second; a real face-on clip; a left-hander; a mat or a net; how long it takes on a phone
(it runs after the swing is measured: "Ball: … took N s" in the Diagnostics text, or "none
followed" with its numbers); the signs of the phone's lean (`BallCamera.leanBack`, from
`SetupGuide.lean`: if launch angles on a phone read steadily high or low, look there first).
Known from the made-up shots: speed is rough when the ball crosses the picture's strips
(face-on upright, or down the line on its side; opposite ways for opposite hands); an
imported clip's lens and lean are assumed; spin is assumed. Guards that must stay: nothing
from under 50 pictures a second or a ball under 6 pixels (clutter on broadcast clips once
read 207 mph; `rehearsal_check.py` fails if a broadcast clip gets a ball number). The impact
time the ball fit finds is better than the sound's when the phone is further than 3 m, and
is not yet used for the swing's timing. Do not give any ball number a limit, a verdict, a
voice line or a place in the session summary until shots have been measured by the app and
a launch monitor together.

## Decisions the owner has made

- Films down the line; face-on is secondary. Main use is at the range, between shots.
- The owner is left-handed. Wording must never name a side (say trail, lead, toward the target),
  and the real-swing check measures every reference clip again as its mirror image (a
  left-handed copy) and fails if it is measured or remarked on differently.
- The owner likes the "trace" look (a glowing swing line, dotted marks at address). The swing
  screen shows the line and marks by default and the skeleton one tap away
  (`SwingLab/Models/SwingTrace.swift`, `SwingLab/Views/TraceDrawing.swift`). The line is shown,
  never graded. It follows the hands; the club head only when the head itself was found
  (`ClubTrack.headSeen`, which needs the trained detector: the motion method's guess at the
  head was wrong on the first real clips). The owner asked for
  the plane line too (ball through the elbows, down the line): it is drawn from the spot the
  golfer marked with the Plane or Ball tool, else from an estimate of where the ball is
  (`SwingTrace.shaftAngle`, `groundBelowAnkles`), shown with a dotted ring and said to be
  approximate. It is shown and explained ("coaches call… over the top"), never graded.
- The 3D figure is not built for every swing that is opened, only for one whose video is in
  play: it is begun quietly the first time the swing's clip is played on its screen, and
  otherwise when the 3D view is asked for (`SwingLab/App/Body3DBuilder.swift`, which both
  screens share). Begun early it waits on a hot phone or in Low Power Mode, and it stops when
  the swing's screen goes away. Never run on a phone: whether the clip stutters while the
  figure is being built is a question for the first Diagnostics text ("3D body view: begun
  when the clip was played", then "built by … in S s").
- Home screen leads with "Start a range session". Results are a short scorecard that expands.
  Options that rarely change live in the Settings sheet (gear on the home screen).
- Sessions must be as non-disruptive as possible: quiet one-line results, voice only when
  something is off, spoken coaching every swing when headphones are connected, summary at the end.
  The quiet voice says nothing about tempo unless tempo is what the golfer chose to work on.
- The session summary judges the session's middle swing by tighter limits than one swing
  ("Session limits" in `Reference.swift`): a "tendency", never a fault, only with five or more
  measured swings, only in the summary. The real-swing check runs the summary on each
  professional's own clips and fails if too many would be told of one.
- Tempo is the golfer's own: a session tempo outside the professionals' range but steady is
  shown as "your own rhythm" and never leads the summary (`SessionSummary.isSteadyTempo`).
  A quick or slow tempo is described, never marked down; one swing is judged only against the
  golfer's own usual.
- Wording follows the evidence review (`Docs/evidence-review.md`; the rules are in
  `Docs/swing-knowledge.md`, "How the wording follows the evidence", and the Swift tests hold
  them): describe against the professionals, never diagnose; a shot result is "coaches commonly
  link this with…"; a drill is "A drill coaches commonly use for this:" (`Advice.drill`);
  never "weight" (a camera sees hips); spoken pointers are about the club, the ground or the
  ball, not a body part; a moving head is "watch" at most (only lifting is graded). Spoken
  coaching on every swing with headphones stays as the owner chose it.
- Range mode must not need checking on: what its screen says about the setup is spoken
  (`SwingLab/Models/RangeMinder.swift`: "Ready" once, a problem only after it has lasted, at most
  twice each, never to a golfer walking about), and a hot phone is slowed to 60 fps by itself.
  A session rests after three minutes with nobody in the picture and ends by itself after
  fifteen (`SessionRest`); "End" and the club can be worked from the watch; the summary is
  spoken when ended from the wrist or with headphones in, never to an empty bay.
- Swing videos are kept for ever unless the owner picks a period in Settings ("Keep swing
  videos"). Removing video is the only thing the app deletes by itself: it must stay off by
  default, keep everything measured, and spare swings with notes or drawings and swings that
  were never measured, or in which no swing was found (`VideoKeeping`). Nothing is removed
  the first day it looks old enough, only on a later day: the phone's clock can be wrong.
  A swing whose video was removed has an empty `videoFileName`; `VideoStore.delete` refuses an
  empty name because that would be the whole Videos folder.
- Privacy is paramount: everything stays on the phone. Two network requests are allowed: the
  date check to apple.com in `SwingLab/App/AccessStore.swift`, and course mode's questions to
  GolfKit in `SwingLab/App/CourseService.swift`, which the owner approved as an exception on
  these conditions: off unless turned on in Settings, the golfer's position never sent
  (yardages are worked out on the phone), and GolfKit's answers kept on the phone only, and
  only as GolfKit's terms allow (below). The build fails on
  any other network code, on a position in `CourseService.swift`, and on any file but
  `SwingLab/Views/CourseMode.swift` using `CourseLocation`. Never add a question to
  `CourseAsk` that carries a position, and never call GolfKit's own swing analysis (it
  uploads video and keeps it).
- Swings (video, measurements, body tracking) are kept out of iCloud and computer backups and
  use the strongest file protection (`SwingLab/App/SwingStore.swift`). The owner accepts that a
  new or erased phone starts empty. No home-made encryption: iOS's own is used, and the app
  tells Apple so (`ITSAppUsesNonExemptEncryption = NO`). Adding any other encryption means
  revisiting that answer with the owner first.
- Invite-only: 3 free swing analyses a month (each swing counts, except one the app throws
  away itself: no swing found, or a practice swing with "keep real shots only" on); when used
  up, record and replay only. Invites are personal codes signed by the owner for one phone (Ed25519, no server). The
  owner accepts the App Store review risk of this model.
- App icon: "Posture" in the "Night" colourway (`Design/AppIcon.svg`). The owner leans to the dark
  app style, so dark is the default; a light theme stays available in Settings.
- GolfDB is fine to use for testing and for setting limits. It is licensed for non-commercial use
  (CC BY-NC 4.0); revisit if the app ever charges money. Its video is never stored in this
  repository, only numbers derived from it, with credit (`Tools/baseline/CREDITS.md`).
- Explain things to the owner in plain language; they are not a programmer.

- Course mode ("On the course", README section of that name). The owner's latest word: they
  do not want GolfKit if it means calling it every round, and they play three courses at
  Spring Lakes (Stouffville, Ontario) nearly always. So the main route is a course of the
  golfer's own (`OwnCourse`): par and yards typed from the club's card, each green marked
  once by standing on it, kept on the phone, nothing sent, no key needed. GolfKit is an
  optional extra behind a key. The owner asked twice for the scorecards pulled from GolfKit
  to be built into the app as "public" facts; declined, because that copy is GolfKit's
  answer and their terms forbid storing it outside the app (and this repository is
  public). Build the Spring Lakes cards in as ready-made own courses only from the club's
  own card (a photo or the club's page), not from GolfKit's answers or a screenshot of them.
  How it began: the owner asked for GolfKit's
  course data in the app to know what they are dealing with while playing. The golfer types
  their own GolfKit key in Settings (Keychain, this phone only); it must never be in this
  public repository or in the app. The owner then asked for their three home courses to be
  pulled once and stored, to stop paying per call. GolfKit's terms (section 5) forbid its
  answers being stored outside the app that fetched them for its golfer, so nothing from
  GolfKit goes in this public repository, in Diagnostics, or built into the app; tests use
  a made-up course (`CourseDemo`). What the terms do allow is built: the app keeps a course
  the golfer played on the phone (`CourseShelf`, out of backups), for good where the notice
  on each answer says it may be kept (`terms.licence.retain`, read by `CourseKeeping`),
  otherwise for a day. Never keep more than the notice allows, and never fetch a course in
  the background to keep it. Still open with the owner: tying their key to an app in
  GolfKit's dashboard (every notice seen so far said "not recorded"), replacing the key
  that was pasted in chat, and whether to type in the clubs' own printed scorecards, which
  are not GolfKit's to restrict.
  The card shows and never advises: no club, no "plays like", no verdict. Left and right
  there are sides of the hole, the same for either hand, so they are said plainly.
  The owner plays Spring Lakes (Stouffville, Ontario): thin there (no green fronts or backs,
  no hazards found mapped on the hole sampled).

## Secrets and public exposure

- The owner's GolfKit key was pasted into a chat session once and used from there for
  look-ups. It is not in this repository. Never ask for it in chat: in the cloud it belongs
  in the environment's network secrets, on the phone in Settings.

- The TestFlight upload key lives only in the repo secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`,
  `ASC_PRIVATE_KEY` and `APPLE_TEAM_ID`, which the owner adds by hand. Never ask for it in chat.

- This repository is public. Never commit swing videos of the owner here unless they say so; they
  asked for a private route: the separate private repo `SwingLab-videos`, where the analysis
  workflow runs. Nothing from there is ever copied here.
- The invite private key must never be committed. It belongs in the repo secret
  `INVITE_PRIVATE_KEY`, which the owner has to add by hand.

Course mode has run nowhere but the Linux tests (sums, wording, reading GolfKit's answers on
a made-up course). Its screen, location reader, sender and Settings section
(`SwingLab/Views/CourseMode.swift`, `SwingLab/App/Course*.swift`) had not been compiled at
all when this was written: the one Mac build asked for on the branch was never given a
machine. Run `build.yml` by hand on the branch before trusting them; screenshots 21 and 22
are the course card on a made-up course and Settings with course mode on. Never run: a phone's GPS, the
location permission prompt, the fetch of 18 holes over a phone signal (three questions a
hole at once; if GolfKit slows the app down the Diagnostics text says "refused (429
rate_limited)"), the Keychain for the key, a real hazard outline, and any yardage against a
rangefinder, and an answer GolfKit allows to be kept (which fields its notice names is a
guess in `CourseKeeping`; "Course mode: course kept on the phone" or "held for the day, N of
N holes may be kept" in the Diagnostics text says which happened). In the first Diagnostics text look for "Course mode: round fetched, N of N
holes, … questions, S s" and "first position after S s, good to N yards". Questions left
open: whether GolfKit's yearly plan for GPS apps applies before invited members use it
(`get_licensing`; its description was cut off when read), and the App Store privacy answers
(the course searched for and chosen go to GolfKit).

## Open items

1. The private repo `andreward35/SwingLab-videos` exists. Owner: upload 3 to 5 real swing
   videos into its `videos` folder (its README is the plain-language guide). Each upload runs
   its own "Analyze videos" job, which fetches this public repo, builds the analysis tool with
   `Tools/analyze/build.sh` and publishes to that repo's private `results` branch. Then fix what
   real footage breaks. The same steps passed a dress rehearsal here (`analyze.yml` run by hand
   with `rehearsal` on, checked by `Tools/analyze/rehearsal_check.py`, nothing published).
   Every upload measures all clips in `videos` again. A free account gets about 200 Mac-minutes
   a month there, so don't push to its `videos` folder needlessly (other pushes start no run).
   That job can be started by hand with `app_ref` set to a branch of this repository, to
   measure the same clips again with unmerged code. Its Macs are in short supply too.
1a. The first real phone videos have been through it (four clips, one run of about eight
   Mac-minutes). Read the results from that repo's `results` branch into the scratchpad only;
   nothing about the people or places in them belongs in this public repository. What they
   showed: the body lines sit on the body, the swing was found and timed in every clip, and
   the club line follows the shaft in the pictures looked at. Fixed since, and seen on those
   clips: the swing line drawn from the motion tracker's guess at the club head was full of
   kinks and stopped short of the club, so the line is the hands unless the head itself was
   found (smooth on all four; the head box, backside line and plane line sit sensibly); and
   the 3D numbers were read in the pelvis's own frame, so pelvis turn was always 0 (now
   turned by the request's camera matrix, `Pose3DFrame.seenByCamera`: pelvis turn at the top
   reads 29 to 40 degrees and forward bend agrees with the 2D figure, but chest turn reads
   only about 45, half of what is taught; item 1b has what the 3D model can be trusted for).
   The public `analyze.yml` rehearsal is the free way to try Mac-only code before spending
   the private repo's minutes. Two wrong remarks they produced, fixed since and confirmed
   on the saved tracking of those clips: (b) a clip that changes size part-way (a screen
   recording of Photos, which zooms when its buttons hide) read as the head and hips
   lifting; the app now notices a picture that moved (feet that seem to travel, or every
   part of the body changing size together: `Reference.pictureMoved`, `pictureResized`,
   `SwingMetrics.pictureMoved`) and shows no positions from it; (c) "club steepens" was
   remarked on in three clips of four at 25 to 29 degrees against a limit never set from
   anything, so club steepening is now shown and never judged until the club tracking has
   been run over the reference clips. The golfer in those clips is right-handed, as the app
   read him; no left-handed swing has been through real video yet (the owner's own would be
   the first). A first try at finding the club head from what moves
   between pictures followed it up the backswing on one clip and lost it coming down (60
   pictures a second); a club-head line needs that solved or the trained detector (item 5).
   The tool now saves `pose.json` and `club.json` beside the private results, so the swing
   line and the measuring can be tried again on Linux without a Mac.
1b. The owner asked for a 3D screen like the motion-capture apps'. Built: the clip and a
   fuller 3D figure under one slider with live turn and bend (`SwingLab/Views/Body3DSheet.swift`),
   and marks on the swing screen's timeline where each remark can be seen
   (`SwingMetrics.timelineMarks`, `TransportBar`). Not built, because the club head is not
   found: a club on the figure, club head speed, "casting". No advice is given from a 3D
   number. The "3D check" then read Apple's 3D model on 300 reference swings: down the line,
   forward bend holds up (follows the 2D figure, r = 0.84) and pelvis turn at the top is
   roughly right (45, where motion capture has 45 to 55); chest turn is not (48 against 90
   to 105: chest and hips turn as one block), nor anything at impact (hips read square), nor
   anything face-on. So the screen shows forward bend and "about" hip turn at the top, down
   the line only (`Kinematics.shown`, held by the tests); chest turn, side bend, turn at
   impact and the kinematic sequence were taken off it. Chest turn at the top came back with
   the second body model (item 1c); don't put the others back without a better one still.
   The table is in `Docs/swing-knowledge.md`, "What the phone's 3D body model
   can and cannot measure". The demo swings carry a made-up 3D swing (`Synthetic3D`) so
   screenshot 18 can show the sheet (marked as the second model's, so the chest-turn tile
   shows). Both compile and launch in the Mac build; screenshot 19
   opens the demo swing with remarks (`-openOldest YES`) and shows the "Look at" buttons. Not
   pictured anywhere: the clip beside the figure, and the dots above the slider (they need a
   video's length, and the simulator has no video).
1c. A second 3D body model is in the app's 3D view (MediaPipe pose, "heavy", Google, Apache
   2.0; measured by `Tools/bodymodel`, table in `Docs/swing-knowledge.md`, "A second 3D body
   model"; the owner approved putting it in). Down the line it has the middle professional's
   chest at 103 at the top and pelvis at 44, where motion capture has them, but only when the
   swing looks right-handed: flipped pictures, and the set's left-handers as filmed, read as
   one block again. So the app shows a left-hander to it flipped side to side and flips the
   answer back (`BodyModelMaths.read`; the owner is left-handed). How it is run
   (`SwingLab/Analysis/BodyModel3D.swift`): the golfer in a square the 2D tracking gives,
   then again in the square the model itself asks for (one look alone read the four phone
   clips up to 10 degrees differently at the pelvis, neither nearer the maker's own code, so
   two were kept; on all 585 reference swings one look, every other picture, and the two
   looks averaged were each measured and none taken: table in `Docs/swing-knowledge.md`,
   "Cheaper ways of running it"); the phone's own model is the fallback. Its figure has feet and hands
   (`Pose3DTrack.endings`), drawn when they are there.
   The screen shows chest turn at the top as well, as "about", never judged
   (`Kinematics.shown(faceOn:model:)`); impact and face-on fail as before and show nothing.
   The model file is `SwingLab/Resources/PoseLandmarks.mlpackage` (27 MB: the model's own
   half-size numbers, widened when loaded, sums in whole numbers; its licence is beside it
   and the Privacy screen credits it). Made by `Tools/bodymodel/convert.py`; never edit it
   by hand, and after remaking it run the copy check (`bodymodel.yml` by hand with
   `copy_check`), which compares the app's copy with the original on a Mac. Checked on a
   cloud Mac: the copy matches the original to a hundredth of a pixel, the app builds with
   it inside, and the dress rehearsal runs it as the app does: every picture read, the two
   down-the-line clips chest 97 and 105 against pelvis 49 and 44 at the top, and each
   mirrored (left-handed) copy reading like its original, with the figure the left-hander.
   The four private phone clips through the same code (private repo, `app_ref`): chest 110,
   97, 93, 84 and pelvis 43, 39, 41, 34 at the top, where the phone's own model has the
   chest at 44 to 46; 12 to 15 s a clip on a cloud Mac.
   The app's way over all 585 down-the-line reference swings on Linux (the "app" jobs of
   the body model check; `Tools/bodymodel/run.env` says how many it reads): every picture
   read, middle chest 103 and pelvis 44 at the top, the 20 read as left-handed (shown
   flipped) 100 and 43, every clip mirrored the same to a tenth of a degree; the same Linux
   tool on the four phone clips agrees with the cloud Mac's reading of them to within 4
   degrees. From that run: the screen's turn at the top is the most turn in the whole
   backswing (`Kinematics.topTurn`, chosen on 150 swings and tried on the other 435), and
   it shows a dash and the reason for a one-block reading (chest under 25 more than
   pelvis) or one further than a body goes (chest over 140, pelvis over 80): nine swings
   in ten are shown, chest 107 (78 to 129). Numbers and what each change cost are in
   `Docs/swing-knowledge.md`, "What the screen makes of a reading".
   Not proven: one swing's reading (wide spread on the small reference clips; four sharp
   phone clips of one golfer differ by more than one golfer should), so no number from it
   is judged until the owner has filmed one swing several times from one spot. Never run:
   on a phone (how long it takes there), and a real left-hander. Only the plain processor's
   sums were checked against the original, and the phone's graphics chip is quicker, so the
   first picture read after the app starts is read on both and the processor is kept if
   they differ by more than a pixel (`BodyModel3D.extract`; the Diagnostics text says
   "3D body model: graphics chip and processor agree" or that the processor is used).
2. Owner: add the `INVITE_PRIVATE_KEY` secret, then test the "Make invite code" job.
3. The dark "Night" style is built (`SwingLab/Views/Theme.swift`; take colours and building
   blocks from there, not stock iOS colours). The original mockups were never in the repository,
   so it was designed from the icon's colours. The sequence image, voice-over
   and range-mode screens need video or a camera, so no screenshot of them exists (the 3D
   body sheet is pictured with a made-up figure and no clip). Nothing has
   been seen on a real phone.
3a. Owner: enrol in the Apple Developer Program, then follow `Docs/testflight-setup.md`. The
   first real "Send to TestFlight" run will need fixing; nothing past the device build is tested.
   Expected first failure: signing may refuse an account with no registered iPhone (the guide's
   "If it fails" section says how to add one). If that proves awkward for the owner, the
   alternative is signing with a distribution certificate and App Store profiles made through
   Apple's API, which needs no devices but is a bigger change to `testflight.yml`.
   The app identifier is `com.andreward35.swinglab` (changeable until the first upload).
4. Offered, not yet requested: stronger anti-tamper (DeviceCheck plus a small server, App
   Attest). Built after looking at GolfFix: "My miss is…" (`SwingLab/Models/Miss.swift`), tempo in
   four parts with the pause at the top (shown, never graded), and "over the top" graded from
   the hand path (watch only, limit at the edge of the professional range). Which movement
   causes which miss is taught knowledge, not measured.
4a. Looked for public amateur swings (for testing faults): no video set exists that the app can
   be run on. CaddieSet (numbers only) showed body movement barely predicts one shot's ball
   flight; see "What amateur data exists" in `Docs/swing-knowledge.md`. The owner's own videos
   remain the only route to seeing a fault on a real swing.
4b. Known and left alone: a swing that starts in the half second after range mode throws idle
   footage away is skipped ("Missed the start"), not rescued; a real cure means recording
   through a rolling buffer instead of one movie file. Replaying a clip that kept its sound may
   pause the owner's music.
4c. The ball: wanted from the owner, in order of worth: (1) range mode clips at 240 pictures
   a second, down the line, phone upright; (2) a few shots hit beside any launch monitor with
   its numbers written down per shot (a range with Toptracer or TrackMan bays would do);
   (3) one face-on clip. Not built: start direction's spread over a session (the honest use
   of it, since it does not depend on the phone's aim), carry distance (needs spin), and
   using the ball's own impact time for the swing.
4d. Course mode, waiting on the owner: the clubs' own scorecards for the three Spring Lakes
   courses, to build them in as ready-made courses (`OwnCourse.make`). Offered and not built:
   editing a course of one's own after adding it, front and back of a green by marking, the hole card on the watch (needs the phone to follow
   the golfer with the app in the background, a privacy decision for the owner), a map
   picture of the hole (`get_hole_map`), the green's slope where surveyed, scoring, and the
   golfer's own club distances. The ball's impact numbers must not feed a club suggestion
   until item 4c's launch-monitor comparison exists.
5. After real footage exists: label frames (`Tools/label/label.html`) and train a real clubhead
   detector (`Tools/train`).
5a. Range mode decides "that was a swing" in `SwingLab/Analysis/SwingSpotter.swift` (hands low,
   up, quickly down, up again). The real-swing check replays the reference swings filmed at
   normal speed through it and fails if it would keep fewer whole swings; it also replays them
   1.5 times slower (an amateur's pace) and at ten looks a second (a busy phone). README has
   the numbers: fine to about twice as slow, weaker face-on under about twelve looks a second.
   Never seen: a real range, a real amateur, waggles and walking about with a club. On the
   first phone session, read "hands up without a swing", "Missed the start" and "body checked
   N times a second" in the Diagnostics text.
6. Reference swings, still to do: the 354 clips filmed from other angles were not tracked;
   tighten the limits once phone footage shows how much less noisy it is. The golfer is now
   chosen by `SwingLab/Analysis/PersonPicker.swift` (the person who swings, not the biggest
   body; a golfer the tracker splits into two entries is joined back into one), and the saved
   tracking keeps every person in each frame, so a better way of choosing can be measured with
   `Tools/baseline/evaluate` without tracking the clips again. The 7 face-on clips where no
   swing is found are crowded broadcast pictures. The live camera view keeps to one person,
   the one near the middle (`SwingLab/Analysis/LiveFollower.swift`); the real-swing check
   measures it against the whole-clip choice. Neither has seen a real range with neighbours.
