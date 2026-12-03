# Security

Known security issues in E o Balaio? and the work needed to close them.
Severities follow the review of 2026-12-03.

| # | Issue | Severity | Status |
|---|-------|----------|--------|
| 1 | Live feed travels over plain HTTP and can be tampered with | High | Open |
| 2 | Mobilibus access key is embedded in the app and the repository | Low (High if the key is not officially public) | Needs confirmation |
| 3 | Release APK is signed with the debug key | Medium | Open |
| 4 | CI workflow lacks supply-chain hardening | Medium | Open |
| 5 | A crafted feed payload makes the decoder throw | Low | Open |
| 6 | Development proxy allows any web origin | Low | Open |
| 7 | Untracked attachments folder can be committed by accident | Low | Open |
| 8 | Typed destinations are sent to OpenStreetMap Nominatim | Privacy | Open |
| 9 | Favorites stored in SQLite | Informational | No action |

---

## 1. Live feed travels over plain HTTP — High

The vehicle positions come from `http://realtime4.mobilibus.com/...`. The
provider does not serve HTTPS (port 443 refuses connections), so every request
and response is readable and editable by anyone on the same network, such as a
public Wi-Fi.

To make this work, the app turns off cleartext protection for every domain:

- `android/app/src/main/AndroidManifest.xml`: `android:usesCleartextTraffic="true"`
- `ios/Runner/Info.plist`: `NSAppTransportSecurity` → `NSAllowsArbitraryLoads = true`

