# Threat model: lessons from the rider app run

Date: 2026-12-16. The first draft of [`threat-model.md`](../threat-model.md)
(with `threat-model.yaml` and `threat-model.json`) was produced with the
Alpha-Omega `threat-model` plugin, version 1.2.1 at commit `192fd60`
(https://github.com/alpha-omega-security/threat-model, MIT), in draft-first
mode: the agent wrote version 1 from the repository and collected three
waves of questions for the maintainer in §1.18. This is the third Buspilot
model (buspilot-org/internal#29; this repository's issue is
buspilot-org/rider-app#65), after the server's and Office's, which it cites
as siblings. The maintainer answered all three waves on 2026-12-16, every
question as proposed; the model is *accepted*, with the 69 **inferred** and
**assumption** tags of the draft promoted to *(maintainer, 2026-12)*.

## Time spent

| Phase | Agent wall time | Notes |
|---|---|---|
| Read the issue, the Geolonia skill and question bank, the plugin's references, the server's and Office's accepted models and Office's notes | about 20 min | The skills were not installed with `/plugin`; the pinned checkout was read directly and its harness run from a virtual environment. |
| Recon and surface pass | about 25 min | About 17,000 lines of Dart outside the generated translations. Read directly: the README, `config.dart`, `main.dart`, the link parsers, the push service and message parser, device registration, the local store, "Delete my data", the live API client, the area downloads and cache, the position source, the branding check, the captcha web view, the Android and iOS manifests, the signing config, the release script's checks and the check workflow. GitHub settings were read with `gh api` (no branch protection or ruleset on `main`; private vulnerability reporting, secret scanning, push protection and Dependabot security updates on). |
| Draft | about 30 min | Most claims are **documented**: the README and the source files' doc comments already state the contract, often with the reason. |
| Backtest, sidecar, JSON export, validator | about 15 min | Synthesized only (18 cases). A new sidecar generator was written for this model (the server's and Office's were not kept in a repository). One validator round failed on one rule (below). |
| Fresh-subagent review, fixes | about 25 min | A read-only subagent on the same model (no network writes) checked every quote, the backtest figures, the cited server IDs and the code. It found two blocking problems and about 25 smaller ones, all applied before the waves were sent (see below). |
| Apply the waves, `SECURITY.md`, second review | about 30 min | Tags promoted with a script; the disclaimers' "Basis" cells changed from "open question" or "absence of a statement" to "stated by the maintainer"; §1.18 retired; backtest cases in the changed areas routed again; two issues filed (Q5). |

## Question-bank sections used

- The plugin's required wave-1 questions: scope and intended use (Q1, Q2),
  configuration support (Q2), the side-effects inventory (Q3). The
  coexistence question does not apply: there was no `SECURITY.md` and no
  earlier threat-model text.
- Geolonia **A** (hosted service), read from the client's side: Q40 roles
  (→ Q1), Q52 settings outside the repository (→ Q14), Q53 platform logs
  (→ Q12).
- Geolonia **C** (multi-tenant service), as a client of one: Q60 the tenant
  boundary's enforcement point is the server (→ Q1); Q69 the app
  developer's duties become the app's own claims (escaping, tokens only in
  headers).
- Geolonia **D** (published artefacts), turned around: the app *reads* the
  server's area files, so Q71 and Q80 (what a published file can do to its
  reader, and size limits) became Q8.
- Geolonia **E** (GitHub Actions): Q94 the fork pull request in the check
  job (§1.10, no question needed: the workflow header states it); Q96 one
  person can release (→ Q14).
- Geolonia **G** (meta): Q110 binding, Q111 policy and Q112 the reporting
  channel (→ Q4).

## What the question bank was missing

Written as generic questions with a proposed answer, in the bank's style,
for the next mobile client:

- *Links and QR codes as an input surface.* "We believe the app acts only on
  links to its verified host with known paths, that a link which would
  change membership needs the user's tap, and that the auth client is told
  not to read sessions from links. Confirm each, and name any link that
  acts without a tap." This was the largest new area (`P-LINKS-STRICT`,
  `P-INVITE-NEEDS-CONFIRM`, `P-NO-SESSION-FROM-LINKS`, `D-PUBLIC-LINK-ADDS`,
  → Q6).
- *The install referrer.* "We believe a store link's referrer is attacker
  text like any link, read once on the first start and parsed with the same
  rules. Confirm." (§1.7; documented, no question needed.)
- *Data at rest on a phone and the platform's backups.* "We believe the
  session and cache are kept unencrypted in app storage and that the
  platform's default backup applies unless the app opts out; whoever holds
  the unlocked phone or its backup is out of scope. Confirm, and say
  whether backups are a stated limit." (→ Q5)
- *Push identifiers and opt-in.* "We believe the app registers with the
  push service only after the user agreed, and that the push identifier and
  message text pass through the platform. Confirm the opt-in and the
  limit." (→ Q9)
