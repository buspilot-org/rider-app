#!/usr/bin/env bash
# Upload the release bundle to Google Play internal testing (README, "Upload").
#
#   tool/play_upload.sh --notes-ja "…" [--notes-en "…"] [--publish [--replace-review]] [bundle.aab]
#   tool/play_upload.sh --publish-draft [--replace-review]
#
# Without --publish the release is saved as a draft. Publish it later with
# --publish-draft (or in Play Console); uploading the same bundle again cannot,
# its version code is used. With --publish it goes out to internal testers.
# While Google reviews earlier changes, on any track, nothing is saved: a new
# change, even a draft, would cancel that review. --replace-review cancels it
# on purpose.
# The bundle defaults to dist/buspilot-rider-<version>.aab from
# tool/build_android_release.sh.
#
# No key file: the script asks Google for a short-lived token of the
# service account play-upload@buspilot-84a51.iam.gserviceaccount.com through
# your own gcloud sign-in (impersonation). Your account needs the role
# "Service Account Token Creator" on that service account, and the service
# account has release rights for the Buspilot apps in Play Console only.
# gcloud uses the configuration named in CLOUDSDK_ACTIVE_CONFIG_NAME
# (default here: "buspilot"), so your default gcloud setup is not touched.
set -euo pipefail

package="org.buspilot.rider"
app="rider"
# SHA-256 of the upload key certificate (public; README, "Release (Android)").
upload_sha256="78:91:A7:3B:0C:CE:60:BD:AD:51:0F:14:7C:C9:6E:3C:8A:57:D2:CB:F4:5D:1B:83:C1:87:18:5C:58:42:B7:1E"
service_account="${BUSPILOT_PLAY_SERVICE_ACCOUNT:-play-upload@buspilot-84a51.iam.gserviceaccount.com}"
export CLOUDSDK_ACTIVE_CONFIG_NAME="${CLOUDSDK_ACTIVE_CONFIG_NAME:-buspilot}"
track=internal
api="https://androidpublisher.googleapis.com/androidpublisher/v3/applications/$package"
upload_api="https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/$package"

usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//' >&2; exit "${1:-2}"; }

publish=false publish_draft=false replace_review=false upload_args=false notes_ja="" notes_en="" aab=""
while [ $# -gt 0 ]; do
  case "$1" in
    --publish) publish=true ;;
    --publish-draft) publish_draft=true ;;
    --replace-review) replace_review=true ;;
    --notes-ja) [ $# -ge 2 ] || usage; notes_ja="$2"; upload_args=true; shift ;;
    --notes-en) [ $# -ge 2 ] || usage; notes_en="$2"; upload_args=true; shift ;;
    -h|--help) usage 0 ;;
    -*) echo "Unknown option: $1" >&2; usage ;;
    *) [ -z "$aab" ] || { echo "Only one bundle path." >&2; usage; }; aab="$1"; upload_args=true ;;
  esac
  shift
done

# Any upload argument, even an empty one, means an upload was meant.
if $publish_draft && { $publish || $upload_args; }; then
  echo "--publish-draft takes no bundle, notes or --publish: it publishes the draft already in Play." >&2
  usage
fi

if $replace_review && ! $publish && ! $publish_draft; then
  echo "--replace-review needs --publish or --publish-draft: a draft is no reason to cancel a review." >&2
  usage
fi

