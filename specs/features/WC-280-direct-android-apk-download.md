---
# Feature spec: the only input the AI factory accepts. The owner writes and
# approves it. Lint: bash scripts/factory/check-spec.sh <file>
id: WC-280
title: Offer the Android app as a direct APK download on the website
status: approved
risk_tier: T2
roles:
  farmer: unaffected
  trucker: unaffected
  buyer: unaffected
platforms: [mobile, web]
web_na_reason: ""
languages: [en, am, om]
scope:
  paths:
    - website/src/components/DownloadCTA.astro
    - website/src/i18n/en.json
    - website/src/i18n/am.json
    - website/src/i18n/om.json
    - mobile/lib/core/config/app_update.dart
    - mobile/lib/shared/widgets/app_update_banner.dart
    - mobile/lib/shared/l10n/app_en.arb
    - mobile/lib/shared/l10n/app_am.arb
    - mobile/lib/shared/l10n/app_om.arb
    - mobile/lib/shared/l10n/app_localizations*.dart
    - mobile/test/core/config/app_update_test.dart
    - mobile/test/shared/widgets/app_update_banner_test.dart
    - TASK.md
non_goals:
  - Any file under .github/ (the release workflow and the website deploy are built by hand, see below)
  - The release keystore, GitHub secrets and the Google developer registration
  - A QR code on the download section (built by hand, it needs guarded website files)
  - Google Play, App Store or Huawei AppGallery listings
  - An iOS build
  - An in-app updater that installs the APK itself (REQUEST_INSTALL_PACKAGES)
  - A proactive "new version available" notice in the app
  - Any change under infra/, server/ or admin/
  - Android App Links and assetlinks.json (the app only uses its custom scheme)
  - A separate applicationId for dev builds
source: "Jira WC-280"
approved_by: "mitikutesh"
approved_at: "2026-12-22"
---

# WC-280: Offer the Android app as a direct APK download on the website

## Problem

Nobody can install the Android app. The download section of the website
(`website/src/components/DownloadCTA.astro`, shown on Home, About and How it
works) holds a button that is not a link and says "Coming soon on Google
Play". No release build has ever been produced: CI only builds debug APKs,
and without the `RELEASE_STORE_*` env vars `mobile/android/app/build.gradle`
builds an unsigned release APK, which Android refuses to install. The in-app
update banner (`AppUpdateBanner`, FUP-75) sends users to a Play Store page
that does not exist (WC-11, FUP-242). The owner wants a direct download from
the website so that the first users do not wait for a Play review. Jira
WC-280.

## Scope

This spec is the part the factory builds: the website's download section and
the app's update banner. The release workflow that produces the APK is built
by hand (see "Built by hand, outside this spec"), because the factory never
changes a file under `.github/`.

**The published files this spec relies on.** The release workflow publishes,
on the website of each environment:

- `/downloads/weredaconnect.apk`: the latest APK, one universal file for
  arm64 and 32-bit phones, served with the download name `WeredaConnect.apk`
- `/downloads/version.json`: an object with `versionName` (string),
  `versionCode` (number), `sizeBytes` (number), `sha256` (hex string),
  `minAndroid` (string, for example "8.0"), `releasedAt` (ISO 8601) and `url`

**Website.** `DownloadCTA.astro` gets a real link to
`/downloads/weredaconnect.apk` in place of the "Coming soon" button. Next to
it: the version, the file size in MB and "Android 8.0 or newer", read from
`/downloads/version.json` in the browser. Under it: three or four numbered
install steps (open the downloaded file, allow installs from the browser,
what the Play Protect prompt means and that it is expected), the SHA-256
behind a "Verify the file" disclosure, and a line for visitors who are not on
Android that points to the web app. The link is plain HTML and works without
JavaScript. No new dependency: `website/package.json` is not in scope.

**App.** On the phone, the update banner's button opens the APK address of
the build's environment in the browser, which starts the download:

- development: `https://dev.weredaconnect.com/downloads/weredaconnect.apk`
- staging: `https://staging.weredaconnect.com/downloads/weredaconnect.apk`
- production: `https://www.weredaconnect.com/downloads/weredaconnect.apk`

`AppStore.playStorePage` and every Play Store address go away. The hint line
under the button is reworded. On web the button still reloads the page
(`reloadLatestWebApp`); nothing there changes. The tests in
`mobile/test/core/config/app_update_test.dart` and
`mobile/test/shared/widgets/app_update_banner_test.dart` follow.

**TASK.md** gains the row.

## Non-goals

- Nothing under `.github/`, no keystore, no secrets.
- No QR code in this spec.
- No store listing of any kind, and no iOS build.
- The app does not install its own updates: it hands the download to the
  browser.
- The app does not learn about a new version by itself. The banner still
  shows only after the server refuses an order from a build below
  `MIN_ORDER_APP_BUILD`.
- No change to infra, server or admin.
- Dev and production builds keep the same `applicationId`.

## Offline behavior

The banner already shows from a flag kept on the device, so it shows offline.
Its button hands an address to the browser; offline the browser cannot load
it, the app changes nothing, and every screen and all local data stay usable,
as today. The website download itself needs a connection. The download link
is plain HTML, and the script that reads `version.json` is small and may
fail without breaking the link.

## Localization

App, in `app_en.arb`, `app_am.arb` and `app_om.arb`:

