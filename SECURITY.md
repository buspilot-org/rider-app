# Security policy

## Reporting a vulnerability

Please report security problems privately, through GitHub's private
vulnerability reporting: open the **Security** tab of this repository and
choose **Report a vulnerability**. Do not open a public issue for a security
problem.

Please include what you found, how to reproduce it, and which app version
(from Play, or the commit you built) and which phone and OS version you
tested.

## What we treat as a vulnerability

The security contract of this repository is its threat model,
[`threat-model.md`](threat-model.md) (with the machine-readable
[`threat-model.yaml`](threat-model.yaml) and
[`threat-model.json`](threat-model.json)). It says which inputs and
adversaries the app treats as untrusted, which properties it promises
(§1.11), which it does not (§1.12), and what the people who build and
release it must do (§1.13).

- A report that breaks a property in §1.11 is a vulnerability. The most
  important ones: the phone's position never leaves the phone (which
  prefecture's timetables it downloads can be seen by the server); the app asks
  for no name, email address or phone number; the app acts only on links to
  its own host with the known paths; opening an invite link never joins an
  operator without the rider's tap; no link can sign the app into another
  account; the access token is sent only in a request header; push is used
  only after the rider agreed; operator images load only from the
  deployment's own host; on Android the app's data is left out of backups
  and of transfers to a new phone, and so are, on every phone, timetables we
  may show but not hand out; "Delete my data" deletes the device on
  the server, signs the phone out and clears the app's store, the area
  files and the map tile cache.
- A report about a limit listed in §1.12 (for example, what the map hosts
  learn, or the app's data on an unlocked phone or in an iOS backup) is a
  known limit, and we close it citing the model.
- Who may read or change which data is decided by the server. Report
  problems with the server, the Engine or push sending privately in
  buspilot-org/server (its **Security** tab), and problems with Office, the
  crew app or the website privately in their own repositories.

## Supported versions

The supported app is the latest Android release on Google Play, built from
`main`. iOS builds are for development until there is an App Store release.
There are no release branches; fixes go to `main` and into the next
release.
