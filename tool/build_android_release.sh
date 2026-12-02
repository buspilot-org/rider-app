#!/usr/bin/env bash
# Build the signed Android App Bundle for Google Play (README, "Release").
#
#   tool/build_android_release.sh [config/demo.json]
#
# The keystore path comes from android/key.properties (git-ignored). The
# password stays in the password manager: `op run` (1Password CLI) resolves
# the secret reference in BUSPILOT_RIDER_UPLOAD_PASSWORD_REF into the Gradle process only, so it is never
# written to disk or printed. Set BUSPILOT_RIDER_UPLOAD_PASSWORD_REF once in your shell
# (e.g. ~/.zshrc) to the item's reference, op://<vault>/<item>/password.
# The script fails unless the bundle is signed with the upload key.
set -euo pipefail

# SHA-256 of the upload key certificate (public; README, "Certificates").
upload_sha256="78:91:A7:3B:0C:CE:60:BD:AD:51:0F:14:7C:C9:6E:3C:8A:57:D2:CB:F4:5D:1B:83:C1:87:18:5C:58:42:B7:1E"

config="${1:-config/demo.json}"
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
mkdir -p dist
rm -f "$named"  # never leave an older bundle under this name if the build fails

[ -n "${BUSPILOT_RIDER_UPLOAD_PASSWORD_REF:-}" ] || {
  echo "Set BUSPILOT_RIDER_UPLOAD_PASSWORD_REF to the upload key's secret reference (op://<vault>/<item>/password); README, \"Release\"." >&2
  exit 1; }
export BUSPILOT_UPLOAD_STORE_PASSWORD="$BUSPILOT_RIDER_UPLOAD_PASSWORD_REF"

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