- `appUpdateBannerStoreHint` is reworded: the button downloads the latest
  WeredaConnect from the WeredaConnect website; open the downloaded file to
  install it.

Website, in `website/src/i18n/en.json`, `am.json` and `om.json`:

- `downloadCta.playStore` and `downloadCta.comingSoon` are removed.
- New `downloadCta` keys: the button label, the version and size line, the
  Android requirement, each install step, the Play Protect note, "Verify the
  file", and the line for visitors who are not on Android.

Amharic and Oromo text needs a native review.

## Acceptance scenarios

The website has no test suite. AC-1 to AC-3 are checked on the output of
`npm run build` in `website/` (the files under `website/dist/`).

### AC-1: The download button is a real link in every language

- **Given** the built website
- **When** the Home, About and How it works pages are read in English,
  Amharic and Afan Oromo
- **Then** the download section of each holds a link to
  `/downloads/weredaconnect.apk`, and no page holds the words "Coming soon"
  or "Google Play"

### AC-2: The page shows what will be downloaded

- **Given** `/downloads/version.json` answers with a version, a size and a
  SHA-256
- **When** a visitor opens the download section
- **Then** the page shows the version, the file size in MB and "Android 8.0
  or newer", and the SHA-256 under "Verify the file" equals the one in
  `version.json`

### AC-3: The link works without the version file

- **Given** `/downloads/version.json` cannot be fetched or is not valid JSON,
  or JavaScript is off
- **When** a visitor opens the download section
- **Then** the download link is still there and works, and no empty version,
  size or checksum text is shown

### AC-4: The install steps are in every language

- **Given** the built website
- **When** the download section is read in English, Amharic and Afan Oromo
- **Then** each shows the numbered install steps, the Play Protect note and
  the line for visitors who are not on Android, in that language, and no
  `downloadCta` key is missing from any of the three files

### AC-5: The update banner starts the download on the phone

- **Given** a Farmer, a Trucker or a Buyer on the phone, with the update
  banner showing, in a build of the development environment
- **When** the user taps Update
- **Then** the app opens
  `https://dev.weredaconnect.com/downloads/weredaconnect.apk` outside the
  app, and no Play Store address is opened

### AC-6: The download address follows the environment

- **Given** builds of the development, staging and production environments
- **When** the download address is read
- **Then** it is the `/downloads/weredaconnect.apk` address of
  `dev.weredaconnect.com`, `staging.weredaconnect.com` and
  `www.weredaconnect.com`

### AC-7: The web update button is unchanged

- **Given** the web app, with the update banner showing
- **When** the user taps Reload page
- **Then** the page reloads with the latest app, as before, and no download
  address is opened

### AC-8: The banner still never blocks

- **Given** the phone, with the update banner showing
- **When** the user taps Update and nothing can open the address
- **Then** the banner stays, and the screen under it keeps its state and
  stays usable

### AC-9: Role visibility still holds

- **Given** a Farmer, a Trucker and a Buyer, each with their own listings
- **When** each of them sees the update banner and taps Update
- **Then** the Farmer sees only own crops, the Trucker only own trips, and the
  Buyer all crops and all trips, as before

## Built by hand, outside this spec

Not factory work. The owner does these, in this order, in ordinary PRs.

1. **Google registration.** Decided: the free limited distribution account
   for the dev pilot (it has a small device cap); the full account before
   real users install. Confirm the rules on Google's own pages first.
   for the dev pilot (it has a small device cap)
2. **Keystore.** Add `*.jks`, `*.keystore` and `key.properties` to
   `.gitignore`, create the release keystore, back it up in two places
   outside GitHub, set `ANDROID_KEYSTORE_BASE64`, `RELEASE_STORE_PASSWORD`,
   `RELEASE_KEY_ALIAS` and `RELEASE_KEY_PASSWORD`.
3. **`release-android.yml`.** Started by hand only, with an `environment`
   input and the dart-defines of `deploy-webapp.yml`. One universal APK. It
   publishes the files listed under Scope, keeps the three newest versioned
   APKs and invalidates `/downloads/*`. Checks:
   - an unsigned build, or one with another certificate, fails the job and
     changes nothing under `downloads/`;
   - a `versionCode` not higher than the published one fails the job and
     changes nothing under `downloads/`;
   - after a good run the APK's size, SHA-256 and version equal
     `version.json`, and its content type is
     `application/vnd.android.package-archive`;
   - the APK is under 50 MB.

4. **`deploy-website.yml`.** Exclude `downloads/*` from the `--delete` sync.
   Check: a website deploy after a release leaves `downloads/` unchanged.
5. **QR code.** Decided: wide screens show a QR code of the download page.
   It needs a new website dependency or image files, which are guarded.
6. **Phone checks**, recorded by the owner (decided: a recorded manual check
   is enough):
   - the download installs on an Android 8 or newer phone on mobile data;
   - version N+1 installed over version N keeps the login, the local data
     and the queued changes;
   - the release build runs the core marketplace flow as Farmer, Trucker and
     Buyer, with biometric login, the QR scanner, a crop photo, live trip
     sharing and a push notification; `proguard-rules.pro` changes if R8
     breaks one of them.
7. **Runbooks** in `.ai/deployment.md`: release (bump the version, run the
   workflow, verify, roll back) and keystore (backups, rotating the secrets,
   a leaked key).

Decided for the pilot: the APK on `dev.weredaconnect.com` talks to the dev
API and cannot sit beside a production build on one phone. Accepted.