- *What third-party hosts learn from a client.* "We believe each host the
  app contacts learns the phone's address and what it asks for (map area,
  IDs in URLs); list each host and confirm the limit." (→ Q11, Q12; the
  `x-outbound-requests` dimension from the toolkit pilot fitted as-is.)
- *Release signing held by one person.* "We believe releases are built and
  uploaded from the maintainer's machine with an upload key outside the
  repository, and the store re-signs them. Confirm, and name any second
  person or CI that can release." (→ Q14)

## What did not fit

- As for Office, the plugin's library dimensions (recursive topology,
  serialization, reference lifecycle, concurrency) are mostly N/A for a
  client whose every decision is the server's; three project-specific
  dimensions (`x-rider-location`, `x-link-handling`,
  `x-outbound-requests`) carry the real contract.
- The plugin's roles have no word for the *link author*, who holds no
  credential and reaches the app only by being opened; it became its own
  §1.10 row and §1.2 role.
- Most N/A matrix rows are tagged **inferred** and point at Q1 or Q14 (one
  answer ratifies them all), because nothing in the repository says
  "not applicable" in words. This inflates the inferred count without
  adding questions.

## Validator and exporter notes (at commit `192fd60`)

- `SC.non-finding-discharge-scope` failed once: a known non-finding listed
  `identity` but its discharging disclaimer did not name `identity` in its
  boundary. The sidecar generator takes a disclaimer's components from the
  backticked family names in its "Conditions / boundary" cell, so naming
  the family there fixed it.
- `export_json.py` again left the `trust_boundaries` without text and
  marked them inferred, and took the first paragraph of §1.2 as
  `description`; `complete_json.py` fills both after each export.
- The length warning (about 13,000 words against 800–7,000) remains, as in
  the other Buspilot models; the input table and the matrix are most of it.
- The scripts that regenerate the companions (`gen_sidecar.py`,
  `complete_json.py`, `regen.sh`) were kept outside the repository, as for
  the server and Office.

## Fresh-subagent review (before the waves)

Blocking, both fixed:

- `P-INVITE-NEEDS-CONFIRM` was wider than the code: a QR code scanned with
  the join screen's own scan button is redeemed at once. The property now
  covers opened links and scans from home only, and Q6 asks about the
  join-screen scan.
- The alert settings screen of a followed stop shows a mini map centred on
  that stop at zoom 15.5, so the tile host gets the tiles around the
  followed stop with the phone's address. The draft's `D-MAP-REQUESTS` said
  only "where riders look". It now names the followed stop, and Q11 asks
  whether the tier should be security-critical.

Should-fix, all applied: MapLibre's tile cache (kept, not cleared by
"Delete my data"); ML Kit inside the QR scanner and the feedback mail in the
outbound list; the session storage and the push installation ID retagged
**inferred** (the cited sources did not say it); two backtest closes
(the push ID, an absolute area URL) made escalated, so 5 of 12 closing
routes close and 7 escalate; three matrix rows that routed to a property not
holding their claim made N/A; several **documented** tags that cited a
code identifier instead of a statement retagged; the follows added to the
§1.8 Supabase row; a first start from a public link creates the account
without a screen; the port check applies to public links only; Android
shows background notifications itself. Nits: line numbers, a quote with an
ellipsis, IDs in URLs (route refs, `operators=`), the `_ref` RPCs, and
compound question leads rephrased to one question each.

The lesson for the bank: **ask the reviewer to follow the core privacy
promise through every screen**, not only through the requests the code
names. The followed-stop map was in a screen file the surface pass did not
read, because it makes no request of its own; the map library does.

## The waves (answered 2026-12-16)

The maintainer answered "all as proposed", with two additions: file the two
backup and tile-cache issues (Q5), and no issue for the followed stop's
mini map (Q11). Each answer, with the Geolonia bank number it came from:

- **Q1** (plugin scope question; Geolonia Q40, Q60): the app is a client;
  access decisions are the server's. The N/A matrix rows and the "not
  checked" status for an unknown RPC result are as written.
- **Q2** (plugin configuration question): the Android app from Play, built
  from `main` with the release script, is the one supported deployment; iOS
  builds, a secret key, a map style override and debug builds are
  unsupported for riders; a build without `ENGINE_URL` is supported.
- **Q3** (plugin side-effects question): the outbound list in §1.5 is
  complete, including Turnstile in the captcha and ML Kit in the QR scanner.
- **Q4** (Geolonia Q111, Q112): policy `strict`; reports through private
  vulnerability reporting; `SECURITY.md` added.
- **Q5**: whoever holds the unlocked phone, its app data or its backup is
  out of scope; `D-DEVICE-DATA` is a stated, security-critical limit. Filed
  as improvements: buspilot-org/rider-app#161 (keep the session and caches
  out of Android backups, and fix the `FileAreaCache` comment) and #162
  ("Delete my data" also clears the map tile cache).
