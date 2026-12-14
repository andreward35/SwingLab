# Getting SwingLab onto an iPhone with TestFlight

TestFlight is Apple's own app for installing test versions. No Mac is needed: the cloud build
signs the app and sends it to Apple, and it then appears in TestFlight on your phone, with the
Apple Watch app alongside it.

**Status: written before any Apple Developer account existed, so none of the signing or upload
has ever run.** The cloud build has only rehearsed the part before signing (building the app for
a real iPhone). Apple's menu names below are from memory and may have moved; if a step doesn't
match what you see, stop and ask rather than guess.

Everything here is done in a web browser, on a phone or a PC.

## What you need

- An Apple Developer Program membership (99 USD a year), on the Apple ID you use on your iPhone.
- About 20 minutes once the membership is approved.

## Step 1: register the app's identifier

The identifier is the app's permanent, unique name inside Apple's systems. SwingLab's is
`com.andreward35.swinglab`. It can be changed before the first upload, never after; say so now
if you want a different one.

1. Go to developer.apple.com/account and sign in.
2. Open **Certificates, IDs & Profiles**, then **Identifiers**, and press **+**.
3. Choose **App IDs**, then **App**.
4. Description: `SwingLab`. Bundle ID: **Explicit**, and type `com.andreward35.swinglab`.
5. Leave the capabilities list alone. Press **Continue**, then **Register**.

The watch app has its own identifier (`com.andreward35.swinglab.watchkitapp`). The cloud build
is expected to register that one by itself.

## Step 2: create the app entry

1. Go to appstoreconnect.apple.com and open **Apps**.
2. Press **+**, then **New App**.
3. Platform: **iOS**. Name: `SwingLab`. If Apple says the name is taken, pick a variation; this
   is only the name shown in TestFlight and the App Store, and it can be changed later.
4. Primary language: English. Bundle ID: choose the one from step 1. SKU: `swinglab`.
5. User access: **Full Access**. Press **Create**.

Nothing is published by doing this. The app stays invisible to the public.

## Step 3: create the upload key

This key lets the cloud build sign and upload on your behalf. Treat it like a password.

1. In App Store Connect open **Users and Access**, then **Integrations**, then
   **App Store Connect API**. The first time, Apple asks you to request access; accept.
2. Under **Team Keys** press **+**. Name: `GitHub build`. Access: **Admin**.
3. Press **Generate**, then **Download** the key. It is a small file ending in `.p8`, and Apple
   lets you download it only once.
4. Note two things from the same page: the **Key ID** (next to the key) and the **Issuer ID**
   (above the list).
5. Find your **Team ID**: developer.apple.com/account, under **Membership details**. It is ten
   letters and digits.

## Step 4: give the key to the cloud build

In the SwingLab repository on GitHub: **Settings**, **Secrets and variables**, **Actions**,
**New repository secret**. Add four secrets, with exactly these names:

| Name | What to paste |
|---|---|
| `ASC_KEY_ID` | the Key ID |
| `ASC_ISSUER_ID` | the Issuer ID |
| `ASC_PRIVATE_KEY` | the whole contents of the `.p8` file, opened in Notepad, including the `BEGIN` and `END` lines |
| `APPLE_TEAM_ID` | the Team ID |

Never paste the key into a chat, an issue or a file in the repository. This repository is
public. Once the secrets are saved, delete the `.p8` file or keep it somewhere private.

## Step 5: send a build

1. On GitHub open the **Actions** tab and choose **Send to TestFlight**.
2. Press **Run workflow**, leave "Rehearsal" unticked, and press the green button.
3. It takes about ten minutes. A green tick means the upload reached Apple. Apple then checks
   the build by itself for a few minutes more, and emails you if it refuses it; forward that
   email's text if one arrives.

## Step 6: install it

1. Install **TestFlight** from the App Store on your iPhone, signed in with the same Apple ID.
2. In App Store Connect open the app, then the **TestFlight** tab. The build appears after
   Apple has processed it, usually within half an hour.
3. Apple should not ask about encryption: the app already carries your answer, that it uses
   only the encryption built into iOS (the date check to apple.com, file protection, and
   checking invite codes). If "Missing Compliance" appears anyway, press **Manage** and give
   that same answer.
4. Under **Internal Testing** press **+**, create a group, add yourself, and add the build.
5. Open TestFlight on the phone and install SwingLab. The watch app is offered from the Watch
   app on the phone once the iPhone app is installed.

Each build works for 90 days. To update, run **Send to TestFlight** again.

## Letting other people try it

- **Internal testers** (up to 100) must be added as users of your developer account.
- **External testers** (up to 10,000) only need an email invitation or a public link, but Apple
  reviews the first build before they can install it.

Either way they still get three free analyses a month unless you give them an invite code.

## If it fails

Send the name of the failed step. Likely first-time problems:

- **"No devices" during "Build and sign".** Likely on a brand-new account. Signing may insist
  that at least one iPhone is registered with the account, and nothing has registered yours.
  The fix is to add it by hand: developer.apple.com/account, **Certificates, IDs & Profiles**,
  **Devices**, **+**, and enter a name and the phone's identifier (a long code Apple calls the
  UDID; on a Windows PC the "Apple Devices" app shows it when you click the phone's serial
  number). If the error mentions the watch as well, the Apple Watch is added the same way.
  Then run the build again.
- The key's access level was not Admin, so it could not create signing certificates.
- The app entry in step 2 was not created, or uses a different identifier.
- The watch app's identifier or its HealthKit permission was not registered automatically.
- Signing leaves one "development certificate" behind in the account on every run. If Apple
  starts refusing new ones, old ones need deleting under Certificates, IDs & Profiles.
