# Buspilot rider app

App for parents, students and passengers of [Buspilot](https://buspilot.org), a bus tracking service for privately operated buses (schools, kindergartens, driving schools, hotel shuttles, sports clubs).

- Know when the bus comes: arrival times for your stops, alerts a few minutes before the bus arrives.
- One place for everything about the bus: today's status, cancellations, delays, announcements, service calendar.
- No account and no personal data: join an operator with an invite code or QR code. Alerts are computed on the server without the phone's location. The only location permission is optional and foreground only: asked when the rider first looks for a bus, to get the timetables of the prefecture they are in, and when they tap "use my position" on "stops near you" (once allowed, used when that screen opens), to sort stops and show the rider on the map; the position is never sent to Buspilot. "Stops near you" shows a map with every stop of the prefectures on the phone, also without location: counts from afar, stops closer up, the single poles closest; tapping a stop or finding it by name opens its next buses (`lib/src/ui/find/stop_map.dart`).

iOS and Android. The backend is [buspilot-org/server](https://github.com/buspilot-org/server) (Supabase).

## Development

The app talks to a Supabase project. For development, run the local stack of
[buspilot-org/server](https://github.com/buspilot-org/server) (`npx supabase start`
in its clone) and put its URL and publishable key in `config/local.json`
(git-ignored), starting from `config/example.json`:

```json
{
  "SUPABASE_URL": "http://127.0.0.1:55321",
  "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_…"
}
```

Maps use the Buspilot styles from the website
(`https://buspilot.org/maps/styles/buspilot-{ja,en}[-dark].json`): Japanese or
English labels by the app language, the dark style in the dark theme. The
styles decide which tiles are loaded, so the tile source can change on the
server without an app update; the app never names a tile provider. The map's
ⓘ button shows the attribution from the style (© OpenStreetMap contributors,
© OpenMapTiles).

For development only, `MAP_STYLE_OVERRIDE` replaces the Buspilot styles with
another MapLibre style URL (`{lang}` becomes `ja` or `en`), for example a
local preview of the brand styles; `MAP_STYLE_OVERRIDE_DARK` is its dark
counterpart (empty: the override style in both themes). `"MAP_STYLE_OVERRIDE":
"none"` builds without maps (arrival times only).

**Captcha** (server#10). When the Supabase project requires a captcha
for sign-ins (Supabase Auth with Cloudflare Turnstile), set
`TURNSTILE_SITE_KEY` to the widget's site key (public). Every anonymous
sign-in then gets a Turnstile token first: the first start after the language
choice, and a join or public link that finds the session gone. Turnstile
runs in a web view that stays invisible unless Cloudflare asks the person to
tick the box (appearance "interaction-only"; the box and a line of text then
show at the bottom of the screen, above the splash). The page is loaded with
the address `https://buspilot.org/`, so the widget's hostnames in Cloudflare
must include `buspilot.org`; links in the widget open in the browser. No
token within 30 seconds, or within 3 minutes once the box shows (offline,
blocked, a Turnstile error) fails the sign-in like being offline (at the
start: the start screen with "Try again"); a
token Supabase refuses (expired, used) is replaced once. A device that is signed
in already never sees it: refreshing a session needs no captcha. Empty
(default): no captcha, for the local stack and projects without one. To try
it locally, turn on `[auth.captcha]` in the server's `config.toml` with
Cloudflare's test secret `1x0000000000000000000000000000000AA` (always
passes) and use the test site key `1x00000000000000000000AA` (passes,
visible) or `3x00000000000000000000FF` (forces the interactive box).

```bash
flutter pub get
flutter run --dart-define-from-file=config/local.json
```

On a phone or emulator, forward the local API port first; debug builds allow
plain HTTP to 127.0.0.1 and 10.0.2.2 only:

```bash
adb reverse tcp:55321 tcp:55321
```

The seed has the demo invite code `DEMO-KOBE-2026`. Until the engine fills
`trip_instance` and `stop_event`, fake live trips (one on its way and late, one
planned, one cancelled) can be written into the **local** database:

```bash
tool/fake_live_trips.sh          # arrival times only (seed default)
tool/fake_live_trips.sh --map    # route A visible on the map too
tool/fake_live_trips.sh --clean
```

### Invite links

The canonical invite link, for QR codes and anything the admin console
prints or shares, is:

```text
https://buspilot.org/join#code=<code>
```

- The code is in the fragment (`#…`), which browsers never send to a
  server, so it does not end up in web server or proxy logs when the app is
  not installed and the link opens in a browser.
- `buspilot.org` is the host the app links are verified for (Android App
  Links: `/.well-known/assetlinks.json`; iOS Universal Links:
  `/.well-known/apple-app-site-association`, both served by the website,
  website#9), so the link opens the app directly.

The app also accepts, typed, scanned or opened:

- `https://buspilot.org/join/<code>` (the first format; the code reaches the
  server in the path);
- `https://app.buspilot.org/join#code=<code>`, the admin console's current
  default (`NUXT_PUBLIC_RIDER_JOIN_URL`). Scanned in the app it works; scanned
  with the phone's camera it opens the admin console's host, which is not an
  app link host. **The admin console should use
  `NUXT_PUBLIC_RIDER_JOIN_URL=https://buspilot.org/join#code={code}`.**

Try a link on Android with:

```bash
adb shell am start -a android.intent.action.VIEW -d 'https://buspilot.org/join#code=DEMO-KOBE-2026' org.buspilot.rider
```

### Public stop and route links (printed QR codes)

Operators print QR codes for public routes in lobbies and at stops
(rider-app#36). They hold a short code, never an invite code, and no
operator name:

```text
https://buspilot.org/s/<code>   a stop
https://buspilot.org/r/<code>   a route
```

The code is 7 characters of lowercase Crockford base32 without i, l, o, u
(server#70); printed sheets add `?src=<sheet id>`, which the app ignores.
Without the app the link opens the web page; with it, the same link opens
the app (App Links / Universal Links, same files as above). The app then:

1. resolves the code (`rpc/resolve_public_code`);
2. adds the route, or every public route serving the stop, without an
   invite code (`rpc/join_public_route`), unless the phone has it already;
3. opens the route at that stop, with the stop's next bus on top. A first
   start from a link skips the language screen (the phone's language;
   changeable in settings).

A code that is unknown, revoked or no longer public shows a calm notice;
when the engine's public `404` names the operator (`GET
/v1/public/stops/c/<code>`), its contact links from Supabase are shown too.
An operator can also switch on readable links with a name it chose
(server#71), for websites and emails; printed sheets keep the short code:

```text
https://buspilot.org/s/<name>/<stop>
https://buspilot.org/r/<name>/<route>
```

The app asks the engine for the code first (`GET
/v1/public/links/stops/<name>/<stop>`), then goes on as above. A link that
leads nowhere shows the same calm notice; without an answer from the engine
(no network, too many tries) the app offers to try again.

Routes added this way are listed in settings ("Routes from QR codes") and can
be removed there (`public_route_member`, with the stops followed on them).

**After installing from the web page:** the website's Play button carries
the page in the install referrer
(`…details?id=org.buspilot.rider&referrer=link%3D<url-encoded page link>`).
On the very first start, Android reads it once through Play's Install
Referrer API (on the phone only; `MainActivity.kt`) and opens that stop. iOS
has no such referrer, so an empty home on iOS offers "Scan the code again".
The in-app scanner reads invite codes and these links alike.

Try it on Android with:

```bash
adb shell am start -a android.intent.action.VIEW -d 'https://buspilot.org/s/5f11dww' org.buspilot.rider
```

Screenshot scenes (ja/en) of these screens are rendered by
`test/public_link_scenes_test.dart` (`--dart-define=SCENES=true`).

## Tests

```bash
flutter analyze
flutter test
```

Widget tests run against an in-memory backend (`test/fakes/`). The integration
test joins with the demo code, follows a stop and checks home, against the
local stack; it needs a device or emulator:

```bash
flutter test integration_test -d <device> --dart-define-from-file=config/local.json
```

`integration_test/stop_maps_tiles_test.dart` checks the maps kept around
followed stops when the tiles get a new address. It brings its own map server
and needs no Supabase:

```bash
flutter test integration_test/stop_maps_tiles_test.dart -d <device>
```

## Code layout

| Folder | Content |
|---|---|
| `lib/src/area/` | Timetables of whole areas (server#95 area files: public, signed-in, and of operators listed in search): download and cache by version, stop search (kanji, kana, romaji), departures and direct buses planned on the phone |
| `lib/src/data/` | Read models over the PostgREST JSON, the `BuspilotApi` interface and its Supabase implementation, next-arrival logic (`arrivals.dart`) |
| `lib/src/state/` | `AppState` and the on-phone store (settings, offline cache) |
| `lib/src/ui/` | Screens: language, join and QR scan, home, route and map, alert settings, news, calendar, settings |
| `lib/src/l10n/` | Translations (ARB, ja/en) and the generated localisations |
| `lib/src/push/` | Push: token registration, notification channels and alert messages (`PushAlert`); FCM on Android (`FcmPushService`), nothing elsewhere (`NoPushService`) |
| `tool/` | Development scripts |

**State management:** one `ChangeNotifier` (`AppState`) provided through an
`InheritedNotifier` (`AppScope`). The app has one shared state (what the device
may see, plus today's trips) and a handful of screens, so no framework is
needed; screens keep their own form state.

**Data:** row-level security decides what the anonymous device sees. The app
reads its routes through `rpc/my_routes` (routes of joined operators plus
followed routes, with the same embeds as `route`; a public route opened from a
link is read from `route` by id), service days through `rpc/service_days`
(national holidays applied on the server) and holiday names from
`national_holiday`, for about 13 months from this month, plus `operator` and
`service_calendar` of the device's operators only, `post` (general posts are
members-only on the server) and the device's memberships and subscriptions. All of it is cached as JSON for
offline use.
**Changes to follows without signal (rider-app#174):** following, changing and
unfollowing a stop shows at once and waits in a small list on the phone
(`lib/src/state/follow_queue.dart`) until it is sent, in order. A new follow
carries an id made by the app, so sending it again makes no second one; that
needs a server with `p_id` and `p_replaces` (server#358). Home says which
follow has no alerts yet, and when a change was refused.

**Paused follows (server#260):** while an operator's live times and alerts are
paused, the server sets `subscription.live_paused_at`. The card of the followed
stop and its alert settings then say so, until the server clears it (the routes
run again, or a single trip is shown live); both reach an open app through the `me` topic. The one push
about it is a `follow_notice`. Reading follows needs a server with that column.

Stop locations come only from the `stop_location` view: at map
level all stops, for arrival-times-only audiences the first two followed stops
per operator (the mini map), else none.

**Keeping it current (rider-app#148):** while the app is in the foreground
it holds one Server-Sent Events stream to the engine (`/v1/live/stream`,
server `engine/README.md`, "Topic stream"), closed in the background. Its
topics: the device's own data (`me`), the routes and trips on screen, then
those the device follows, then its other routes and tours (at most 20), and
its Office operators. To change the topics it opens a new stream, then closes
the old one once the new one delivers; it reconnects with backoff and jitter
(after a `429` at least as long as asked). The catalog is stored with the
version of each part (`timetable`, `places`, `posts`) of each operator it
matches, read before the load for every Office operator the device may see
(an operator that came during the load: the catalog once more). When the stream
tells that a version moved (on connecting too), the app asks
`rpc/catalog_changes` what changed since its version and reads only those
rows by id, 100 per request (a reset, or more than 500 rows: the whole
catalog; a failed read is tried again after 1, then 2 minutes, the third
failure reads the whole catalog). `me` tells when the device's access (the whole catalog), its follows
or its group's tours changed. A change of routes, stops or the timetable
reads the follows too (staff changes can end follows). A changed row that
does not come back is dropped, posts too: the server counts timed posts
(server#258), so a post published for later is listed as changed again
when its time comes and an expired one when it expires, within about a
minute; the app does not ask for them again (rider-app#152). It still hides
an expired post itself, for a phone that is offline or within that minute.

**Route channels (rider-app#169):** when the engine has Centrifugo
(server `engine/README.md`, "Route channels on Centrifugo"), the routes of
that list go on Centrifugo channels instead of the stream: one WebSocket
per app (the `centrifuge` package), one subscription per route, with the
tokens from `GET /v1/live/centrifugo/token`. A channel carries the route's
live part (the trips around now); its first publication comes from
Centrifugo's cache, later ones as fossil deltas. Tokens are asked again
before they expire, when the server unsubscribes a route (access or
audiences changed: no token means the route is gone, as `not_found` on the
stream; a new channel is subscribed at once), and when a channel says the
engine restarted (`resubscribe`). The routes go back on the stream while
the channels do not work: the engine answers `404` (no Centrifugo: asked
again after an hour), tokens cannot be had (asked again with backoff), or
the client has not connected for 10 seconds; they move again once it
connects. `me`, operators and trips stay on the stream. Hidden screens
leave their channel as they leave the stream (rider-app#157).

The whole catalog is read at a cold start without a recent copy, after the
rider's own changes (join, follow, leave), after a news or follow notice
push, on pull-to-refresh, and otherwise when it is older than 6 hours (a
safety net) while the stream works and every Office operator on it told its
versions, or 20 minutes otherwise (rider-app#140).
A copy younger than 6 hours with its versions is brought up to date at start
by the stream's first messages instead. Back in the app within a minute of
the last update, nothing is read (rider-app#141).

**Live data:** which trips exist is read from `trip_instance` without stop
events, with the catalog, on a new service day, when the engine names a trip
the app does not know, and when `me` says the group's tours changed. Trip
progress, stop states and ETAs come from the stream or the route channels,
joined with those trips by id; the Live API is polled
every 30 seconds while a screen is open (`ETag`, so mostly `304`) only for
routes and trips that are not on the stream or have not said anything on this
connection yet (or while it is not connected).
Imported routes have no trips in the database. Where the publisher of the
timetable also has live data (`publisherHasRealtime` in the area file,
server#47), the routes the rider follows and the one on screen are on the
stream too (by ref, `route:<feed key>:<GTFS id>`), and their runs are kept
apart (`PublisherRuns`): never in the phone's cache, matched to the timetable
by `tripId`, day and the place of each stop, and gone when the engine no longer
lists them, or a minute after the connection to it is lost. Then the timetable's times
show again, marked as timetable.
With them come the publisher's own notices (`notices`, server#91): a detour, no
buses over New Year. They are shown until they end, for at most an hour without
a connection, on the route, on the page of a bus they concern and at the stop;
the card of a followed ride has one line that leads there. No push. The text is
the bus company's own, as plain text that can be copied, mostly in Japanese
only: in English a heading says so, and nothing is translated. A partial stream
message says nothing about notices; a whole one without them means none.
Supabase (`trip_instance` with `stop_event`, only trips that are not planned)
is read for live state only where the engine does not answer, at most once a
minute; live trips with their planned stops (`trip_instance_stop`) are read
once a minute for members while the stream is not connected, as only
Supabase lists them, and every 10 minutes while it is and the device has
tours (edits of planned stops reach only a tour's own `trip:` topic). No Supabase Realtime.

**Push:** Android uses Firebase project `buspilot-84a51` (`android/app/google-services.json`,
`lib/firebase_options.dart`: public identifiers). After the user follows a stop
and agrees, the app asks for notification permission and stores its Firebase
Installation ID (firebase_messaging 17 `register()` / `onRegistered`) in
`device.push_token`; the engine sends to it. Without Firebase (iOS for now, or
if it fails to start) the app works without push.

The iPhone app therefore offers no alerts for now (`AppState.offersAlerts`):
no alert times or pause, and its texts do not name alerts (except the privacy
text, which says what the server stores). Following a stop, or a bus found by
search, puts its next bus on the home screen. All of it comes back by itself
once push works there. Texts that name alerts take `alerts` (`on` or `off`) in
the ARB files.

The engine's messages are described in buspilot-org/server
`engine/README.md` ("Push message format"). The app:

- creates the Android channels `arrival_alerts`, `trip_changes` and `news`
  (news makes a sound but does not pop up), named in the app's language
  (`MainActivity.kt`);
- shows an alert that arrives in the foreground in a snack bar, with a button
  to the stop;
- opens the route (or live trip) at the stop and trip of a tapped
  notification, also when the notification started the app;
- news posts the operator sends as a notification (`type` `post`,
  server#136): a tap opens the news, scrolled to the post and outlined (shown
  even if its category is hidden in the list). The category filter is on this
  phone only, so it hides the snack bar in the foreground, but the system
  still shows the notification in the background;
- keeps `device.language` current (the server writes the text in it) and
  registers again when the engine cleared an invalid `push_token`;
- ignores messages with a `v` other than `1`, unknown types and unknown `kind`
  values.

**Open timetables (find a bus):** with `ENGINE_URL` set, the app downloads
the public area files (`GET <engine>/v1/public/areas`, then
`/v1/public/areas/<id>/<version>.json`; format in buspilot-org/server
`docs/area-files.md`): only those of the prefectures the
rider uses (rider-app#144). When they first look for a bus, the app asks for
the position, compares it on the phone with rough prefecture outlines
(`assets/geo/prefectures.json`, made by `tool/prefecture_outlines.py` from
Natural Earth, public domain) and downloads the prefecture they are in, and a
neighbour within 10 km; without a position the rider picks from a list. Areas
of followed stops are kept too, and one that is neither chosen nor followed is
removed. The catalogue is asked at start and on resume, at most every
5 minutes, with `If-None-Match`; an area file is downloaded only when its
version changed (it is immutable) and kept in the app's support directory.
Operators under the ODPT Basic License are in a second set
(`GET <engine>/v1/member/areas`, rider-app#199): we may show their timetables
in the app, but not hand them out. The app asks for it with the anonymous
device's access token, which never goes to a public address
(`MemberAreaSource`), keeps these files apart and out of backups
(`folderOutOfBackups`), and shows an area that is in both sets as one
(`area_merge.dart`). Without a session, or while the engine is busy
(`Retry-After`), it goes on with the public files and the copies on the phone.
Don't export or share these files, also not in tests or screenshots.
A third set has the public routes of operators who work with Buspilot and
switched on "listed in search" (`GET <engine>/v1/public/listed-areas`,
server#113; an engine without it answers 404, and refuses the topic `search`,
which the app then leaves out). Only search
uses it: the rider's own routes still come from the database. The topic stream
tells on the topic `search` when it changed, so an operator or route that was
taken off is gone from open apps within seconds (when the download fails, it is
tried again a few times, and with the next connection). Its operators have no licence
note, and their buses can be live: the page of a bus (`RideDetailScreen`)
watches its route's topic while it is open and finds its trip by `tripId`
and day (`ride_live.dart`). It also reads the whole route once, as the topic can
leave out buses that are not due soon and one of them may be cancelled.
"See the bus on the map" and "Notify me for this bus" first add the public
route (`join_public_route`), as its QR code would; the screens say so.
Search and planning run on the phone over these files, so neither what the
rider types nor their position reaches a server; it can only tell which
prefectures' files are downloaded, of which route a bus with live state is
opened, and at which stop with live times the next buses are. Every screen that shows this
data names the publisher, licence and "as of" date (gtfs-data.jp terms), and
labels every time "timetable", except where the bus is known: the page of a bus
of a listed operator, and buses whose publisher has live data (server#47). For
those the stop's page asks `GET /v1/live/stops/<ref>` every 30 seconds while it
is on top, for at most 8 poles with buses within two hours (`stop_live.dart`). For
the bus companies' notices it asks for its poles without such a bus too (8 in
all), on opening, once more at the next turn, then every two minutes.
The list of connections between two stops stays the timetable. When no bus goes directly, results
offer one change at a stop of the same name in the same area (at least 3
minutes, at most 90 minutes of waiting). "Notify me for this bus" ("Add to
home" on the iPhone) makes a follow (`rpc/follow_stop`, server#73) of the stop where the rider gets on, with
the row ids from the area file: that trip only, or every bus of its route
there; `rpc/my_routes` then returns the imported route, and its home card says
"timetable" (`operator.source = 'import'`) instead of a live status, unless the
publisher tells about that bus. "Stops near
you" shows the areas' stops on a map and, once the rider taps "use my
position" (or on opening, when location is already allowed), the nearest
stops with walking minutes, with the map moved to the rider (rider-app#180)
(`DevicePositionSource`, while the app is open: a last known position of at
most 2 minutes and 200 m, else one fix of medium accuracy, and one of high
accuracy only if that does not come in time; never in the background, never
sent).
Screenshot scenes: `test/find_scenes_test.dart` (`--dart-define=SCENES=true`).

**Branding:** operator logos and cover images (`branding.logo_url`,
`cover_url`) load only from the operator's folder in the `operator-branding`
bucket on the app's own Supabase host, so riders' phones never contact a host
an operator picked.

## Release (Android)

The app is "Buspilot" (`org.buspilot.rider`) in Google Play. Google keeps the
app signing key (Play App Signing); we sign uploads with an **upload key**.

**Upload key.** A PKCS12 keystore (alias `upload`, one password for store
and key, valid until 2054). It lives outside the repository:

- the maintainer's password manager: the password, the keystore file as an
  attachment and its certificate SHA-256;
- a file on the maintainer's machine.

The keystore and its password never go into the repository, chat or web
forms. If the upload key is lost or leaked, the Play Console account owner
asks Google for an upload key reset (Play Console, "App integrity").

**Signing config.** `android/app/build.gradle.kts` reads, environment first:

| Environment variable | `android/key.properties` | Meaning |
|---|---|---|
| `BUSPILOT_UPLOAD_STORE_FILE` | `storeFile` | path to the keystore (absolute, `~/…`, or relative to `android/`) |
| `BUSPILOT_UPLOAD_STORE_PASSWORD` | `storePassword` | keystore password |
| `BUSPILOT_UPLOAD_KEY_ALIAS` | `keyAlias` | default `upload` |
| `BUSPILOT_UPLOAD_KEY_PASSWORD` | `keyPassword` | default: the store password |

`android/key.properties` is git-ignored. Put only the path in it and leave
the password in the password manager:

```properties
storeFile=/path/to/buspilot-rider-upload.jks
keyAlias=upload
```

Without a keystore and password, release builds are signed with the debug
key (with a Gradle warning), so contributors can build; Play rejects such
bundles. A release build with only one of path and password, or a path to a
missing file, fails. Debug builds ignore all of this. The environment
variables are for CI later.

**Version.** `version: x.y.z+N` in `pubspec.yaml`: `x.y.z` is the
`versionName` riders see, `N` the `versionCode`. Every upload to Play, to any
track, needs a higher `N` than all earlier uploads, so raise `N` by one for
each upload, even a rebuild of the same `x.y.z`. Raise `x.y.z` (semver) when
what riders get changes. Bump the version in a pull request and build from
`main` after it is merged, so each uploaded bundle matches a commit.

**Build** (needs `config/demo.json`, git-ignored, from the maintainer, the
1Password CLI signed in, and the password reference below):

```bash
tool/build_android_release.sh config/demo.json
```

**Password reference.** The repository doesn't say where the password is
kept. Point the script at the password manager entry with a 1Password secret
reference, for example once in your shell profile:

```bash
export BUSPILOT_RIDER_UPLOAD_PASSWORD_REF='op://<vault>/<item>/<field>'
```

This is a pointer, not the password. Without it, or with something that is
not an `op://` reference, the script stops before building. If the 1Password
CLI is signed in to more than one account, also set `OP_ACCOUNT` to the one
that holds the entry; the script leaves that choice to `op`. The script sets
`BUSPILOT_UPLOAD_STORE_PASSWORD` itself from the reference (a value already
set is replaced); the table above is for builds without the script.
`tool/build_android_release.sh --check config/demo.json` runs all checks and
stops before building, without reading the password.

The script runs `flutter build appbundle --release` under `op run`, which
passes the password from 1Password to Gradle only, and fails (renaming the
bundle) unless it is signed with the upload key. The bundle to upload is
`dist/buspilot-rider-<version>.aab` (git-ignored); the script opens it in
Finder on macOS.
Check it with `bundletool validate --bundle=<aab>` (`brew install bundletool`).

**Upload.** `tool/play_upload.sh` sends the bundle from `dist/` to internal
testing through the Google Play Developer API. By default it saves a draft
release that testers don't get yet. Publish it with
`tool/play_upload.sh --publish-draft` (or in Play Console, Testing → Internal
testing); uploading the bundle again cannot, because its version code is then
used. Publishing replaces the release testers have now. With `--publish` the
upload goes to testers. While Google reviews earlier changes, on any track,
the script saves nothing and says so: any new change, even a draft, would
cancel that review. `--replace-review`, together with `--publish` or
`--publish-draft`, cancels it on purpose. `--notes-ja` is required, `--notes-en`
optional (at most 500 characters each). A bundle path can be given as the last
argument; by default the script takes the one in `dist/` for the version in
`pubspec.yaml`:

```bash
tool/build_android_release.sh config/demo.json
tool/play_upload.sh --notes-ja "画面の色（自動・ライト・ダーク）を選べるようになりました。" --notes-en "Choose the screen colours: Auto, Light or Dark."
# later, once the draft is checked:
tool/play_upload.sh --publish-draft
```

There is no key file. The script gets a short-lived token of the service
account `play-upload@buspilot-84a51.iam.gserviceaccount.com` through the
maintainer's own gcloud sign-in (impersonation), in a gcloud configuration
named `buspilot` so the default one is not touched:

- needs `gcloud`, `curl`, `jq` and `keytool` on PATH;
- once: `gcloud config configurations create buspilot --no-activate`, then
  `CLOUDSDK_ACTIVE_CONFIG_NAME=buspilot gcloud auth login`;
- in Google Cloud project `buspilot-84a51` the Google Play Android Developer
  API and the IAM Service Account Credentials API are enabled;
- the maintainer's Google account has "Service Account Token Creator" on
  that service account (and nothing else needs it); in Play Console the
  service account has, on each Buspilot app and nothing else, "View app
  information", "Edit and delete draft apps" and "Release apps to testing
  tracks". Without the last two, the final step (`edits:commit`) fails with
  HTTP 403 "The caller does not have permission".
- `BUSPILOT_PLAY_SERVICE_ACCOUNT` overrides the service account (default
  above).

The script checks the upload-key signature again, so the other app's bundle
cannot be sent to this app. Agents run it only when the maintainer asks for
that upload. The first upload of a new app has to be made by hand in Play
Console; both apps are past that.

**Certificates.**

- Upload key SHA-256 (signs what we send to Play):
  `78:91:A7:3B:0C:CE:60:BD:AD:51:0F:14:7C:C9:6E:3C:8A:57:D2:CB:F4:5D:1B:83:C1:87:18:5C:58:42:B7:1E`
- App signing key SHA-256 (Google's key; signs what riders install from Play):
  `FB:C2:6B:A8:CE:1B:8B:33:BB:58:54:4D:33:5B:5D:42:E3:5B:C1:E0:C5:D6:58:12:6B:40:FE:DC:C7:AC:FD:93`
  (Play Console, "App integrity" → "App signing"; also returned by the Play
  API's `generatedApks` for any version code).

App Links (`https://buspilot.org/.well-known/assetlinks.json`) must list the
app signing key, because that key signs what riders install
(buspilot-org/website#9). Listing the upload key SHA-256 in assetlinks.json
too lets bundles built with this script, installed for testing without Play,
verify App Links as well. Firebase does not need either key for FCM; add the
app signing key to the Firebase Android app only if a feature such as App
Check needs it.

## Release (iPhone)

Not in the App Store yet. The app runs on the iPhone and on the iPad, there on
the full screen and in every orientation. Once a version with iPad support is
in the App Store, Apple does not allow taking it back, and the store then wants
iPad pictures. The public beta card and alerts (see "Push") are not shown on
either.

- The texts of the permission questions are in `ios/Runner/Info.plist`
  (English) and `ios/Runner/ja.lproj/InfoPlist.strings` (Japanese);
  `test/ios_purpose_texts_test.dart` checks that both are complete.
- What the app sends is listed in `ios/Runner/PrivacyInfo.xcprivacy`. Keep it
  in step with the answers in the app stores.
- `ITSAppUsesNonExemptEncryption` is NO. This holds only while the app is not
  offered in France (see the comment in `Info.plist`).

Check that a release build works, without signing:

```bash
flutter build ipa --release --no-codesign --dart-define-from-file=config/demo.json
```

A build for TestFlight has to be signed when it is archived, not only when it
is exported; otherwise the entitlement for the links to buspilot.org is lost.

## Contributing

Every pull request gets at least one thorough self-review before merge; see the [Buspilot agent policy](https://github.com/buspilot-org/.github/blob/main/docs/agent-policy.md).

### File size

Keep Dart files in `lib/` to about 500 lines where it helps (generated files and `lib/src/l10n/` aside). It is a guide, not a limit. Large files tend to keep growing, because every feature adds to the file that is already there; `app_state.dart` went from about 500 to 1,281 lines in one week, until it was split into parts in `lib/src/state/` that screens use directly (`state.follows`, `state.news` and so on, #130). New app-wide work goes into such a part rather than into `AppState`. CI compares each pull request with its base branch (`tool/check_file_sizes.dart`, #131) and adds a warning, never a failure, when:

- a file over 500 lines grows;
- a file crosses 500 lines, or a new file is over 500.

A moved file is compared with its old path. Files over 500 lines that shrink or stay the same get no note.

Run it locally with `dart run tool/check_file_sizes.dart origin/main` (new files count once they are added with `git add`). To split a file, move a widget, a dialog or one concern (for example the API calls of one feature) into its own file next to it.

## License

[GNU Affero General Public License v3.0](LICENSE)

The brand colour tokens in `lib/src/ui/brand/` come from the `buspilot-org/brand` repository and are covered by this licence too. "Buspilot", バスパイロット and the Arrival logo are used as trademarks of the Buspilot service; this licence grants no right to use them. The name, logo, symbol, app icons and map markers (`assets/brand/`, `assets/markers/`, the launcher icons under `android/app/src/main/res/mipmap-*` and `ios/Runner/Assets.xcassets/AppIcon.appiconset/`) are all rights reserved; forks must replace them with their own. The M PLUS Rounded 1c font in `assets/fonts/` is licensed under the [SIL Open Font License 1.1](assets/fonts/OFL.txt).