**Impact.** An attacker on the network can show riders fake buses and wrong
arrival times, or send malformed data that stops the live map (see #5). Because
the exemption is global, any future `http://` request in the app would also be
allowed without warning.

**Tasks**

- [ ] Limit the Android exemption to the feed host: add
      `android/app/src/main/res/xml/network_security_config.xml` allowing
      cleartext only for `realtime4.mobilibus.com`, reference it with
      `android:networkSecurityConfig`, and remove `usesCleartextTraffic`.
- [ ] Limit the iOS exemption: replace `NSAllowsArbitraryLoads` with an
      `NSExceptionDomains` entry for `realtime4.mobilibus.com`.
- [ ] Deploy a server-side proxy that fetches the feed over HTTP and serves it
      to the app over HTTPS (see `tool/eob_proxy.dart` for the current
      development version and #6 before deploying it).
- [ ] Point the native builds at the proxy: make
      `lib/features/live_tracking/data/api_endpoint_native.dart` read the URL
      from `--dart-define`, like the web endpoint does.
- [ ] Once all builds use the proxy, remove both cleartext exemptions.

## 2. Mobilibus access key embedded in the app and repository — Low, pending confirmation

The feed URL, including its `accesskey`, is hardcoded in
`lib/core/config/app_constants.dart` and `tool/eob_proxy.dart`. The repository is
public and the key is also in its git history.

| Build | Contains the key? |
|-------|-------------------|
| Android, iOS, macOS, Windows, Linux | Yes, via `api_endpoint_native.dart` (confirmed in the debug APK) |
| Web | No; it calls the proxy set by `EOB_PROXY_URL` |

**If the provider publishes this key openly**, it is an identifier rather than a
secret and its exposure leaks nothing. Two risks remain:

- Every install shares one key and polls every 20 seconds. If the provider
  rate-limits or blocks the key, the live map stops for all users, and changing
  the key needs a new release.
- Public data is not always licensed for use inside an app.

**If the key is not officially public**, treat this as High: anyone can take it
from the APK or the git history and use your quota.

**Tasks**

- [ ] Confirm where the key comes from: is this exact key published by the
      provider (for example on PBH's open-data portal)?
- [ ] Read the provider's terms of use and confirm that app use and sharing
      the key are allowed.
- [ ] If the key is not public: ask Mobilibus for a new key, keep it only on
      the proxy from #1, and remove it from the source code. Removing it from
      the code does not remove it from git history, so the new key is required.
- [ ] Either way: move the key out of the source, into the proxy's environment
      or a `--dart-define`, so it can change without editing code.

## 3. Release APK is signed with the debug key — Medium

`android/app/build.gradle` uses `signingConfig = signingConfigs.getByName("debug")`
for release builds, and CI publishes that APK as `release-apk`.

**Impact.** A debug-signed APK gives no real proof of who built it, so users
cannot tell a lookalike from the real app. Google Play does not accept it, and
updates break whenever the signing key changes.

**Tasks**

- [ ] Create a release keystore and keep it out of git (add `*.jks`,
      `*.keystore` and `key.properties` to `.gitignore`).
- [ ] Add a `release` signing config that reads `android/key.properties`.
- [ ] In CI, store the keystore (base64) and its passwords as GitHub secrets,
      and write them to disk only during the build.
- [ ] Change `applicationId` from `com.example.eob` to a real package name
      before the first store release; it cannot change afterwards.

## 4. CI workflow lacks supply-chain hardening — Medium

In `.github/workflows/build.yml`:

- Actions are pinned to tags (`actions/checkout@v4`, `actions/setup-java@v4`,
  `subosito/flutter-action@v2`, `actions/upload-artifact@v4`), which their
  owners can move to new code.
- There is no `permissions:` block, so the job token gets the repository
  default.
- Flutter is installed from the moving `stable` channel.

**Tasks**

- [ ] Pin every action to a full commit SHA, with the version in a comment.
- [ ] Add `permissions: contents: read` at the top of the workflow.
- [ ] Pin `flutter-version` in the Flutter setup step.
- [ ] Add `flutter analyze` and `flutter test` steps before the build.
- [ ] Optionally enable Dependabot for GitHub Actions and pub dependencies.

## 5. Crafted feed payload makes the decoder throw — Low

In `lib/features/live_tracking/data/gtfs_realtime_decoder.dart`, a varint length
that wraps to a negative number passes the bounds check, and `sublistView`
throws a `RangeError`. A 14-byte payload reproduces it. The live tracking
controller catches the error, so the result is a live-data outage, not a crash.
Through #1, an attacker on the network can trigger it.

Related gaps: `NaN` coordinates pass the `latitude.abs() > 90` check, and there
is no limit on the response size.

**Tasks**

- [ ] Add a failing test with the negative-length payload.
- [ ] In `_fields`, reject a length that is negative or extends past the end
      of the data.
- [ ] Reject coordinates and headings that are not finite (`isFinite`).
- [ ] Reject responses above a size limit before decoding
      (`lib/features/live_tracking/data/eob_repository.dart`).

## 6. Development proxy allows any web origin — Low

`tool/eob_proxy.dart` sends `Access-Control-Allow-Origin: *`. It listens only on
the loopback interface, which is good, but while it runs any website open in
the developer's browser can read the feed through it. Deployed as it is, it
would be an open relay for the key with no rate limit.

**Tasks**

- [ ] Replace `*` with an allow-list of the app's own origins, read from the
      environment.
- [ ] Read the upstream URL and key from the environment instead of the source.
- [ ] Before deploying: add rate limiting, a response size limit and
      a short cache, so many users share one upstream request.

## 7. Untracked attachments folder — Low

`.codex-attachments/` holds screenshots and is not in `.gitignore`. Screenshots
of a transit app often show locations.

**Tasks**

- [ ] Add `.codex-attachments/` to `.gitignore`.

## 8. Destinations sent to Nominatim — Privacy

Addresses typed in the trip planner are sent to `nominatim.openstreetmap.org`
over HTTPS. The rider's GPS location is not sent. Map tiles are loaded from
`tile.openstreetmap.org`.

**Tasks**

- [ ] Write a privacy policy that names OpenStreetMap as a recipient of typed
      addresses and explains that location is used only on the device. App
      stores require one because the app requests location.
- [ ] Check usage against the Nominatim and OpenStreetMap tile usage policies;
      heavy use needs a self-hosted or commercial geocoder and tile server.

## 9. Favorites stored in SQLite — Informational

`lib/features/live_tracking/data/favorites_repository.dart` stores only line
codes in an app-private database. Queries use placeholders, so SQL injection is
not possible. No encryption is needed for this data. No action required.

---

## Not yet reviewed

- Known vulnerabilities in pub dependencies: the Flutter tooling does not report
  advisories. Check `pubspec.lock` against the GitHub Advisory Database or
  enable Dependabot (see #4).

## Reporting a vulnerability

Do not open a public issue for security problems. Report them privately via
GitHub's "Report a vulnerability" option on this repository's Security tab.
