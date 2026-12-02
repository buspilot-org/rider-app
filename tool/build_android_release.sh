#!/usr/bin/env bash
# Build the signed Android App Bundle for Google Play (README, "Release").
#
#   tool/build_android_release.sh [--check] [config/demo.json]
#
# --check runs every check below and stops before building: nothing is
# resolved from the password manager, built or signed, and dist/ is not touched.
#
# The keystore path comes from android/key.properties (git-ignored). The
# password stays in the password manager. The script names no vault, item or
# account: set BUSPILOT_RIDER_UPLOAD_PASSWORD_REF to the password's 1Password
# secret reference (op://<vault>/<item>/<field>), e.g. once in your shell
# profile. `op run` (1Password CLI) resolves it into the Gradle process only,
# so the password is never written to disk or printed. If the CLI knows more
# than one account, set OP_ACCOUNT as well; `op` reads it, the script doesn't
# pick one. The script fails unless the bundle is signed with the upload key.
set -euo pipefail

# SHA-256 of the upload key certificate (public; README, "Certificates").
upload_sha256="78:91:A7:3B:0C:CE:60:BD:AD:51:0F:14:7C:C9:6E:3C:8A:57:D2:CB:F4:5D:1B:83:C1:87:18:5C:58:42:B7:1E"

usage="Usage: tool/build_android_release.sh [--check] [config/demo.json]"
check_only=false
config=""
for arg in "$@"; do
  case "$arg" in
    --check) check_only=true ;;
    -*) echo "$usage" >&2; exit 1 ;;
    *) [ -z "$config" ] || { echo "$usage" >&2; exit 1; }; config="$arg" ;;
  esac
done

# Only a reference is accepted, never the password itself; the value is not
# printed in either case.
case "${BUSPILOT_RIDER_UPLOAD_PASSWORD_REF:-}" in
  op://?*/?*/?*) ;;
  "")
    echo "Set BUSPILOT_RIDER_UPLOAD_PASSWORD_REF to the upload key password's 1Password secret reference, op://<vault>/<item>/<field> (README, \"Release (Android)\")." >&2
    exit 1 ;;
  *)
    echo "BUSPILOT_RIDER_UPLOAD_PASSWORD_REF is not a secret reference (op://<vault>/<item>/<field>). Put the reference there, not the password." >&2
    exit 1 ;;
esac

config="${config:-config/demo.json}"
[ -f "$config" ] || { echo "Missing $config (git-ignored; see README)." >&2; exit 1; }
config="$(cd "$(dirname "$config")" && pwd)/$(basename "$config")"
cd "$(dirname "$0")/.."

[ -f android/key.properties ] || [ -n "${BUSPILOT_UPLOAD_STORE_FILE:-}" ] || {
  echo "Missing android/key.properties (see README, \"Release\")." >&2; exit 1; }
command -v op >/dev/null || { echo "The 1Password CLI (op) is needed." >&2; exit 1; }
command -v keytool >/dev/null || { echo "keytool (a JDK) is needed on PATH." >&2; exit 1; }

# A clear name per app and version, so the other app's bundle can't be
# picked by mistake when uploading (both apps build app-release.aab).
version="$(awk '/^version:/ {print $2; exit}' pubspec.yaml)"
[ -n "$version" ] || { echo "No version: line in pubspec.yaml." >&2; exit 1; }
named="dist/buspilot-rider-${version}.aab"

if $check_only; then
  echo "Checks passed (version $version, config $config). Not building (--check)."
  exit 0
fi

mkdir -p dist
rm -f "$named"  # never leave an older bundle under this name if the build fails

# android/app/build.gradle.kts reads the store password from this variable;
# `op run` replaces the reference with the password for its child only.
# Any BUSPILOT_UPLOAD_STORE_PASSWORD already set is replaced on purpose. The
# reference variable is dropped so the build gets the password only once.
export BUSPILOT_UPLOAD_STORE_PASSWORD="$BUSPILOT_RIDER_UPLOAD_PASSWORD_REF"
unset BUSPILOT_RIDER_UPLOAD_PASSWORD_REF

op run -- flutter build appbundle --release --dart-define-from-file="$config"

aab=build/app/outputs/bundle/release/app-release.aab
signer="$(keytool -printcert -jarfile "$aab" | awk '/SHA256:/ {print $2; exit}')"
if [ "$signer" != "$upload_sha256" ]; then
  mv "$aab" "$aab.not-upload-signed"
  echo "The bundle is NOT signed with the upload key (signer SHA-256: ${signer:-none})." >&2
  echo "Moved it to $aab.not-upload-signed; do not upload it." >&2
  exit 1
fi
cp "$aab" "$named"
echo
echo "Bundle: $named (version $version), signed with the upload key."
if command -v open >/dev/null && [ "$(uname)" = Darwin ]; then open -R "$named" || true; fi
