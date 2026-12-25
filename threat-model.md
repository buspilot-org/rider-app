# Threat model — Buspilot rider app

## 1.1 Header

- **Project**: the Buspilot rider app (buspilot-org/rider-app): the Flutter
  app for parents, students and passengers, published as "Buspilot"
  (`org.buspilot.rider`) on Google Play. It shows arrival times, keeps the
  stops a rider follows and receives arrival alerts. The same code builds
  for iOS, which has no store release and no push yet.
- **Version binding**: commit `0c7bec13470838dd92df0918ca31e70af7c4a2da` on
  `main` (2026-12-15, buspilot-org/rider-app#156, "CI: Flutter 3.50.2"),
  version `1.0.0+19`. The repository has no release tags, so the model is
  bound to the commit. A report against a later commit is triaged against the
  model as it stood at that commit.
- **Date / author**: 2026-12-16, written for the maintainer in draft-first
  mode; the maintainer answered all three waves (Q1–Q14) on 2026-12-16.
  Tracking:
  buspilot-org/rider-app#65, part of buspilot-org/internal#29.
- **Generation metadata**: produced with AI assistance. Model/agent: Claude
  Opus 5.5 (`claude-opus-5-5`) in Claude Code; effort: default. Skills used:
  the Alpha-Omega `threat-model` plugin, version 1.2.1 at commit
  `192fd60cd0afe8851128ce4c68ed68c174c11948` (orchestrator plus
  `threat-model-recon`, `threat-model-surface`, `threat-model-interview` in
  draft-first mode, `threat-model-authoring`, `threat-model-backtest`,
  `threat-model-sidecar`), and the Geolonia question bank
  (`geolonia-skills:threat-model-geolonia`), sections A (hosted service, read
  from the client's side), C (multi-tenant service, as a client of one), D
  (published artefacts, for the area files the app reads), E (GitHub Actions,
  for the check job) and G (meta). No MCP servers were used; two fresh
  read-only subagents reviewed the text (before the waves were sent and
  before ready), and their findings were applied (pilot notes,
  "Fresh-subagent review").
- **Reporting cross-reference**: a finding that violates a §1.11 property
  is reported privately through GitHub's private vulnerability reporting for
  this repository, which is enabled, as `SECURITY.md` says; not in a public
  issue. A finding that
  lands in §1.3 or §1.12 is closed citing this document once the cited claim
  is **documented** or **maintainer**.
- **Status**: accepted, 2026-12-16 (answers), in buspilot-org/rider-app#158. The maintainer answered the three
  waves (Q1–Q14) on 2026-12-16, accepting every proposed answer; the claims
  they ratified carry *(maintainer, 2026-12)* and no **inferred** or
  **assumption** tag remains. Closure constraint: an **inferred** claim may
  escalate a report but never close it, and an **assumption** closes only
  what the triage policy below permits.
- **Revisions**: the rest of the model is still bound to the commit above.
  - 2026-12-16, buspilot-org/rider-app#161: the app keeps its data out of
    Android backups and device-to-device transfer; `P-NO-BACKUP` added,
    `D-DEVICE-DATA` narrowed to the unlocked phone and iOS backups. These
    claims hold from the commit that merges pull request #163 (closes
    #161) on.
  - 2026-12-16, buspilot-org/rider-app#162: "Delete my data" also resets
    MapLibre's tile cache; `P-DELETE-MY-DATA`, `D-DEVICE-DATA`, §1.5 "On
    the phone" and §1.16 changed to match. These claims hold from the
    commit that merges pull request #164 (closes #162) on.
  - 2026-12-24, buspilot-org/rider-app#206: §1.5 (outbound network, on the
    phone) and `D-DEVICE-DATA` name the signed-in area files and
    the cached catalog where they are since buspilot-org/rider-app#199. No
    property changed.
- **Triage policy**: `strict`, by maintainer ruling (2026-12-16), as for the
  server and Office models. An **assumption** escalates and never
  closes. See §1.17.
- **Provenance legend**: *(documented, source)* = stated in the named source
  of this repository (README, a source file's header or doc comment, a
  manifest comment) or of a sibling model; *(maintainer, YYYY-MM)* =
  confirmed by the maintainer in answer to this process;
  *(assumption, QN)* = a conservative default the author applies now, to be
  ratified by question `QN` in §1.18 (none present in this revision);
  *(inferred, QN)* = reasoned from code or settings without a committed
  statement, open as question `QN` in §1.18 (none present in this
  revision).
  The design notes in the private repository buspilot-org/internal are not
  cited: a reader of this public repository cannot check them. README
  sources are cited by their heading or by the bold label of the paragraph
  that holds them (for example README "Push" is the paragraph that starts
  with **Push:** under "Code layout").
- **Glossary**: a short plain-language glossary is at the end of this
  document (Appendix A).
- **Confidence**: 137 documented / 68 maintainer / 0 inferred / 0 assumption.
  Counted as the plugin's validator counts, over §1.2 to §1.19: one count per
  parenthesised tag, by its first kind; the tags in this header and its
  legend are not counted.
- **Backtest note**: no historical corpus was available; the backtest routed N synthesized cases only (N = 18). The repository has no advisories, no issues labelled security and no issues closed as "by design"; the one privacy-related fix in its history (buspilot-org/rider-app#114, the privacy text listed less than the server stores) changed user-facing text, not code, and is the model for one synthesized case. The 18 cases cover all 7 in-scope families, the out-of-scope seed (the server) and the three project-specific dimensions, in 17 clusters. Dispositions: 5 `VALID`, 1 `VALID-HARDENING`, 1 `KNOWN-NON-FINDING`, 6 `BY-DESIGN: property-disclaimed`, 2 `OUT-OF-MODEL: adversary-not-in-scope`, 1 `OUT-OF-MODEL: trusted-input`, 1 `OUT-OF-MODEL: unsupported-component`, 1 `OUT-OF-MODEL: dependency-contract`, 0 `OUT-OF-MODEL: non-default-build`, 0 `MODEL-GAP`. Fail-safe figure: 0 of 0 historically-fixed items route to a closing disposition (there are none). All 12 closing routes close, each licensed by a **documented** or **maintainer** claim; none escalates. The 7 that escalated in the draft (a restored backup, map requests, IDs in stream URLs, certificate trust, the push installation ID, an absolute URL in the area catalogue, malware on a rooted phone) close since the maintainer's answers of 2026-12-16; the cases in the changed areas (Q5, Q6, Q8 to Q12) were routed again after the waves, with the same dispositions. No contradictions, because there is no historical call to contradict. The routing table is producer-side (`.threat-model/backtest.md`, ignored by git); the figures here are its only published part.
- **Sibling models**: the server model in buspilot-org/server
  (`threat-model.md`, accepted 2026-12-02 in buspilot-org/server#83) covers
  everything the app reaches on the server: row-level security, the RPCs
  the app calls, anonymous accounts and their limits, the Engine's live API
  and topic stream, the public area files, push sending and retention. This
  model cites it by property ID (for example "server `P-STAFF-NO-FOLLOWS`")
  and does not re-derive it. The Office model in buspilot-org/office
  (`threat-model.md`, accepted 2026-12-02) describes the invite QR codes and
  public stop and route sheets that this app reads, from Office's side. The
  crew app (buspilot-org/vehicle-app#76) and the website
  (buspilot-org/website#36), which serves the files that verify the app's
  links, get models of their own.

Buspilot tracks privately operated buses (schools, kindergartens, driving
schools, hotel shuttles, sports clubs) and tells riders and parents when the
bus arrives. The rider app is how a family follows its stop: it needs no
account and no personal data, a rider joins an operator with an invite code
or QR code, and alerts are computed on the server without the phone's
location *(documented, README introduction: "No account and no personal
data: join an operator with an invite code or QR code")*. What the phone may
see is decided by the server's row-level security *(documented, README
"Data": "row-level security decides what the anonymous device sees")*.

> **Triager quick-start.** Given an inbound finding:
> 0. Read the triage policy above (`strict`). It decides what an
>    **assumption** may do in step 8.
> 1. Locate the sink → look up its row in the §1.7 input-trust table (or the
>    §1.8 output statement, for "downstream may assume X" findings).
> 2. Locate the contract dimension → for numeric domain and representational
>    limits, failure/exception atomicity, recursive or cyclic topology,
>    callback/collaborator execution, serialization/reconstruction,
>    reference/object lifecycle, concurrency/reentrancy, resource
>    complexity, or the project-specific `x-rider-location`,
>    `x-link-handling` and `x-outbound-requests` dimensions, follow the
>    component's row in the §1.7 matrix to its owning claim.
> 3. Check the required attacker capability and control kind against
>    §1.7/§1.10; distinguish data from size, rate, resource name, serialized
>    state and collaborator behaviour.
> 4. Check the affected component against §1.2/§1.3, and any required
>    configuration against §1.6.
> 5. If the root cause is on the server (row-level security, an RPC, the
>    Engine, push sending, retention), triage it against the server model;
>    if it is in a dependency or a platform (Supabase, Firebase, Google Play,
>    Android, iOS, Flutter, MapLibre, Cloudflare Turnstile), apply §1.9.
> 6. Apply §1.17's precedence order, beginning with an exact §1.15 match.
> 7. Assign exactly one §1.17 disposition, citing the licensing section and
>    its provenance. If none fits, assign `MODEL-GAP` and trigger §1.16; do
>    not improvise.
> 8. **Before closing, check the provenance of the claim that licenses the
>    close.** This gate applies to every `OUT-OF-MODEL: *`, `BY-DESIGN: *`
>    and `KNOWN-NON-FINDING` route; `VALID` and `MODEL-GAP` are unaffected.
>    - **documented** or **maintainer** → close.
>    - **inferred** → **escalate, never close**, under either policy.
>    - **assumption** → escalate under `strict` (this model). Under `relaxed`
>      it licenses only a **provisional** close for `trusted-input`,
>      `adversary-not-in-scope`, `unsupported-component`,
>      `non-default-build` or a non-security-critical `property-disclaimed`.
>    - An **assumption** never closes `KNOWN-NON-FINDING`, a
>      security-critical `property-disclaimed` or `dependency-contract`.
>    - A disclaimer that rests on the **absence** of a statement never closes
>      a security-critical report, whatever its tag. §1.12 marks the basis of
>      each disclaimer.
>    Record the outcome as `closed`, `provisional` or `escalated` (§1.17).
>    An escalated finding keeps its disposition; it is not a `MODEL-GAP`.

## 1.2 Scope and intended use

The rider app is a client of the one hosted Buspilot service. It holds no
data of other riders and no key beyond the publishable key and the session
of its own anonymous account. Every read and write goes to the Supabase
project the build names, and the server's row-level security decides what
the device may see and change *(documented, README "Data")*. The app also
talks to the Engine's live API and topic stream, follows routes on the
Engine's Centrifugo channels, downloads the public area
files, loads the map style and its tiles, and registers for push with
Firebase *(documented, README "Keeping it current", "Push", "Open
timetables")*.

What the app decides itself, and what this model therefore covers, is: which
links and QR codes it accepts and what opening one does; what it sends where
(the access token, the push identifier, the phone's position); what it keeps
on the phone and what "Delete my data" removes; how it renders text and
images that operators wrote; what a push message can make it do; and who can
change what reaches riders' phones. Whether the device may read a route,
follow a stop or join an operator is decided by the server (server
`P-TENANT-RLS`, `P-INVITE-CODE-HASHED`, `P-PUBLIC-ONLY-BY-VISIBILITY`),
never by the app *(maintainer, 2026-12)*. A report that a device can read another
device's follows, or a route it may not see, is a server report even when it
is found through the app (§1.3).

The supported deployment is the Android app built from `main` with the
release script and uploaded to Google Play; iOS builds are for development
until an App Store release *(maintainer, 2026-12)*. The app is AGPL and can be
built for another Supabase project.

Roles, as this model uses them *(maintainer, 2026-12)*:

- **Rider**: whoever uses the app on a phone, signed in as an anonymous
  Supabase account that the app creates on the first start *(documented,
  `lib/src/data/supabase_api.dart` comment on `_signIn`: "One anonymous
  sign-in at a time")*. Trusted for their own device; untrusted towards
  every other device and operator.
- **Member**: a rider whose device joined an operator with an invite code,
  or added a public route from a link; what they see is the server's
  decision (server `P-LIVE-MIRRORS-RLS`).
- **Link or QR author**: anyone who prints a QR code, sends a link, or
  makes a Play store link with a referrer. Office makes the real ones
  (Office model §1.8); anyone can make one that looks like them.
- **Operator staff**: write the text, links and images riders see (route
  and stop names, posts, contact links, branding) through Office; they
  cannot read follows (server `P-STAFF-NO-FOLLOWS`).
- **Operator of the deployment** (the Buspilot team): holds merge rights on
  `main`, the upload key, the Play Console, the Firebase project, the
  Supabase project and the Engine. Trusted; has already won.
- **Platforms**: Google Play, Firebase Cloud Messaging, Android and iOS,
  Supabase, the Engine (with the Centrifugo server next to it), the map
  style and tile hosts, Cloudflare Turnstile. Trusted collaborators (§1.9).

### Component families

| Family | Representative entry point | Touches outside the process | In model |
| --- | --- | --- | --- |
| `identity` | anonymous sign-in with the optional Turnstile captcha (`lib/src/ui/captcha_view.dart`), the session kept by `supabase_flutter`, the device row, "Delete my data" (`lib/src/ui/privacy_screen.dart`) | Supabase Auth and the Data API; Cloudflare Turnstile in a web view | yes |
| `links` | app links and the initial link (`lib/main.dart`), the QR scanner (`lib/src/ui/scan_screen.dart`), invite links (`lib/src/data/invite_link.dart`), public stop and route links (`lib/src/data/public_link.dart`), the Play install referrer (`MainActivity.kt`) | the server's `redeem_invite_code`, `resolve_public_code`, `join_public_route`, `join_public_route_ref` | yes |
| `follows-push` | follows and alert settings, push opt-in and FCM registration (`lib/src/state/device_registration.dart`, `lib/src/push/`), notification channels, push messages (`PushAlert.fromData`) | Firebase Cloud Messaging, `device.push_token` | yes |
| `catalog-live` | catalog reads (`lib/src/data/supabase_api.dart`), the Engine's live API and topic stream (`lib/src/data/live_api.dart`, `lib/src/state/topic_feed.dart`), route channels on Centrifugo (`lib/src/state/route_channels.dart`, `lib/src/data/channel_client.dart`), polling fallbacks, the local cache (`lib/src/state/local_store.dart`), the minimum build check | the Supabase project, the Engine and its Centrifugo | yes |
| `areas-nearby` | area file downloads and cache (`lib/src/area/area_service.dart`), search and planning on the phone, "Stops near you" with the phone's position (`lib/src/platform/device_position.dart`) | the Engine's public area endpoints; the platform location service | yes |
| `render` | screens that show operator text, contact links, branding images (`lib/src/data/branding.dart`), open-data credits, maps (MapLibre with the Buspilot styles) | the map style host and the tile hosts it names; other apps through `url_launcher` | yes |
| `release` | `pubspec.yaml` version, `android/app/build.gradle.kts` signing, `tool/build_android_release.sh`, `tool/play_upload.sh`, the check workflow (`.github/workflows/check.yml`), Dependabot | Google Play, GitHub Actions, pub.dev | yes |
| tests and tooling | `test/`, `integration_test/`, `tool/fake_live_trips.sh`, `tool/check_file_sizes.dart`, `config/example.json` | a local Supabase stack | no (§1.3) |

## 1.3 Out of scope (explicit non-goals)

- **The server.** Row-level security, grants, the RPCs (`redeem_invite_code`,
  `resolve_public_code`, `join_public_route`, `join_public_route_ref`, `delete_my_device`, `my_routes`, `catalog_changes`),
  anonymous accounts and their limits, the Engine's live API, topic stream
  and area files, push sending, and retention are covered by the server
  model (§1.1). A report that the app lets a device do something the server
  should refuse is a server report: the app's checks are for the rider, not
  a control (§1.12 `D-CLIENT-CHECKS-ADVISORY`) *(documented, README
  "Data")*.
- **The other clients and the website**: Office (which makes the invite and
  public QR codes), the crew app, and the website (which serves the web
  pages behind the same links and the files that verify app links) have
  models of their own *(documented, README "Invite links": "both served by
  the website, website#9")*.
- **Tests and tooling** (`test/`, `integration_test/`,
  `tool/fake_live_trips.sh`, which writes fake trips into the **local**
  database, `tool/check_file_sizes.dart`): not shipped *(documented, README
  "Development", "Tests")*. A finding there is `OUT-OF-MODEL:
  unsupported-component`.
- **The platforms themselves**: Google Play, Firebase, Android, iOS,
  Supabase, Cloudflare; trusted (§1.9).
- **Things not built**: push on iOS and an App Store release *(documented,
  README "Push": "Without Firebase (iOS for now, or if it fails to start)
  the app works without push")*; accounts with a name or email; a rider
  web app. A report about them is a §1.16 trigger once they exist.
- **The rider's own phone**: malware, a rooted phone, another person who
  holds the unlocked phone, and on iOS the phone's own backups (see
  `D-DEVICE-DATA`) are out of layer *(maintainer, 2026-12)*.
- **Work in progress**: open pull requests that change caching, polling and
  push-token writes (buspilot-org/rider-app#142, #143, #146) are not in the
  bound commit; they are §1.16 triggers when they land.

## 1.4 Trust boundaries and data flow

```mermaid
flowchart LR
  subgraph Phone["Rider's phone (app sandbox)"]
    APP[Rider app] --- SP[(shared preferences:\nsession, settings, cache)]
    APP --- AF[(support dir:\narea files)]
    LOC[Location service] -. one fix, app open .-> APP
  end
  LINK[Links, QR codes,\nPlay referrer] --> APP
  subgraph Supabase["Supabase project"]
    AU[Auth]
    PR[Data API + RPCs\nRLS]
  end
  EN[Engine\n/v1/live, /v1/public]
  FCM[Firebase Cloud Messaging]
  MAP[Map style host\n+ tile hosts]
  TS[Cloudflare Turnstile]
  APP -- captcha token --> AU
  TS -- web view --> APP
  APP -- publishable key + access token --> PR
  APP -- access token in header --> EN
  APP -- area files, no token; signed-in area files, token --> EN
  APP -- register, FID --> FCM
  FCM -- push messages --> APP
  EN -- sends via --> FCM
  APP -- style, tiles --> MAP
  GH[main on GitHub] --> BUILD[maintainer's build\n+ upload key] --> PLAY[Google Play] --> APP
```

Boundaries, each a trust transition *(documented, README "Data", "Keeping
it current", "Push", "Open timetables", "Release (Android)")*:

1. **Link, QR code or referrer → app.** Whatever another person printed,
   sent or put into a store link reaches the parsers in `links`; only
   Buspilot invite and public links are accepted (§1.11 `P-LINKS-STRICT`).
2. **App → Supabase.** Every request carries the publishable key and, once
   signed in, the anonymous account's access token; row-level security
   decides (server `P-TENANT-RLS`, `P-STAFF-NO-FOLLOWS`).
3. **App → Engine.** Member requests and the topic stream carry the access
   token in the `Authorization` header, also for the signed-in area files
   (rider-app#199); the public area files, those of the operators listed in search (server#113) and public lookups carry none (§1.11 `P-TOKEN-ONLY-IN-HEADER`, `P-AREA-REQUESTS-ANONYMOUS`). The
   route channels connect to the Centrifugo address the Engine's token
   answer names, with only the connection and channel tokens the Engine
   signed for them, never the access token (rider-app#169).
4. **App ↔ Firebase.** After the rider agrees, the app registers and stores
   its Firebase Installation ID in `device.push_token`; messages from FCM are
   parsed as a closed set (§1.11 `P-PUSH-OPT-IN`, `P-PUSH-CLOSED-SET`).
5. **Server data → screen.** Text, links and image URLs that operator staff
   wrote are shown or opened (§1.11 `P-BRANDING-OWN-HOST`,
   `P-LINK-SCHEMES`).
6. **App → map hosts.** The style and the tiles it names are loaded from
   hosts the style chooses (§1.12 `D-MAP-REQUESTS`).
7. **Phone → app.** The position, read only when the rider first looks for a
   bus and no prefecture is chosen yet, taps "use my position" or, once
   location is allowed, opens "Stops near you", never leaves the phone
   (§1.11 `P-POSITION-STAYS-ON-PHONE`).
8. **`main` → riders' phones.** A commit reaches riders when the maintainer
   builds it with the upload key and uploads it to Play, which re-signs it
   with Google's app signing key (§1.12 `D-RELEASE-BY-ONE`).

Reachability preconditions:

- `identity`: reachable by anyone who installs the app; the captcha only
  when the build has a Turnstile site key.
- `links`: reachable by anyone who can make a rider open a link (a printed
  QR code, a message, a web page, another app on the phone sending a
  `VIEW` intent) or install the app from a Play link with a referrer.
- `follows-push`: reachable by the rider; push messages by whoever can send
  through the Firebase project (the Engine).
- `catalog-live`: reachable by the server's and the Engine's answers to the
  device.
- `areas-nearby`: reachable by the Engine's public area catalogue and
  files; the position by the platform location service.
- `render`: reachable by operator staff who write text, links and branding
  URLs the device may see, and by the map style host.
- `release`: reachable by whoever opens a pull request here (the check
  runs with a read-only token and no secrets), whoever can push to `main`,
  and whoever holds the upload key and the Play Console.

## 1.5 Assumptions about the environment

- **Runtime**: Android with Google Play services for push; iOS builds run
  without push. Flutter, compiled ahead of time *(documented, README "Push")*. The
  only web view is the captcha's *(maintainer, 2026-12)*; search:
  `grep -rln 'WebView' lib` — `lib/src/ui/captcha_view.dart` only.
- **Transport**: HTTPS to Supabase, the Engine, the map hosts and the store;
  a WebSocket to the Centrifugo address the Engine names (`wss` in
  production; the app takes only `ws` and `wss` addresses).
  Android debug builds may use plain HTTP to `127.0.0.1`, `localhost` and
  `10.0.2.2` only *(documented, debug `network_security_config_debug.xml`;
  README "Development": "debug builds allow plain HTTP to 127.0.0.1 and
  10.0.2.2 only")*. The iOS app allows plain HTTP to local network
  addresses in every build (`ios/Runner/Info.plist:31`, comment: "Plain HTTP
  only to local addresses") *(documented, `ios/Runner/Info.plist`)*. Release
  builds trust the platform's certificate store; there is no certificate
  pinning *(maintainer, 2026-12)*.
- **Session**: `supabase_flutter` keeps the anonymous session (access and
  refresh token) in the app's shared preferences, its default storage
  *(maintainer, 2026-12)*; the client is told not to read sessions from links
  *(documented, `lib/main.dart` comment: "No auth deep links (anonymous
  sign-in only)")*.
- **Backups**: on Android the app turns off backup and device-to-device
  transfer for all its data (`P-NO-BACKUP`) *(documented,
  `android/app/src/main/AndroidManifest.xml` comment on the application
  element)*; on iOS the shared preferences and the support directory are
  part of the phone's backup, as by default *(maintainer, 2026-12)*.
- **Build-time configuration**: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`,
  `ENGINE_URL`, `TURNSTILE_SITE_KEY` and the map style overrides are passed
  with `--dart-define-from-file` and compiled into the app *(documented,
  `lib/src/config.dart` header: "Build-time configuration, passed with
  `--dart-define-from-file`")*.
- **Concurrency**: one anonymous sign-in at a time; one topic stream and at
  most one Centrifugo connection per app in the foreground; refreshes are
  queued *(documented,
  `lib/src/data/supabase_api.dart` comment on `_signIn`;
  `lib/src/state/topic_feed.dart` header: "The app's one topic stream")*.

### No-surprise side-effects inventory

Negative claims are tagged by how good the scan was. Commands run in the
modeled tree.

- **Outbound network**: the Supabase project (Auth, Data API, RPCs) through
  `supabase_flutter`; the Engine (`/v1/live/…`, `/v1/live/stream`,
  `/v1/public/…`, `/v1/member/areas…`) through `package:http`; the Centrifugo WebSocket the
  Engine's token answer names, through `package:centrifuge`; the map style and the hosts it
  names, through MapLibre; Firebase (installations and messaging) on
  Android; Cloudflare Turnstile inside the captcha web view when the build
  has a site key; on Android, Google's bundled ML Kit barcode model inside
  `mobile_scanner`, which Google documents as sending usage metrics; nothing
  else: no analytics, no crash reporting, no
  advertising identifier *(maintainer, 2026-12)*. Search:
  `grep -rn 'http.Client\|_client.get\|_client.send\|WebSocket\|createClient' lib` — the
  Engine and area clients, and the Centrifugo client in
  `lib/src/data/channel_client.dart`; `grep -rn 'analytics\|crashlytics\|sentry' lib pubspec.yaml`
  — 0 hits.
- **Other apps**: links, phone numbers and mail addresses open in the
  phone's app for them (`url_launcher`, external application mode); the
  feedback mail is pre-filled with the app version and the OS version; the
  store page opens the Play Store app *(documented,
  `lib/src/ui/widgets.dart` comment on `openExternalUri`: "Opens [uri] in
  the phone's app for it")*.
- **On the phone**: shared preferences hold the settings, the push opt-in,
  follow changes not sent yet and the session; the last catalog and trips
  are one JSON file, `state_cache.json`. That file and the signed-in area
  files lie in the support directory on Android and in the cache folder on
  iOS; the public area files and their catalogue lie in the support
  directory on both; logos, pictures and route lines already loaded lie in
  the cache folder *(documented,
  `lib/src/state/local_store.dart` header: "Small on-device store: settings
  and the last known state for offline use"; `lib/src/area/area_service.dart`
  comment on `FileAreaCache`; `lib/src/platform/app_folder.dart` comment on
  `folderOutOfBackups`)*. MapLibre keeps its own tile cache, which the
  app does not configure: tiles of the areas viewed (also around a followed
  stop) stay on the phone *(maintainer, 2026-12)* until "Delete my data"
  resets it (`P-DELETE-MY-DATA`) *(documented,
  `lib/src/platform/map_tile_cache.dart` comment on `MapLibreTileCache`)*.
- **Location**: one fix at a time while the app is open: when the rider
  first looks for a bus and no prefecture is chosen yet, taps "use my
  position" or, once location is allowed, opens "Stops near you"; the
  background location permission is removed from the manifest
  *(documented, `AndroidManifest.xml` comment: "Never in the
  background")*.
- **Camera**: the QR scanner only *(documented, `ios/Runner/Info.plist`
  `NSCameraUsageDescription`: "Buspilot uses the camera only to scan QR
  codes for bus services and stops.")*.
- **Logs**: the app writes error messages with `debugPrint`, which also
  prints in release builds to the system log; it does not log tokens,
  codes, links or positions on purpose *(maintainer, 2026-12)*. Search:
  `grep -rn 'debugPrint(' lib` — 39 calls, each a fixed text with an
  exception message.
- **Child processes, background jobs**: none; no background fetch, no
  background location, no work manager *(maintainer, 2026-12)*.

## 1.6 Build-time and configuration variants

Support posture, not defaultness, controls routing. A defect in a supported
configuration is in-model even when the configuration is not the default.

| Knob | Where | Default | Effect on the model | Posture | Provenance |
| --- | --- | --- | --- | --- | --- |
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | dart-define file | none (required; the app shows "not configured") | the project the app talks to and the key compiled into it | an `https` URL and the publishable key only; a secret key is unsupported | *(documented, `lib/src/config.dart` comment: "Public by design; RLS protects data")*; posture *(maintainer, 2026-12)* |
| `ENGINE_URL` | dart-define file | empty | empty: no live API, no topic stream, no area files, no "Stops near you" (no position source) | supported both ways; `https` in release | *(documented, `lib/src/config.dart` comment: "Empty: live data from Supabase only (polling)")* |
| `TURNSTILE_SITE_KEY` | dart-define file | empty | set: every new anonymous sign-in first gets a Turnstile token in a web view | supported both ways; must match the project's captcha setting | *(documented, README "Captcha")* |
| `MAP_STYLE_OVERRIDE`, `MAP_STYLE_OVERRIDE_DARK` | dart-define file | empty (the Buspilot styles) | another style host, or `none` for no maps | dev-only | *(documented, `lib/src/config.dart` comment: "Development only")* |
| debug vs release build | `flutter run` / release script | release for Play | debug builds allow plain HTTP to local addresses on Android | debug is dev-only | *(documented, README "Development")* |
| iOS build | Xcode / `flutter build ios` | no store release | no push; plain HTTP to local network addresses allowed | dev-only until an App Store release | *(maintainer, 2026-12)* |
| release signing | env or `android/key.properties` | debug key when none is set | without the upload key Play rejects the bundle | the upload key for Play; debug-signed release builds are for contributors | *(documented, README "Signing config")* |

## 1.7 Assumptions about inputs

### Per-input-operand trust table

Coverage: 24 rows. They cover the links and QR codes the app reads, the
install referrer, the captcha web view, the server's and the Engine's
answers (grouped by who writes them), push messages, the area files, the
map style, the phone's position, the local store, the build configuration
and the release inputs.

| Entry point | Input operand | Attacker-controllable? | Control kind | Caller must enforce | Provenance |
| --- | --- | --- | --- | --- | --- |
| app link or initial link | the URL (`https://buspilot.org/join…`, `/s/…`, `/r/…`) | yes: anyone who makes a rider open a link, or another app sending a `VIEW` intent | data | none — `P-LINKS-STRICT` | *(documented, `lib/src/data/invite_link.dart` header; `lib/src/data/public_link.dart` header)* |
| QR scanner | the scanned text | yes: whoever printed the code | data | none — `P-LINKS-STRICT` | *(documented, `lib/src/ui/scan_screen.dart` comment: "What a scanned QR code holds.")* |
| join screen | a typed or pasted invite code | yes: the rider, or whoever gave them the text | data | none — `P-LINKS-STRICT`; the server checks the code (server `P-INVITE-CODE-HASHED`) | *(documented, `lib/src/data/invite_link.dart` comment on `normalizeInviteInput`)* |
| invite link | the code in the fragment or path; a QR code scanned from home | yes | data | none — `P-INVITE-NEEDS-CONFIRM` | *(documented, `lib/src/ui/join_screen.dart` comment: "a link alone never joins an operator")* |
| public link | the 7-character code | yes | data, resource-name | none — the server resolves only public routes (server `P-PUBLIC-ONLY-BY-VISIBILITY`); `D-PUBLIC-LINK-ADDS` | *(documented, README "Public stop and route links")* |
| Play install referrer | the referrer string from the store link | yes: anyone who makes a Play link with `referrer=` | data | none — read once, parsed as a public link only | *(documented, `lib/src/data/public_link.dart` comment on `publicLinkFromReferrer`; `lib/src/state/local_store.dart` comment on `installReferrerRead`)* |
| captcha web view | pages and frames that try to load | no: the page is the app's own; Turnstile is trusted | collaborator-implementation | none — `P-CAPTCHA-PAGE-ONLY` | *(documented, `lib/src/ui/captcha_view.dart` comment: "Only the captcha page and Cloudflare's challenge frames load here")* |
| Data API and RPC answers | text that operator staff wrote (route, stop and operator names, posts, contact link labels) | yes: staff of an operator the device may see | data | none — `P-TEXT-PLAIN` | *(documented, server model `R-ESCAPE-STAFF-TEXT`)* |
| Data API answers | `operator_link.url` | yes: staff | data | none — `P-LINK-SCHEMES` | *(documented, `lib/src/ui/widgets.dart` comment: "The server allows only https, mailto and tel; check again here.")* |
| Data API answers | `branding.logo_url`, `branding.cover_url` | yes: owners; the server accepts any https URL | data, resource-name | none — `P-BRANDING-OWN-HOST` | *(documented, `lib/src/data/branding.dart` comment: "The server accepts any https URL")* |
| Data API answers | rows of other devices and of operators the device may not see | no: the server refuses them (server `P-TENANT-RLS`, `P-STAFF-NO-FOLLOWS`) | — | trusted | *(documented, README "Data")* |
| RPC answers | `redeem_invite_code`, `join_public_route` status | no: the server | collaborator-implementation | trusted for content; an unknown status is shown as "not checked" | *(maintainer, 2026-12)* |
| `app_version_policy` | `min_build`, `latest_build` | no: the operator of the deployment (server `R-MIN-BUILD`) | collaborator-implementation | trusted; below `min_build` the app stops signing in | *(documented, `lib/src/state/app_version.dart` header)* |
| Engine live API, topic stream and route channels | trip views, ETAs, positions, catalog versions, `me` hashes; the live part of route views that the Engine publishes on Centrifugo channels, and its channel tokens | no: the Engine, a trusted collaborator (server `P-LIVE-MIRRORS-RLS`) | collaborator-implementation | trusted for content; unknown format versions are not read | *(documented, `lib/src/data/live_api.dart` header: "format `v: 1`")* |
| Engine public answers | the operator named by a public `404` | no: the Engine | collaborator-implementation | trusted | *(documented, README "Public stop and route links")* |
| push message | FCM `data` (`v`, `type`, `kind`, ids) and the notification title and body | no: only the Firebase project's senders (the Engine) | collaborator-implementation | trusted for content; parsed as a closed set (`P-PUSH-CLOSED-SET`) | *(documented, `lib/src/push/push_alert.dart` comment on `fromData`)* |
| area catalogue and files | JSON from `/v1/public/areas`, `/v1/public/listed-areas` and `/v1/member/areas` and the files they name | no: the Engine (server area files), trusted for content | collaborator-implementation, size | trusted for content; format version checked; file names restricted; no size limit (`D-ENGINE-CONTENT`) | *(documented, `lib/src/area/area_service.dart` header; README "Open timetables")* |
| map style at run time | style JSON, sprites, glyphs, tiles | no: the style host (the Buspilot website) and the tile hosts it names | collaborator-implementation | trusted | *(documented, README "Development": "The styles decide which tiles are loaded")* |
| phone position | one fix from the platform location service | no: the platform | collaborator-implementation | trusted; used on the phone only (`P-POSITION-STAYS-ON-PHONE`) | *(documented, `lib/src/platform/device_position.dart` header)* |
| shared preferences | settings, the cache, the session | only the app itself, or whoever holds the unlocked phone (on iOS also its backup) | serialized-state | none — `D-DEVICE-DATA`; a cache that is not valid JSON is dropped | *(maintainer, 2026-12)* |
| area file cache | files in the support directory | only the app itself | serialized-state | trusted; names are checked before use | *(documented, `lib/src/area/area_service.dart` comment on `FileAreaCache`: "not shared with other apps")* |
| build configuration | dart-define values | no: the operator of the deployment | data | trusted (`R-BUILD-CONFIG`) | *(documented, `lib/src/config.dart` header)* |
| release inputs | the commit on `main`, packages from pub.dev per `pubspec.lock`, the upload key | no: the operator of the deployment; pub.dev a trusted collaborator | collaborator-implementation | trusted (`D-RELEASE-BY-ONE`) | *(documented, README "Version": "build from `main` after it is merged")* |
| pull requests from forks | the fork's code | yes, in this repository's check only: GitHub Actions runs it with a read-only token and no secrets; nothing built from it is released | data | none — the contributor without write access runs no code in a release build | *(documented, `.github/workflows/check.yml` header: "No secrets; read-only token.")* |

### Size, shape and rate

- Invite codes: 4 to 41 letters, digits, spaces and dashes after the
  full-width characters are folded *(documented,
  `lib/src/data/invite_link.dart` `_codeOrNull`)*. Public codes: 7
  characters of lower-case Crockford base32 *(documented,
  `lib/src/data/public_link.dart` header)*.
- Server requests time out after 15 seconds, Engine requests after 8, the
  area catalogue after 20 and an area file after 60 *(documented,
  `lib/src/data/supabase_api.dart` `_timeout`; `lib/src/area/area_service.dart`
  `HttpAreaSource`)*. No size limit applies to an area file or a stream
  message (`D-ENGINE-CONTENT`).
- A public stop link adds at most a few of the public routes that serve the
  stop; the server limits additions per hour and in all *(documented,
  `lib/src/state/public_links.dart` comment: "the server allows 30 additions
  an hour and 50 in all")*.
- Reconnects of the topic stream back off between 5 seconds and 3 minutes,
  with jitter *(documented, `lib/src/state/topic_feed.dart` header)*. Token
  requests for the route channels back off the same way, and the
  Centrifugo client reconnects by itself; an Engine without Centrifugo is
  asked again after an hour *(documented, `lib/src/state/route_channels.dart`
  `offFor`)*.
- Rate limits on sign-in, invite codes and the Engine are the server's
  (server `D-ANON-ACCOUNTS-FREE`, `D-RATE-LIMITS`).

### Contract-dimension matrix

One row per required dimension for every in-scope family, plus three
project-specific dimensions: `x-rider-location` (anything that would let a
server, a platform or another person learn where a rider is or which stop
they follow), `x-link-handling` (what opening a link, QR code or referrer
makes the app do) and `x-outbound-requests` (which hosts the app contacts
and what each learns). A `disclaimed` row routes to a §1.12 ID; a `claimed`
row to a §1.11 ID.

| Component | Dimension | Status | Conditions / boundary | Routes to | Provenance |
| --- | --- | --- | --- | --- | --- |
| identity | numeric domain | N/A — no numbers from users | — | — | *(maintainer, 2026-12)* |
| identity | failure atomicity | claimed | "Delete my data" deletes the device on the server first; the phone's store, area files and push registration are cleared after, each step on its own | §1.11 `P-DELETE-MY-DATA` | *(documented, `lib/src/state/app_state.dart` comment on `eraseMyData`: "The device is gone on the server: the rest is cleanup on the phone")* |
| identity | recursive/cyclic topology | N/A — flat values | — | — | *(maintainer, 2026-12)* |
| identity | callback execution | claimed | the captcha web view runs only the app's page and Cloudflare's frames; links in it open in the browser | §1.11 `P-CAPTCHA-PAGE-ONLY` | *(documented, `lib/src/ui/captcha_view.dart` comment)* |
| identity | serialization/reconstruction | claimed | the Supabase client does not read a session from a link | §1.11 `P-NO-SESSION-FROM-LINKS` | *(documented, `lib/main.dart` comment on `detectSessionInUri`)* |
| identity | reference lifecycle | disclaimed | the session lives on the phone until "Delete my data" or 90 days without use (server `P-RETENTION`) | §1.12 `D-DEVICE-DATA` | *(maintainer, 2026-12)* |
| identity | concurrency/reentrancy | N/A — one anonymous sign-in at a time, so a start and a join do not make two accounts | — | — | *(documented, `lib/src/data/supabase_api.dart` comment on `_signIn`)* |
| identity | resource complexity | N/A — limits are the server's | — | — | *(documented, server model `D-ANON-ACCOUNTS-FREE`)* |
| identity | x-rider-location | claimed | the app asks for no name, email or phone number; the account is anonymous | §1.11 `P-NO-PERSONAL-DATA-ASKED` | *(documented, README introduction)* |
| links | numeric domain | claimed | codes are checked for length and alphabet before anything is sent | §1.11 `P-LINKS-STRICT` | *(documented, `lib/src/data/public_link.dart` comment on `_code`)* |
| links | failure atomicity | claimed | a link that does not parse is ignored; an invite code that does not parse is not sent | §1.11 `P-LINKS-STRICT` | *(documented, `lib/src/data/invite_link.dart` comment: "Returns null for anything else")* |
| links | recursive/cyclic topology | N/A — one URL | — | — | *(maintainer, 2026-12)* |
| links | callback execution | N/A — a link names a screen, never code | — | — | *(maintainer, 2026-12)* |
| links | serialization/reconstruction | claimed | URLs are parsed with `Uri`; malformed escapes are refused | §1.11 `P-LINKS-STRICT` | *(documented, `lib/src/data/invite_link.dart` comment: "A malformed %-escape.")* |
| links | reference lifecycle | claimed | the install referrer opens its stop once, on the first start | §1.11 `P-LINKS-STRICT` | *(documented, `lib/src/state/local_store.dart` comment on `installReferrerRead`: "it must not reopen that stop every time")* |
| links | concurrency/reentrancy | N/A — links are opened one at a time after the app is ready | — | — | *(documented, `lib/src/app.dart` comment on `_maybeOpenPending`)* |
| links | resource complexity | N/A — bounded by the code lengths | — | — | *(maintainer, 2026-12)* |
| links | x-link-handling | disclaimed | an invite link only fills the join screen; a public link adds public routes without asking | §1.12 `D-PUBLIC-LINK-ADDS` | *(documented, README "Public stop and route links")* |
| follows-push | numeric domain | N/A — follow settings are checked by the server | — | — | *(documented, server model `P-INPUT-SIZE`)* |
| follows-push | failure atomicity | claimed | no FCM registration and no token on the server before the rider agrees and the OS allows notifications | §1.11 `P-PUSH-OPT-IN` | *(documented, `lib/src/push/fcm_push_service.dart` comment: "no token, no device identifier on the server")* |
| follows-push | recursive/cyclic topology | N/A — flat key-value data | — | — | *(maintainer, 2026-12)* |
| follows-push | callback execution | claimed | a push message opens a screen of the app; it carries no URL or code that the app follows | §1.11 `P-PUSH-CLOSED-SET` | *(documented, README "Push")* |
| follows-push | serialization/reconstruction | claimed | messages with a `v` other than `1`, unknown types and unknown kinds are ignored | §1.11 `P-PUSH-CLOSED-SET` | *(documented, README "Push": "ignores messages with a `v` other than `1`, unknown types and unknown `kind` values")* |
| follows-push | reference lifecycle | claimed | "Delete my data" unregisters from FCM and stops token updates | §1.11 `P-DELETE-MY-DATA` | *(documented, `lib/src/push/push_service.dart` comment on `unregister`: "Removes this app instance's registration (delete my data)."; `lib/src/state/device_registration.dart` comment on `stop`: "Stops sending token updates")* |
| follows-push | concurrency/reentrancy | N/A — one token subscription | — | — | *(maintainer, 2026-12)* |
| follows-push | resource complexity | N/A — the server limits follows | — | — | *(documented, server model `P-INPUT-SIZE`)* |
| follows-push | x-rider-location | disclaimed | push text and identifiers pass through Google and Apple; the FID identifies the app instance to Firebase | §1.12 `D-PUSH-VIA-PLATFORMS` | *(maintainer, 2026-12)* |
| catalog-live | numeric domain | N/A — the server's values, shown as text | — | — | *(maintainer, 2026-12)* |
| catalog-live | failure atomicity | N/A — a cached catalog that is not valid JSON is dropped and read again | — | — | *(maintainer, 2026-12)* |
| catalog-live | recursive/cyclic topology | N/A — rows and embeds from PostgREST | — | — | *(maintainer, 2026-12)* |
| catalog-live | callback execution | N/A — no code from the server | — | — | *(maintainer, 2026-12)* |
| catalog-live | serialization/reconstruction | N/A — live answers of an unknown format version are not read | — | — | *(documented, `lib/src/data/live_api.dart` header)* |
| catalog-live | reference lifecycle | disclaimed | the cached catalog, follows and posts stay on the phone until replaced or deleted | §1.12 `D-DEVICE-DATA` | *(documented, README "Data": "All of it is cached as JSON for offline use")* |
| catalog-live | concurrency/reentrancy | N/A — refreshes are queued; stale answers are dropped by generation | — | — | *(documented, `lib/src/state/app_state.dart` comment in `eraseMyData`: "anything still in flight afterwards is discarded through the generation")* |
| catalog-live | resource complexity | disclaimed | no limit on the size of server or Engine answers beyond timeouts | §1.12 `D-ENGINE-CONTENT` | *(maintainer, 2026-12)* |
| catalog-live | x-outbound-requests | claimed | the access token goes only to the Supabase project and the Engine the build names, in the header | §1.11 `P-TOKEN-ONLY-IN-HEADER` | *(documented, `lib/src/data/live_api.dart` comment: "Members send the Supabase access token of the anonymous device")* |
| areas-nearby | numeric domain | N/A — times and distances computed on the phone | — | — | *(maintainer, 2026-12)* |
| areas-nearby | failure atomicity | claimed | area files are written in full or not at all | §1.11 `P-AREA-REQUESTS-ANONYMOUS` | *(documented, `lib/src/area/area_service.dart` comment: "Written in full or not at all")* |
| areas-nearby | recursive/cyclic topology | N/A — flat tables in JSON | — | — | *(maintainer, 2026-12)* |
| areas-nearby | callback execution | N/A — data only | — | — | *(maintainer, 2026-12)* |
| areas-nearby | serialization/reconstruction | claimed | a catalogue of another format version is not read; cache file names allow only letters, digits, `_` and `-` | §1.11 `P-AREA-REQUESTS-ANONYMOUS` | *(documented, `lib/src/area/area_service.dart` `AreaCatalogue.fromJson`)* |
| areas-nearby | reference lifecycle | claimed | files of versions no longer listed are pruned; "Delete my data" removes all | §1.11 `P-DELETE-MY-DATA` | *(documented, `lib/src/area/area_service.dart` comment on `prune`)* |
| areas-nearby | concurrency/reentrancy | N/A — parsed in an isolate, one sync at a time | — | — | *(maintainer, 2026-12)* |
| areas-nearby | resource complexity | disclaimed | no size limit on area files; a 60-second timeout | §1.12 `D-ENGINE-CONTENT` | *(maintainer, 2026-12)* |
| areas-nearby | x-rider-location | claimed | the position is used on the phone only; area requests carry no position and no search, those for the public files no token either | §1.11 `P-POSITION-STAYS-ON-PHONE` | *(documented, `lib/src/area/area_service.dart` header: "No request carries the rider's position or search")* |
| render | numeric domain | N/A | — | — | *(maintainer, 2026-12)* |
| render | failure atomicity | claimed | an image URL that fails the check is not loaded; a link with another scheme is not opened | §1.11 `P-BRANDING-OWN-HOST` | *(documented, `lib/src/data/branding.dart` header)* |
| render | recursive/cyclic topology | N/A | — | — | *(maintainer, 2026-12)* |
| render | callback execution | claimed | operator text is shown as text; nothing is rendered as HTML or Markdown | §1.11 `P-TEXT-PLAIN` | *(maintainer, 2026-12)* |
| render | serialization/reconstruction | claimed | branding paths are checked on decoded segments, so `..` and encoded slashes cannot leave the operator's folder | §1.11 `P-BRANDING-OWN-HOST` | *(documented, `lib/src/data/branding.dart` comment: "Decoded segments")* |
| render | reference lifecycle | N/A | — | — | *(maintainer, 2026-12)* |
| render | concurrency/reentrancy | N/A | — | — | *(maintainer, 2026-12)* |
| render | resource complexity | N/A — images and tiles are bounded by the platforms | — | — | *(maintainer, 2026-12)* |
| render | x-outbound-requests | disclaimed | the map style and tile hosts learn the phone's address and the map area shown, including the area around a followed stop on its alert settings screen and the part of the "Stops near you" map they look at (around them once location is allowed) | §1.12 `D-MAP-REQUESTS` | *(maintainer, 2026-12)* |
| release | numeric domain | N/A | — | — | *(maintainer, 2026-12)* |
| release | failure atomicity | claimed | the release script fails rather than produce a bundle not signed with the upload key | §1.11 `P-UPLOAD-KEY-CHECKED` | *(documented, README "Build": "fails (renaming the bundle) unless it is signed with the upload key")* |
| release | recursive/cyclic topology | N/A | — | — | *(maintainer, 2026-12)* |
| release | callback execution | disclaimed | whatever is on `main` when the maintainer builds runs on riders' phones after the upload | §1.12 `D-RELEASE-BY-ONE` | *(maintainer, 2026-12)* |
| release | serialization/reconstruction | N/A | — | — | *(maintainer, 2026-12)* |
| release | reference lifecycle | N/A | — | — | *(maintainer, 2026-12)* |
| release | concurrency/reentrancy | N/A | — | — | *(maintainer, 2026-12)* |
| release | resource complexity | N/A | — | — | *(maintainer, 2026-12)* |

## 1.8 Assumptions and guarantees about outputs

| Output channel | Component | Taint | Downstream must not assume | Provenance |
| --- | --- | --- | --- | --- |
| requests to Supabase | identity, catalog-live, follows-push, links | the anonymous account's access token, the publishable key, the device's language and platform, the push identifier, the codes the rider entered, and the follows: followed stops (also stop IDs from area files), routes and trips with their alert settings, which hint at where a family lives; staff cannot read them (server `P-STAFF-NO-FOLLOWS`) | that the app validated them (`D-CLIENT-CHECKS-ADVISORY`) | *(documented, README "Data"; README "Open timetables": "makes a follow (`rpc/follow_stop`, server#73) of the stop where the rider gets on")* |
| requests to the Engine (member) | catalog-live | the access token in the `Authorization` header; route and trip IDs in the path or the `topics` query (also the route of a bus found in search while its page is open, server#113), the refs of imported routes followed or on screen and of the stops whose next buses are open, where the publisher has live data (server#47), operator IDs in the `topics` and `operators` queries, route IDs in the `routes` query of the channel token request | that the IDs are secret (`D-IDS-IN-URLS`) | *(documented, `lib/src/data/live_api.dart` comment: "Members send the Supabase access token of the anonymous device")* |
| requests to the Engine (signed-in area files and route lines, rider-app#199) | areas-nearby | the access token in the header, area IDs and versions (`/v1/member/areas/…`), route refs (`/v1/live/shapes/routes/…`); no position or search text | that the Engine cannot tell which prefectures and route lines this anonymous account loads | *(documented, `lib/src/area/member_area_source.dart` header)* |
| requests to the Engine (public) | areas-nearby, links | area IDs and versions, public codes, the two words of a readable link, route refs (`/v1/public/shapes/routes/…`); no token, position or search text | that the Engine does not learn the phone's address and when it asked | *(documented, `lib/src/area/area_service.dart` header)* |
| registration with Firebase | follows-push | the Firebase Installation ID, after the rider agreed | that Google cannot link it to the phone | *(documented, README "Push")* |
| requests to the map hosts | render | the phone's address, the map area and zoom (for a followed stop's mini map: the tiles around that stop at zoom 15.5; on "Stops near you": the tiles of what they look at, at first around them once location is allowed), the screen language and theme in the style URL | that the hosts do not learn them (`D-MAP-REQUESTS`) | *(maintainer, 2026-12)* |
| system log | all | error messages with exception text | that they never hold an ID (`D-SYSTEM-LOG`) | *(maintainer, 2026-12)* |
| other apps (browser, mail, phone) | render | the operator's contact link, a data publisher's page or the page a bus company's notice links to (server#91) | that the target is safe: it is the operator's, publisher's or bus company's choice | *(documented, `lib/src/ui/widgets.dart` comment on `openOperatorLink`)* |

## 1.9 Assumptions about dependencies

Runtime dependencies (`pubspec.yaml` `dependencies`): `supabase_flutter`,
`firebase_core` and `firebase_messaging`, `app_links`, `mobile_scanner`,
`url_launcher`, `maplibre_gl`, `http`, `centrifuge` and `fixnum`,
`geolocator`, `webview_flutter`,
`shared_preferences`, `path_provider`, `package_info_plus`, `intl`,
`timezone` and the Flutter SDK *(documented, `pubspec.yaml`)*. Versions are
ranges in `pubspec.yaml` and fixed in `pubspec.lock`.

| Dependency | Relied on for | Violation routes to | Provenance |
| --- | --- | --- | --- |
| `supabase_flutter` | keeping the session, sending the token only to the project URL, not reading sessions from links when told so | `OUT-OF-MODEL: dependency-contract` | *(documented, `lib/main.dart` comment on `detectSessionInUri`)* |
| Supabase Auth | anonymous accounts, captcha checks, token refresh | `OUT-OF-MODEL: dependency-contract`; the project's settings are in the server model | *(documented, README "Captcha")* |
| `firebase_messaging`, FCM | no registration before `register()`; delivering messages only from the project's senders | `OUT-OF-MODEL: dependency-contract` | *(documented, `AndroidManifest.xml` comment: "No FCM registration (and no Firebase Installation ID) before the user opted in")* |
| `app_links`, Android App Links, iOS Universal Links | handing the app only links of the verified host | `OUT-OF-MODEL: dependency-contract` | *(documented, README "Invite links")* |
| `geolocator` and the platform location service | one fix while the app is open, nothing in the background | `OUT-OF-MODEL: dependency-contract` | *(documented, `lib/src/platform/device_position.dart` header)* |
| `webview_flutter` | calling the navigation delegate for every page and frame | `OUT-OF-MODEL: dependency-contract` | *(documented, `lib/src/ui/captcha_view.dart` comment on `_navigation`)* |
| `url_launcher` | opening a URI in another app, not in the app | `OUT-OF-MODEL: dependency-contract` | *(documented, `lib/src/ui/widgets.dart` comment on `openExternalUri`)* |
| `centrifuge` (Centrifugo's Dart client) | connecting only to the address it is given, with the tokens it is given; applying fossil deltas to the publication they were made from | `OUT-OF-MODEL: dependency-contract` | *(documented, `lib/src/data/channel_client.dart` comment on `CentrifugeConnection`: "over the `centrifuge` package")* |
| `maplibre_gl` | drawing the style without running code from it | `OUT-OF-MODEL: dependency-contract` | *(documented, README "Development")* |
| `mobile_scanner` | returning the text of a QR code; on Android its bundled ML Kit model | `OUT-OF-MODEL: dependency-contract` | *(maintainer, 2026-12)* |
| Flutter `Text` widgets | showing strings as text, not markup | `OUT-OF-MODEL: dependency-contract` | *(maintainer, 2026-12)* |
| Google Play (App Signing, Install Referrer API) | re-signing with the app signing key; returning the store link's referrer | `OUT-OF-MODEL: dependency-contract` | *(documented, README "Release (Android)"; "After installing from the web page")* |
| Android backup and device-to-device transfer (Google's and the manufacturers') | honouring `android:allowBackup` and `android:dataExtractionRules` | `OUT-OF-MODEL: dependency-contract` | *(documented, `android/app/src/main/res/xml/data_extraction_rules.xml` header: "This relies on Android and the phone maker's transfer tool honouring these settings.")* |
| pub.dev and the Flutter tool | serving the packages `pubspec.lock` names | `OUT-OF-MODEL: dependency-contract` | *(maintainer, 2026-12)* |

Routing rule: a dependency that fails its own documented contract, while
the app uses it as documented, is `OUT-OF-MODEL: dependency-contract` and
goes upstream. The app misusing a dependency (a token put in a URL, a link
opened inside a web view) is in model. Dependabot proposes pub and GitHub
Actions updates weekly, and Dependabot security updates are enabled for
the repository *(documented, `.github/dependabot.yml` header: "Keeps
dependencies current (#112)")*.

## 1.10 Adversary model

The deployment context is the one hosted Buspilot service: one Play
listing, one Supabase project and one Engine shared by every operator
*(documented, README "Data", "Release (Android)")*.

| Actor | In scope? | Capabilities held | Capabilities excluded | Goals | Provenance |
| --- | --- | --- | --- | --- | --- |
| **Link or QR author** | yes | print a QR code, send a link, put a link on a web page, make a Play link with a referrer, have another app on the phone send a link | the rider's session; a host the app links are verified for | make the app join an operator, send a code elsewhere, open a page or app of their choice, sign the app into another account | *(documented, README "Invite links", "Public stop and route links")* |
| **Operator staff** | yes, as a limited actor | write names, posts, contact links and branding URLs that riders of their operator see | follows and devices (server `P-STAFF-NO-FOLLOWS`); push to devices of another operator | learn riders' addresses through images or links, run markup in the app, send riders to a harmful app | *(documented, `lib/src/data/branding.dart` comment: "that host would see every rider's IP address")* |
| **Another rider** (another anonymous device) | yes | any request the app can send, from their own account | this device's session | read this device's follows or memberships | *(documented, server model `P-TENANT-RLS`)* |
| **Holder of a leaked invite code** | yes | redeem the code (server limits) | — | join an operator's audience | *(documented, server model `P-INVITE-CODE-HASHED`)* |
| **Network attacker** | yes, against TLS only | observe and change traffic on the network | breaking TLS with a certificate the phone trusts | read tokens, follows or positions in transit | *(maintainer, 2026-12)* |
| **Another app on the phone** | no — the platform's app sandbox keeps the app's storage apart; such an app can only send links, which makes it a link author | send `VIEW` intents | read the app's files | — | *(maintainer, 2026-12)* |
| **Holder of the unlocked phone or its backup** | no — owns the rider's account on that phone | open the app, read its storage, restore an iOS backup | an Android backup or transfer of the app's data (`P-NO-BACKUP`) | — | *(maintainer, 2026-12)* |
| **Contributor without write access** (a pull request from a fork) | no — the fork's code runs only in this repository's check, with a read-only token and no secrets; no release is built from it | run code in the check | merging; the upload key | run code on riders' phones | *(documented, `.github/workflows/check.yml` header)* |
| **Operator of the deployment** (merge rights on `main`, the upload key, the Play Console, the Firebase project, the Supabase project, the Engine) | no — has already won | everything | — | — | *(documented, README "Release (Android)")* |
| **Google Play, Firebase, Supabase, the Engine, the map hosts, Cloudflare** | no — trusted platforms and collaborators | — | — | — | *(documented, README "Push", "Data")* |

## 1.11 Security properties the project provides

Each property states its conditions, violation symptom, tier, provenance and
what voids it. The tier says whether a violation is a vulnerability
(security-critical) or a bug (correctness-only). Symptoms outside the
plugin's closed set use an `x-` value.

- **`P-POSITION-STAYS-ON-PHONE`** — the app reads the phone's position only when the rider first looks for a bus and no prefecture is chosen yet (rider-app#144), when they tap "use my position" on "Stops near you" (the system asks the first time) or, once location is allowed, when they open "Stops near you" (rider-app#180), only while the app is open, one fix at a time, and uses it on the phone to sort stops and to find the prefecture whose timetables to download; it sends the position to no server, and no request for area files carries a position or a search text. Alerts are computed on the server without the position. The Android manifest removes the background location permission. Once location is allowed, the nearby map shows the area around them and their nearest stops (rider-app#180), so the tile host sees that map area; the position itself is in no request. Symptom: `x-location-disclosure`. Tier: security-critical. *(documented, README introduction: "the position is never sent"; `lib/src/platform/device_position.dart` header: "The position is used on the phone and never sent; nothing runs in the background."; `lib/src/area/area_service.dart` header; `lib/src/area/area_nearby.dart` header: "The nearby map then shows the area around it (rider-app#180), so the map's tile host sees which area is shown, as with any map.")*. Voided by: the map tiles of the area shown, around a followed stop or, once location is allowed, around the rider on "Stops near you" (`D-MAP-REQUESTS`). Search: `grep -rn 'LngLat\|latitude' lib/src/data lib/src/state` and check that no request body or URL carries the phone's position; the permission removal at `android/app/src/main/AndroidManifest.xml:13`.
- **`P-NO-PERSONAL-DATA-ASKED`** — the app asks for no name, email address or phone number and makes no account with one: the device is an anonymous Supabase account, and the device row holds only its language, platform, last use and, after opt-in, the push identifier. Symptom: `info-leak`. Tier: security-critical. *(documented, README introduction; `lib/src/data/supabase_api.dart` `touchDevice`)*. Voided by: nothing a rider can switch.
- **`P-LINKS-STRICT`** — the app acts only on `https` links to `buspilot.org` (and `www.buspilot.org`; for invite links also `app.buspilot.org`) with the known paths, on bare invite codes of the known alphabet and length, on public codes of exactly seven Crockford base32 characters, and on readable links of two words of at most 63 letters, digits and hyphens, which the Engine turns into a code (server#71); anything else (another host or scheme, a malformed escape; for public links also a port other than 443 or a fragment) is ignored without a request; invite links are not checked for a port, user info or a query, which the code ignores. The install referrer is read once, on the first start, and only a public link in it is used. Symptom: `x-link-handling`. Tier: security-critical. *(documented, `lib/src/data/invite_link.dart` comment: "Returns null for anything else (other URLs, empty text)"; `lib/src/data/public_link.dart` comment on `publicLinkFrom`: "or null for anything else (an invite link, another site, a malformed code)")*. Voided by: nothing a rider can switch. Search: the scheme and host checks at `lib/src/data/invite_link.dart:20` and `lib/src/data/public_link.dart:92`.
- **`P-INVITE-NEEDS-CONFIRM`** — an opened invite link, an invite code in the Play referrer path or a QR code scanned from home only fills in the join screen; the rider joins by tapping Join, so opening a link never joins an operator by itself. A QR code scanned with the join screen's own scan button is redeemed at once, because the rider started the join there; any scanned text of 4 to 41 letters and digits counts as an invite code. Symptom: `x-unauthorized-membership`. Tier: security-critical. *(documented, `lib/src/ui/join_screen.dart` comment: "Shown for the user to confirm with Join: a link alone never joins an operator.")*; the immediate join from the join screen's own scan button is by design *(maintainer, 2026-12)*. Voided by: nothing.
- **`P-NO-SESSION-FROM-LINKS`** — the Supabase client is started with `detectSessionInUri: false`, so no link can sign the app into another account or replace its session; the app uses anonymous sign-in only. Symptom: `x-authentication-bypass`. Tier: security-critical. *(documented, `lib/main.dart` comment: "No auth deep links (anonymous sign-in only). Otherwise the Supabase client would also read the link that opened the app.")*. Voided by: nothing a rider can switch. Search: `grep -n 'detectSessionInUri' lib/main.dart` — the option at `lib/main.dart:44`.
- **`P-TOKEN-ONLY-IN-HEADER`** — the anonymous account's access token goes only to the Supabase project and the Engine that the build names, and to the Engine only in the `Authorization` header, never in a URL, a QR code or a log; public Engine requests (public area files, public lookups, shapes without a session) carry no token. The signed-in area files (rider-app#199) are asked for with the token only at `/v1/member/areas…` on the Engine's own address, and neither these requests nor those for route lines follow redirects. Symptom: `info-leak`. Tier: security-critical. *(documented, `lib/src/data/live_api.dart` comment: "Members send the Supabase access token of the anonymous device"; server model `R-CLIENT-TOKENS`)*. "Never in a log" is the rule, confirmed by the maintainer *(maintainer, 2026-12)*. Centrifugo gets only the connection and channel tokens the Engine signed, never the access token. Voided by: build configuration that names another host (trusted, `R-BUILD-CONFIG`). Search: `grep -rn 'Authorization' lib` — `lib/src/data/live_api.dart` (`_headers`, `_routeShapes`) and `lib/src/area/member_area_source.dart` (`_get`).
- **`P-AREA-REQUESTS-ANONYMOUS`** — the public area catalogue and area files, also those of the operators listed in search (server#113), are fetched without the access token, and no area request carries the position or anything the rider typed; the catalogue and files of operators under the ODPT Basic License (rider-app#199) need the access token; every signed-in app asks for that catalogue, and the server can tell for which prefectures the anonymous account loads such files; the lines of all imported routes are asked for with the token too, once signed in; which prefectures' files are fetched follows from the prefecture the rider is in or picked and from the stops they follow (rider-app#144), so the server and whoever sees the address can tell these prefectures, nothing finer from these requests; when the rider opens the page of a bus of an operator listed in search, the app watches that route's live state with the token while the page is open, so the server can tell which route the anonymous account looks at (open-data buses ask nothing); search and trip planning run on the phone over the downloaded files; a stored file is written in full or not at all, under a name made only of letters, digits, `_` and `-`. Symptom: `x-location-disclosure`. Tier: security-critical. *(documented, `lib/src/area/area_service.dart` header: "No request carries the rider's position or search"; README "Open timetables": "neither what the rider types nor their position reaches a server")*. Voided by: nothing a rider can switch. Search: the name check at `lib/src/area/area_service.dart:254`.
- **`P-PUSH-OPT-IN`** — the app registers with Firebase and stores a push identifier only after the rider agreed in the app's explanation (asked after following a stop, never on the first start) and the OS allows notifications; automatic FCM registration is off in the manifest. Symptom: `info-leak`. Tier: security-critical. *(documented, `lib/src/push/fcm_push_service.dart` comment: "Only once the user allowed notifications (asked after following a stop): no token, no device identifier on the server."; `AndroidManifest.xml` comment on `firebase_messaging_auto_init_enabled`)*. Voided by: nothing a rider can switch. Search: the checks at `lib/src/state/device_registration.dart:62` and `lib/src/push/fcm_push_service.dart:75`.
- **`P-PUSH-CLOSED-SET`** — a push message is read only when its `v` is `1` and its `type` and `kind` are known; it can only open a screen of the app (a route, a trip, a stop, the news) by ID, never a URL or another app; the title and body are shown as text. In the background Android itself shows a message's notification title and body, whatever its `v`; the closed set governs what the app does with it. Symptom: `x-link-handling`. Tier: security-critical. *(documented, `lib/src/push/push_alert.dart` comment: "Returns null for anything the app does not know"; README "Push")*. Voided by: nothing. Search: the version check at `lib/src/push/push_alert.dart:71`.
- **`P-BRANDING-OWN-HOST`** — operator logos and cover images are loaded only when their URL has the same scheme, host and port as the build's Supabase URL, no user info, query or fragment, and a path in the operator's own folder of the `operator-branding` bucket with plain file names; otherwise no image is loaded, so riders' phones never contact a host that an operator chose. Symptom: `x-location-disclosure`. Tier: security-critical. *(documented, `lib/src/data/branding.dart` comment: "Riders' phones load images only from there, never from a host the operator picked"; README "Branding")*. Voided by: nothing a rider can switch. Search: the check at `lib/src/data/branding.dart:23`.
- **`P-LINK-SCHEMES`** — the app opens an operator's contact link only for `https`, `mailto` and `tel`, a data publisher's link only for `http` and `https`, the link of a bus company's notice only for `https` and with its host shown (server#91), and always in another app, never inside the app. Symptom: `x-link-handling`. Tier: correctness-only. *(documented, `lib/src/ui/widgets.dart` comment: "The server allows only https, mailto and tel; check again here."; `lib/src/ui/find/find_widgets.dart` comment on `openWebLink`: "only http(s) links from the data are followed")*. Voided by: nothing. Search: `lib/src/ui/widgets.dart:293`, `lib/src/ui/find/find_widgets.dart:227`.
- **`P-CAPTCHA-PAGE-ONLY`** — the captcha web view loads only the app's own Turnstile page (as `https://buspilot.org/`), `about:`, `data:` and pages and frames on the host `challenges.cloudflare.com`; any other main-frame `http` or `https` navigation opens in the browser, everything else is refused. Symptom: `x-script-injection`. Tier: security-critical. *(documented, `lib/src/ui/captcha_view.dart` comment: "Only the captcha page and Cloudflare's challenge frames load here; links in the widget (privacy, terms) open in the browser.")*. Voided by: nothing a rider can switch. Search: `lib/src/ui/captcha_view.dart:100`.
- **`P-TEXT-PLAIN`** — text that operator staff wrote (names, posts, link labels), the notices of bus companies on imported routes (server#91) and push titles and bodies are shown with Flutter text widgets; nothing is rendered as HTML or Markdown, and links in a post or in a notice's text are not made clickable. Symptom: `x-script-injection`. Tier: correctness-only. *(maintainer, 2026-12)*. Voided by: nothing. Search: `grep -rn 'markdown\|Linkify\|flutter_html' lib` — 0 hits.
- **`P-NO-BACKUP`** — on Android, no data of the app goes into a cloud backup or a device-to-device transfer: the manifest sets `android:allowBackup="false"` (cloud backup on every version, transfer up to Android 11), `android:dataExtractionRules` that exclude every storage domain from both (from Android 12 on, where some phones transfer an app's data despite `allowBackup`), and `android:fullBackupContent` that excludes every domain on Android 11 and older as a second guard. Transfer to an iPhone is not configured. The session, the cached catalog with the follows and memberships, the settings, the area files and MapLibre's tile cache therefore stay on the phone, and a new phone starts at the language screen with a new anonymous account. Symptom: `x-data-retained`. Tier: security-critical. *(documented, `android/app/src/main/AndroidManifest.xml` comment on the application element: "No backups and no device-to-device transfer of the app's data"; `android/app/src/main/res/xml/data_extraction_rules.xml` and `backup_rules.xml` headers)*. On iOS the signed-in area files, the cached catalog with the timetables of followed routes and the kept route lines lie in the cache folder, which its backups leave out (rider-app#199, `lib/src/platform/app_folder.dart`). Voided by: iOS, whose backups include the rest of the app's data (`D-DEVICE-DATA`); a backup or transfer tool that ignores these settings (§1.9). Search: the attributes at `android/app/src/main/AndroidManifest.xml:27-29`; `aapt2 dump xmltree --file AndroidManifest.xml <apk>` shows them in the merged manifest of a built APK.
- **`P-DELETE-MY-DATA`** — "Delete my data" asks once, then deletes the anonymous account on the server through `delete_my_device` (the device, memberships, follows and the alert log follow by cascade, server side), signs out on the phone, stops push token updates, unregisters from FCM, clears the app's store, deletes the area files (the public ones, the signed-in ones and those of listed operators) and resets MapLibre's offline database, which holds the tile cache; afterwards the app starts again at the language screen. If the server call fails, nothing is cleared and the rider sees the error. Symptom: `x-data-retained`. Tier: security-critical. *(documented, `lib/src/data/supabase_api.dart` comment on `deleteMyData`: "Deletes the anonymous user; device, memberships, subscriptions and the alert log follow by cascade."; `lib/src/state/app_state.dart` comment on `eraseMyData`; `lib/src/platform/map_tile_cache.dart` comment on `MapLibreTileCache`)*. Each phone-side step runs on its own, so one that fails (the tile cache among them) is logged and the others still run. Voided by: a phone-side step that fails, which is only logged (`tryTo` in `eraseMyData`); data the platforms keep (Firebase; on iOS the phone's backups: `D-DEVICE-DATA`); the install-referrer flag, which is kept on purpose (`lib/src/state/local_store.dart` comment on `clear`). Search: the call at `lib/src/data/supabase_api.dart:570`; the phone-side steps end at `lib/src/state/app_state.dart:612`, the tile cache reset is at `lib/src/platform/map_tile_cache.dart:18`.
- **`P-UPLOAD-KEY-CHECKED`** — the release script refuses a bundle that is not signed with the upload key whose SHA-256 the README publishes, and the upload script checks the signature again before it sends the bundle to Play. Symptom: `wrong-output`. Tier: correctness-only. *(documented, README "Build"; "Upload": "The script checks the upload-key signature again")*. Voided by: a build and upload by hand in Play Console.

### Worked routing examples

Exported from the synthesized backtest and de-identified. Every closing row
carries its status; `VALID` takes none.

| Reported | Sink | Attacker needs | Symptom | Routes to | Licensed by |
| --- | --- | --- | --- | --- | --- |
| An operator sets its logo URL to its own web server and learns which riders open the app | branding image | an owner account | `x-location-disclosure` | `VALID` | `P-BRANDING-OWN-HOST` |
| A printed QR code with a public stop link adds that operator's public route to a rider's phone without asking | public link | a printed code | `x-link-handling` | `BY-DESIGN: property-disclaimed` **(closed)** | `D-PUBLIC-LINK-ADDS`, a stated limit (README "Public stop and route links") |
| The Supabase publishable key is in the app | the built app | nothing | `info-leak` | `KNOWN-NON-FINDING` **(closed)** | `KNF-PUBLISHABLE-KEY` |
| The app's map shows tiles from a third-party host, which sees the rider's IP address | map style | nothing | `x-location-disclosure` | `BY-DESIGN: property-disclaimed` **(closed)** | `D-MAP-REQUESTS`, a stated limit, maintainer |

## 1.12 Security properties the project does *not* provide

Each disclaimer names its boundary, its tier (the worst impact of a report it
would close) and the basis it rests on: a stated limit, or the absence of a
statement. A disclaimer on absence never closes a security-critical report.

| ID | The project does not provide | Conditions / boundary | Tier | False friend? | Provenance |
| --- | --- | --- | --- | --- | --- |
| `D-CLIENT-CHECKS-ADVISORY` | access control in the app: which screens, buttons and routes a device sees, and the code checks before a request, help the rider; the server decides | `identity`, `links`, `catalog-live`, `follows-push`; server `P-TENANT-RLS`. Basis: stated | security-critical | yes: a hidden route looks like a refused one | *(documented, README "Data": "row-level security decides what the anonymous device sees")* |
| `D-DEVICE-DATA` | protection of the phone's data from whoever holds the unlocked phone or its app data, and on iOS its backup: the session (access and refresh token), follow changes not sent yet, and the settings are stored unencrypted in the app's shared preferences, the cached catalog with the device's memberships and follows is an unencrypted file in the support directory on Android and in the cache folder on iOS, the public area files lie in the app's support directory, the signed-in ones there on Android and in the cache folder on iOS, and MapLibre's tile cache keeps the tiles of areas viewed until "Delete my data" (`P-DELETE-MY-DATA`); iOS backups include them, except what is in the cache folder (the signed-in area files and the cached catalog) | `identity`, `catalog-live`, `areas-nearby`; the platform's app sandbox keeps other apps out; Android backups and transfers are excluded (`P-NO-BACKUP`). Basis: stated (the cache by the `lib/src/state/local_store.dart` header, iOS backups and the session storage by the maintainer). | security-critical | no | *(maintainer, 2026-12)* |
| `D-PUBLIC-LINK-ADDS` | a confirmation before a public link adds a route: opening a public stop or route link, scanning one, or installing from a Play link that carries one adds the public route (for a stop, the first few public routes serving it) to the device without asking; on the first start such a link also skips the language screen and creates the anonymous account and its device row; the routes are listed in settings and can be removed there | `links`; only routes the server resolves as public (server `P-PUBLIC-ONLY-BY-VISIBILITY`). Basis: stated | correctness-only | no | *(documented, README "Public stop and route links": "adds the route, or every public route serving the stop, without an invite code")* |
| `D-PUSH-VIA-PLATFORMS` | keeping push from Google and Apple: the route and stop names, times and IDs pass through FCM (and APNs, once iOS has push); the Firebase Installation ID identifies the app instance to Google | `follows-push`; server `D-PUSH-VIA-PLATFORMS`. Basis: stated (the message text by the server model, the installation ID by the maintainer) | correctness-only | no | *(maintainer, 2026-12)* |
| `D-MAP-REQUESTS` | keeping the map hosts from learning where riders look: loading a map sends the phone's address, the map area and the language and theme to the style host and the tile hosts the style names; the alert settings screen of a followed stop shows a mini map centred on that stop at zoom 15.5, so the tile host gets the tiles around the followed stop with the phone's address each time it is opened; on "Stops near you" the map with every stop shows what the rider looks at: the area around them and their nearest stops once location is allowed (rider-app#180), else the prefecture on the phone or the last view, which the app remembers until "Delete my data" (rider-app#74), so the tile host gets those tiles too | `render`; the style host is the Buspilot website, which chooses the tile hosts. Basis: stated by the maintainer | correctness-only | no | *(maintainer, 2026-12)* |
| `D-IDS-IN-URLS` | secrecy of the IDs in request URLs: the topic stream's query lists the route, trip and operator IDs on screen and followed, the channel token request lists the same route IDs, and the catalog versions request lists operator IDs; public requests carry public codes, the words of readable links, area IDs and imported route refs; platform logs in front of the Engine may keep them | `catalog-live`, `links`, `areas-nearby`; route and trip IDs, not stops; server `P-LOGS-NO-POSITIONS` covers request paths, not query strings, and `R-PLATFORM-LOGS`. Basis: stated by the maintainer | correctness-only | no | *(maintainer, 2026-12)* |
| `D-ENGINE-CONTENT` | limits on what the Engine sends: the live API, the topic stream and the area files are trusted for content and checked for format version only; there is no size limit on an area file or a stream message beyond timeouts, and an area file URL in the catalogue is resolved against the Engine's address, so an entry of the public catalogue with an absolute URL would be fetched from that host, without a token (an entry of the signed-in catalogue only from the Engine itself) | `catalog-live`, `areas-nearby`; the Engine is a trusted collaborator (server model). Basis: stated (the trust by the server model, the missing limits by the maintainer) | correctness-only | no | *(maintainer, 2026-12)* |
| `D-NO-PINNING` | certificate pinning: release builds trust every certificate authority the phone trusts | every family that talks to a server. Basis: stated by the maintainer | security-critical | no | *(maintainer, 2026-12)* |
| `D-SYSTEM-LOG` | a silent release build: error messages with exception text go to the system log (logcat on Android), which apps with log access and a connected computer can read | all. Basis: stated by the maintainer | correctness-only | no | *(maintainer, 2026-12)* |
| `D-RELEASE-BY-ONE` | a gate between `main` and riders' phones beyond the maintainer: `main` has no branch protection or ruleset, the check runs on pull requests but no merge waits for it, and one person builds the release on their own machine with the upload key and uploads it; Google re-signs it with the app signing key it keeps | `release`. Basis: stated by the maintainer (settings read from GitHub, 2026-12-16) | security-critical | no | *(maintainer, 2026-12)* |
| `D-IOS-NO-PUSH` | alerts on iOS: iOS builds have no Firebase configuration and receive no push | `follows-push`. Basis: stated | correctness-only | no | *(documented, `lib/main.dart` comment: "iOS has no Firebase configuration yet.")* |

Well-known attack classes the project leaves to others: denial of service
against the server and the Engine (their limits), abuse of anonymous
accounts (server `D-ANON-ACCOUNTS-FREE`), and everything that needs a role
on the server (the server model).

## 1.13 Downstream responsibilities

What the operator of a deployment (today the Buspilot team; anyone who
builds the app for another project alike) must do for §1.5–§1.11 to hold.

- **`R-BUILD-CONFIG`** — build releases with an `https` `SUPABASE_URL`, the
  project's publishable key (never a secret key), an `https` `ENGINE_URL`,
  the Turnstile site key when the project requires a captcha, and no map
  style override *(documented, `lib/src/config.dart`; README "Captcha")*.
- **`R-APP-LINK-FILES`** — keep `/.well-known/assetlinks.json` (with the
  app signing key) and `/.well-known/apple-app-site-association` on
  `buspilot.org`, so links open the app and not another app *(documented,
  README "Certificates", which says the App Links file must list the app
  signing key)*.
- **`R-JOIN-URL-FRAGMENT`** — make invite QR codes with the code in the
  fragment (`https://buspilot.org/join#code=…`), which Office does by
  default *(documented, README "Invite links": "The admin console should use
  `NUXT_PUBLIC_RIDER_JOIN_URL=https://buspilot.org/join#code={code}`")*.
- **`R-RELEASE-FROM-MAIN`** — bump the version in a pull request and build
  releases only from `main` after it is merged, with the release script;
  run uploads only when the maintainer asks *(documented, README "Version";
  "Upload": "Agents run it only when the maintainer asks for that
  upload")*.
- **`R-UPLOAD-KEY`** — keep the upload keystore and its secret outside the
  repository, in the maintainer's secret store and on their machine;
  ask Google for an upload key reset when it leaks *(documented, README
  "Upload key")*.
- **`R-MIN-BUILD`** — raise the minimum build only once the new build is
  live in the store (server `R-MIN-BUILD`) *(documented, server model
  `R-MIN-BUILD`)*.
- **`R-STYLE-HOSTS`** — the website chooses the tile hosts in the map
  styles; it decides what the map hosts learn (`D-MAP-REQUESTS`)
  *(documented, README "Development": "the app never names a tile
  provider")*.

## 1.14 Known misuse patterns

- **A release built with a secret key in `SUPABASE_PUBLISHABLE_KEY`**: the
  key would be in every installed app and bypass row-level security
  (`R-BUILD-CONFIG`).
- **A release built with `MAP_STYLE_OVERRIDE`**: the map then loads from a
  host the Buspilot team did not choose (`R-BUILD-CONFIG`).
- **An invite QR code with the code in the path or query**: the code then
  reaches web server logs when the app is not installed
  (`R-JOIN-URL-FRAGMENT`).
- **Handing over a phone without "Delete my data"**: the next person sees
  the follows and memberships (`D-DEVICE-DATA`).
- **Sideloading a bundle signed with the debug key**: App Links then do not
  verify for it, and it is not the app Play delivers (`P-UPLOAD-KEY-CHECKED`).

## 1.15 Known non-findings (recurring false positives)

Every entry is discharged by a claim in this document, matched on the
behaviour of the code, scoped to named components, and carries its own
provenance.

| ID | Components | Symptom / attack class | What gets reported | Conditions for an exact match | Discharged by | Provenance |
| --- | --- | --- | --- | --- | --- | --- |
| `KNF-PUBLISHABLE-KEY` | identity, catalog-live | `info-leak` | the Supabase URL and key, or the Firebase options, are in the app | the key is the project's publishable key and the report shows no read or write beyond what the server allows it; the Firebase values are public identifiers | `D-CLIENT-CHECKS-ADVISORY` | *(documented, `lib/src/config.dart` comment: "Public by design; RLS protects data"; README "Push": "public identifiers")* |
| `KNF-CERT-FINGERPRINTS` | release | `info-leak` | the README publishes the upload key's and the app signing key's certificate SHA-256 | the values are certificate fingerprints, not keys | `P-UPLOAD-KEY-CHECKED` | *(documented, README "Certificates")* |

## 1.16 Conditions that would change this model

Revise the model when any of these happens:

- The open work on caching, polling and push-token writes lands
  (buspilot-org/rider-app#142, #143, #146), or the local cache moves to a
  file.
- A change to identity: accounts with a name or email, another sign-in
  method, a change to the captcha.
- Push on iOS or an App Store release; another push provider.
- A new outbound integration: analytics, crash reporting, a third-party
  script or font host, another map provider named in the app.
- A new link or QR format, a new host for app links, or a link that does
  something without the rider's confirmation.
- The position sent anywhere, used in the background, or used for
  something other than finding the prefecture, sorting stops and showing
  the rider on the map.
- Rendering operator text as markup (Markdown in posts, clickable links).
- A change to the release path: branch protection, a release workflow, a
  second person or CI with the upload key.
- The Android backup rules changed or removed (`P-NO-BACKUP`), iOS data
  excluded from backups, encrypted storage or certificate pinning added; a
  step dropped from "Delete my data" (`P-DELETE-MY-DATA`).
- A change in the server model that moves a check between the server and
  the app.
- The first release tag (bind the model to it).
- A report that cannot be routed to exactly one §1.17 disposition.

## 1.17 Triage dispositions

| Disposition | Meaning | Licensed by |
| --- | --- | --- |
| `VALID` | Violates a claimed property, via an in-scope adversary and input. | §1.11, §1.7, §1.10 |
| `VALID-HARDENING` | No §1.11 property violated, but the app makes a §1.14 misuse easy enough to harden. Private; maintainer discretion; usually no CVE. | §1.14 |
| `OUT-OF-MODEL: trusted-input` | Requires attacker control of an input marked trusted. | §1.7 |
| `OUT-OF-MODEL: adversary-not-in-scope` | Requires an excluded attacker capability. | §1.10 |
| `OUT-OF-MODEL: unsupported-component` | Lands in out-of-scope code, including the server (triage it against the server model). | §1.3 |
| `OUT-OF-MODEL: non-default-build` | Requires a §1.6 configuration marked dev-only or unsupported. Non-default alone is not enough. | §1.6 |
| `OUT-OF-MODEL: dependency-contract` | Root cause is a dependency failing its own contract; the app's use is conformant. Forward upstream. | §1.9 |
| `BY-DESIGN: property-disclaimed` | Concerns a property explicitly not provided. | §1.12 |
| `KNOWN-NON-FINDING` | Matches a documented recurring false positive. | §1.15 |
| `MODEL-GAP` | Fits none of the above. | triggers §1.16 |

Precedence (first matching rule wins):

1. An exact §1.15 pattern → `KNOWN-NON-FINDING`.
2. Unsupported component → `OUT-OF-MODEL: unsupported-component`.
3. Unsupported configuration → `OUT-OF-MODEL: non-default-build`.
4. Conformant use of a dependency that violated its own contract →
   `OUT-OF-MODEL: dependency-contract`.
5. Required control of a trusted input → `OUT-OF-MODEL: trusted-input`.
6. Required excluded attacker capability →
   `OUT-OF-MODEL: adversary-not-in-scope`.
7. Explicitly disclaimed property → `BY-DESIGN: property-disclaimed`.
8. Violated claimed property → `VALID`; otherwise an easy-to-prevent §1.14
   misuse may be `VALID-HARDENING`.
9. No unique supported conclusion → `MODEL-GAP`.

Closure constraint, all statuses: a disposition that closes a report against
the reporter (`OUT-OF-MODEL: *`, `BY-DESIGN: *`, `KNOWN-NON-FINDING`) must be
licensed by a **documented** or **maintainer** claim. An **inferred** claim
only escalates, under every policy. Under `strict` (this model) an
**assumption** also only escalates. Under `relaxed` an **assumption** may
license a provisional close for `trusted-input`, `adversary-not-in-scope`,
`unsupported-component`, `non-default-build` or a non-security-critical
`property-disclaimed`, never `KNOWN-NON-FINDING`, a security-critical
`property-disclaimed` or `dependency-contract`. A disclaimer that rests on the
absence of a statement never closes a security-critical report. `VALID` and
`MODEL-GAP` fail safe under every policy. An accepted model has zero
**inferred** and zero **assumption** claims.

Every closing disposition carries a status: `closed` (licensed by a
**documented** or **maintainer** claim), `provisional` (a `relaxed`-policy
**assumption** close; cite the `QN`, keep the §1.18 item open, re-open on
challenge) or `escalated` (the route is right but its claim cannot close yet;
hand to the maintainer with the intended disposition and the blocking `QN`).
Report both, as `DISPOSITION (status)`. An escalated finding is not a
`MODEL-GAP`.

## 1.18 Open questions for the maintainers

Not applicable — the maintainer answered the three waves (Q1–Q14) on 2026-12-16, accepting every proposed answer; the claims they ratified carry the maintainer tag, the questions and their answers are recorded in `docs/threat-model-pilot-notes.md`, and the questions were retired as the procedure requires.

## 1.19 Machine-readable companions

`threat-model.yaml` (schema `threat-model-sidecar/v2`) and
`threat-model.json` (the plugin's `schema.json`, `spec_version` 1) sit
beside this file at the repository root. Authority order: prose > yaml >
json. The YAML records the SHA-256 of the exact prose bytes it was derived
from; the JSON is a lossy export bound only by commit and date and is never
a triage input. Regenerate both whenever this file changes. The JSON is
completed by hand after export: the plugin's exporter takes the first
paragraph of §1.2 as `description`, cannot read §1.4's tags for
`trust_boundaries`, folds **maintainer** into **documented**, has no
`dependency-contract` disposition, and folds **assumption** claims into
**inferred**; the prose and the YAML carry all ten dispositions and every
tag kind.

## Appendix: prior security-policy back-map

Not applicable — the repository had no `SECURITY.md` and no document titled threat model at the bound commit; the statements mined for this model come from the README, `lib/src/config.dart`, the manifests and source-file comments, each cited inline, and from the sibling server model.

## Appendix A: glossary

| Term | Plain meaning |
| --- | --- |
| Threat model | The written security contract between a project and the people who run or use it. Not a bug list; it describes the project as it is. |
| Rider app | The Buspilot app for parents, students and passengers ("Buspilot" on Google Play). |
| Operator | A customer of Buspilot: a school, a driving school, a hotel. |
| Operator of the deployment | Whoever runs the Supabase project, the Engine, the Firebase project, this repository, the upload key and the Play listing (today the Buspilot team). |
| Anonymous account | The account the app makes on the first start; it has no name or email and stands for the phone. |
| Invite code, public link | An invite code lets a device join an operator's private routes; a public stop or route link (`/s/…`, `/r/…`) opens a public route without a code. |
| App Links, Universal Links | Android's and iOS's way of opening an app for links to a verified web host (`buspilot.org`). |
| Install referrer | Text that a Google Play link carries to the app it installs. |
| FCM, FID | Firebase Cloud Messaging, Google's push service; the Firebase Installation ID it sends to. |
| Engine | Buspilot's server process for live positions, arrival times, push and the public area files. |
| Area file | A public timetable of a whole area that the app downloads and searches on the phone. |
| Triager | Whoever decides whether an incoming report is a real problem, citing the section that justifies the call. |
| Disposition | The single bucket a report lands in after triage (§1.17). The set is closed. |
| Provenance tag | Who said so: **documented** (a source in this repository or a sibling model), **maintainer** (confirmed in a question wave), **assumption** (a cautious default to be ratified), **inferred** (an open question). Only the first two can close a report. |
| Close / escalate | Closing tells the reporter "not a problem for us" and needs a documented or maintainer claim. Otherwise the report goes to the maintainer with the intended disposition. |
| Security-critical / correctness-only | The tier of a property or disclaimer: whether a violation is a vulnerability or a bug. |
| False friend | Something that looks like a security guarantee but is not. |
