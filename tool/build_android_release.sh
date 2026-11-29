#!/usr/bin/env bash
# Build the signed Android App Bundle for Google Play (README, "Release").
#
#   tool/build_android_release.sh [config/demo.json]
#
# The keystore path comes from android/key.properties (git-ignored). The
# password stays in 1Password: `op run` resolves the secret reference below
# into the Gradle process only, so it is never written to disk or printed.
# Override the reference with BUSPILOT_UPLOAD_STORE_PASSWORD if the item lives
# elsewhere.
set -euo pipefail

config="${1:-config/demo.json}"
cd "$(dirname "$0")/.."

[ -f "$config" ] || { echo "Missing $config (git-ignored; see README)." >&2; exit 1; }
[ -f android/key.properties ] || [ -n "${BUSPILOT_UPLOAD_STORE_FILE:-}" ] || {
  echo "Missing android/key.properties (see README, \"Release\")." >&2; exit 1; }
command -v op >/dev/null || { echo "The 1Password CLI (op) is needed." >&2; exit 1; }

export BUSPILOT_UPLOAD_STORE_PASSWORD="${BUSPILOT_UPLOAD_STORE_PASSWORD:-op://Private/Buspilot rider upload key/password}"

op run -- flutter build appbundle --release --dart-define-from-file="$config"

aab=build/app/outputs/bundle/release/app-release.aab
echo
echo "Bundle: $aab ($(grep -E '^version:' pubspec.yaml))"
keytool -printcert -jarfile "$aab" | grep -E 'Owner|SHA256:'