- **Q6**: a public link, QR code or Play referrer adds public routes without
  asking, by design (`D-PUBLIC-LINK-ADDS`, correctness-only); the join
  screen's own scan button joins at once, by design.
- **Q7**: operator text as plain text is correctness-only (`P-TEXT-PLAIN`);
  the branding host check stays security-critical.
- **Q8** (Geolonia Q71, Q80): the Engine is trusted for content, with no
  size limit beyond timeouts (`D-ENGINE-CONTENT`, correctness-only).
- **Q9**: the Firebase Installation ID and the push text through the
  platforms are a stated limit (`D-PUSH-VIA-PLATFORMS`).
- **Q10**: no certificate pinning, stated (`D-NO-PINNING`, security-critical).
- **Q11**: what the map hosts learn, including the tiles around a followed
  stop, is a stated, correctness-only limit (`D-MAP-REQUESTS`); no issue.
- **Q12** (Geolonia Q53): IDs and public codes in URLs are acceptable
  (`D-IDS-IN-URLS`, correctness-only).
- **Q13**: the app never logs a token, code, link or position; error
  messages in release builds' system log are accepted (`D-SYSTEM-LOG`).
- **Q14** (Geolonia Q52, Q96): the release path is a stated,
  security-critical limit (`D-RELEASE-BY-ONE`).

After the answers, the backtest cases in the changed areas (4, 5, 9–13, 16)
were routed again: same dispositions, and the seven that escalated in the
draft now close on **maintainer** claims.

## Second review (after the waves)

A fresh read-only subagent checked the applied waves: every promoted tag
against its question's proposed answer, the header figures against the
backtest table, `SECURITY.md` against the model and the code, these notes,
the public-repository text rules and the validator. Nothing blocking. Fixed:
one property still called "never in a log" the code's behaviour rather than
the rule (Q13); `SECURITY.md` said "Delete my data" clears all of the app's
data (it does not clear the tile cache, #162) and pointed server reports to
another repository without saying "privately"; `D-DEVICE-DATA` now names the
area files and the `areas-nearby` family and cites the `LocalStore` header;
the §1.18 note no longer carries a tag of its own, so the confidence count
is the 69 promoted claims; the status names the PR. The JSON's confidence
has only documented and inferred, because the plugin's schema folds
**maintainer** into **documented** (§1.19).

## Candidate issues (kept out of the model)

The model describes the app as it is at `0c7bec1`. These came up while
writing it and are for the maintainer to file or drop. Filed on
2026-12-16: items 1 and 11 as buspilot-org/rider-app#161, item 8 as #162.
Item 7 was dropped with the answer to Q11. The others are not filed.

1. **Exclude the session and cache from Android backups**: the app sets no
   `android:allowBackup`, `dataExtractionRules` or `fullBackupContent`, so
   Android's auto backup may copy the shared preferences (session, follows)
   and the support directory to the rider's backup and restore them on
   another phone. The comment on `FileAreaCache` says the area files are
   "not backed up as user data", which Android's default does not
   guarantee for the support directory. (Q5)
2. **Refuse a secret key at build time or start**: nothing refuses a
   service-role or secret key in `SUPABASE_PUBLISHABLE_KEY`; Office's setup
   QR does such a check. (§1.14, backtest case 14)
3. **Resolve area file URLs only on the Engine's host**: `HttpAreaSource`
   resolves a catalogue entry's `url` against the Engine address, so an
   absolute URL would be fetched from another host; checking the host would
   make `P-AREA-REQUESTS-ANONYMOUS` independent of the catalogue. (Q8)
4. **Size limits for area files and stream lines**: a cap on the bytes
   read per area file and per stream line would bound memory on old phones.
   (Q8)
5. **Release logs**: route `debugPrint` through a function that prints
   nothing in release builds, or only fixed texts. (Q13)
6. **Branch protection for `main`**: a rule that requires a pull request
   and the check would match the review policy; today the check is not
   required. (Q14)
7. **The followed stop's mini map** (Q11): the alert settings screen
   centres a map on the followed stop at zoom 15.5, which tells the tile
   host the area around it with the phone's address. A coarser zoom, a
   static image from the own host, or no map there would keep it.
8. **Clear MapLibre's tile cache in "Delete my data"** and consider
   excluding it from backups (Q5).
9. **A cached catalog of the wrong shape**: `readCache` catches only
   `FormatException`; JSON of the wrong shape throws a `TypeError` during
   start. Catch it and read again.
10. **Invite links with a port, user info or a query**: `inviteCodeFrom`
    accepts `https://buspilot.org:8443/join#code=…`; the public link parser
    refuses such links. Harmless today (the code goes to the server only),
    but the two parsers could match.
11. **The `FileAreaCache` comment** says the files are "not backed up as
    user data"; fix the comment or the backup rules (with item 1).
12. **Privacy text and "Stops near you"**: when #146 lands (last known
   position, lower accuracy), check that the README, the manifest comment
   and the privacy text still say what the code does.