# A relative bundle path is relative to where the script was started.
case "$aab" in ""|/*) ;; *) aab="$PWD/$aab" ;; esac
cd "$(dirname "$0")/.."
for tool in gcloud curl jq keytool; do
  command -v "$tool" >/dev/null || { echo "$tool is needed on PATH." >&2; exit 1; }
done

if ! $publish_draft; then
  version="$(awk '/^version:/ {print $2; exit}' pubspec.yaml)"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] || {
    echo "pubspec.yaml needs a version like 1.2.3+N (N is the version code), not \"$version\"." >&2; exit 1; }
  aab="${aab:-dist/buspilot-${app}-${version}.aab}"
  [ -f "$aab" ] || { echo "No bundle at $aab; run tool/build_android_release.sh first." >&2; exit 1; }

  [ -n "$notes_ja" ] || { echo "Release notes in Japanese are required (--notes-ja)." >&2; exit 1; }
  for notes in "$notes_ja" "$notes_en"; do
    # jq counts characters, also when the shell's locale is not UTF-8.
    [ "$(jq -rn --arg s "$notes" '$s | length')" -le 500 ] || { echo "Release notes are limited to 500 characters." >&2; exit 1; }
  done

  # The same check as the build script, so the other app's bundle (or a
  # debug-signed one) is never sent to this app.
  signer="$(keytool -printcert -jarfile "$aab" 2>/dev/null | awk '/SHA256:/ {print $2; exit}' || true)"
  if [ "$signer" != "$upload_sha256" ]; then
    echo "$aab is not signed with this app's upload key (signer SHA-256: ${signer:-none})." >&2
    exit 1
  fi
fi

call() { # method url [curl args…]; prints the response, fails with Google's message
  # The token goes to curl through a file descriptor, not the command line (ps).
  local method="$1" url="$2" out status
  shift 2
  out="$(curl -sS -X "$method" -H @<(printf 'Authorization: Bearer %s\n' "$token") \
    -w '\n%{http_code}' "$@" "$url")" || true
  status="${out##*$'\n'}"
  out="${out%$'\n'*}"
  if [ "${status:0:1}" != 2 ]; then
    echo "Google Play API: $method $url → HTTP $status" >&2
    jq -r '.error.message // .' <<<"$out" >&2 2>/dev/null || echo "$out" >&2
    return 1
  fi
  printf '%s' "$out"
}

commit_edit() {
  # Google's default cancels a review that is running, also for a draft.
  local behavior=ERROR_IF_IN_REVIEW
  if $replace_review; then behavior=CANCEL_IN_REVIEW_AND_SUBMIT; fi
  call POST "$api/edits/$edit:commit?changesInReviewBehavior=$behavior" -H "Content-Length: 0" >/dev/null || {
    $replace_review || echo "If Google is reviewing earlier changes, this was refused on purpose: wait for its decision. See Play Console → Publishing overview for what is saved." >&2
    return 1
  }
}

# A short-lived token of the service account, issued for your gcloud account.
token="$(gcloud auth print-access-token)" || { echo "gcloud is not signed in (README, \"Upload\")." >&2; exit 1; }
token="$(call POST \
  "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${service_account}:generateAccessToken" \
  -H "Content-Type: application/json" \
  -d '{"scope":["https://www.googleapis.com/auth/androidpublisher"],"lifetime":"1800s"}' \
  | jq -r '.accessToken // empty')" || true
[ -n "$token" ] || {
  echo "Could not get a token for $service_account (your account needs Service Account Token Creator on it)." >&2
  exit 1; }

edit="$(call POST "$api/edits" -H "Content-Type: application/json" -d '{}' | jq -r .id)"
# Drop the edit if anything below fails, so no half-done change is left open.
trap 'call DELETE "$api/edits/$edit" >/dev/null 2>&1 || true' EXIT

if $publish_draft; then
  current="$(call GET "$api/edits/$edit/tracks/$track")"
  draft="$(jq -c '[.releases[]? | select(.status == "draft")]' <<<"$current")"
  case "$(jq length <<<"$draft")" in
    1) ;;
    0) echo "There is no draft on $track testing to publish." >&2; exit 1 ;;
    *) echo "There is more than one draft on $track testing; publish the right one in Play Console." >&2; exit 1 ;;
  esac
  name="$(jq -r '.[0].name // ""' <<<"$draft")"
  codes="$(jq -r '(.[0].versionCodes // []) | join(", ")' <<<"$draft")"
  # The draft becomes the one completed release on the track; it replaces the
  # release testers have now. Name, bundles and notes stay as they were saved.
  release="$(jq -n --arg track "$track" --argjson draft "$draft" \
    '{track: $track, releases: [$draft[0] | .status = "completed"]}')"
  call PUT "$api/edits/$edit/tracks/$track" -H "Content-Type: application/json" -d "$release" >/dev/null
  commit_edit
  trap - EXIT
  echo "Sent the draft ${name:-without a name} (version code $codes) for $track testing. Google may review it before testers get it (Play Console → Publishing overview)."
  exit 0
fi

echo "Uploading $aab ($version) to $package …"
version_code="$(call POST "$upload_api/edits/$edit/bundles?uploadType=media" \
  -H "Content-Type: application/octet-stream" --data-binary "@$aab" | jq -r .versionCode)"
[ "$version_code" = "${version##*+}" ] || {
  echo "Play reads version code $version_code, pubspec.yaml says ${version##*+}." >&2; exit 1; }

status=draft
$publish && status=completed
release="$(jq -n --arg track "$track" --arg code "$version_code" --arg name "$version" --arg status "$status" \
  --arg ja "$notes_ja" --arg en "$notes_en" '
  {track: $track, releases: [{
    name: $name, versionCodes: [$code], status: $status,
    releaseNotes: ([{language: "ja-JP", text: $ja}] + (if $en == "" then [] else [{language: "en-US", text: $en}] end))
  }]}')"
call PUT "$api/edits/$edit/tracks/$track" -H "Content-Type: application/json" -d "$release" >/dev/null
commit_edit
trap - EXIT

if $publish; then
  echo "Sent $version (version code $version_code) for $track testing. Google may review it before testers get it (Play Console → Publishing overview)."
else
  echo "Saved $version (version code $version_code) as a draft on $track testing."
  echo "Publish it with tool/play_upload.sh --publish-draft, or in Play Console (Testing → Internal testing)."
fi
