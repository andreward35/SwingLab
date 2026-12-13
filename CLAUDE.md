# SwingLab: handoff notes for Claude Code

SwingLab is a native iPhone app (SwiftUI, iOS 17+) with an Apple Watch companion that analyzes a
golf swing from video recorded at the driving range. Owner: andreward35. Read README.md for the
feature list by version, and its Accuracy and Privacy sections.

## How this project is built and checked

- Nobody has compiled this on a Mac yet. The owner works from a phone and a Windows PC, which
  cannot build iOS apps. GitHub Actions on macOS is the only compiler and test rig.
- `.github/workflows/build.yml` runs on every push to `main`: Swift tests on simulated swings
  (`Tools/swifttest/main.swift`), the Xcode build of both targets, a privacy check, then launches
  each screen in a simulator and pushes screenshots to the `ci-screenshots` branch.
- Downloading Actions artifacts may be blocked; read results from logs (`gh run view --log`) and
  from the `ci-screenshots` and `ci-results` branches instead.
- The Xcode project is hand-written and uses synchronized folders (objectVersion 77): new files
  under `SwingLab/` or `SwingLabWatch/` are picked up without editing `project.pbxproj`.
- Pure logic lives in `SwingLab/Models` and `SwingLab/Analysis` and is compiled into the test tool
  by the file list in `build.yml`. Add new pure files to that list and add tests for them.
- A check only counts once the cloud build has run it. Say plainly what was and wasn't verified.

## Not verified anywhere yet

Anything on a real iPhone, Apple Watch or real video: camera and range mode, club tracking, ball
tracer, 3D pose on real footage, voice and headphone coaching, microphone impact detection, sound
removal from clips, file encryption, the watch link, the live network date check. The
`invite.yml` job has never run.

## Decisions the owner has made

- Films down the line; face-on is secondary. Main use is at the range, between shots.
- Home screen leads with "Start a range session". Results are a short scorecard that expands.
- Sessions must be as non-disruptive as possible: quiet one-line results, voice only when
  something is off, spoken coaching every swing when headphones are connected, summary at the end.
- Privacy is paramount: everything stays on the phone. The only network request allowed is the
  date check to apple.com in `SwingLab/App/AccessStore.swift`; the build fails on any other.
- Invite-only: 3 free swing analyses a month (each swing counts); when used up, record and replay
  only. Invites are personal codes signed by the owner for one phone (Ed25519, no server). The
  owner accepts the App Store review risk of this model.
- App icon: "Posture" in the "Night" colourway (`Design/AppIcon.svg`). The owner leans to the dark
  app style; a light theme stays available through the theme switch.
- Explain things to the owner in plain language; they are not a programmer.

## Secrets and public exposure

- This repository is public. Never commit swing videos of the owner here unless they say so; they
  asked for a private route (planned: a separate private repo `SwingLab-videos` where the analysis
  workflow runs).
- The invite private key must never be committed. It belongs in the repo secret
  `INVITE_PRIVATE_KEY`, which the owner has to add by hand.

## Open items

1. Owner: create the private `SwingLab-videos` repo and upload 3 to 5 real swing videos; then move
   `analyze.yml` there, run the real pipeline, and fix what real footage breaks.
2. Owner: add the `INVITE_PRIVATE_KEY` secret, then test the "Make invite code" job.
3. Rebuild the real screens to match the dark mockups (the app still looks like default iOS).
4. Offered, not yet requested: burned-in overlay export, address guides in the live camera view,
   stronger anti-tamper (DeviceCheck plus a small server, App Attest), TestFlight.
5. After real footage exists: label frames (`Tools/label/label.html`) and train a real clubhead
   detector (`Tools/train`).
