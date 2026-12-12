#!/usr/bin/env bash
# Signs and notarizes the exported Shardhold.app when Developer ID secrets are present.
# Unsigned builds skip this script entirely. Do not print secret values.
set -euo pipefail

: "${MACOS_CERT_P12_BASE64:?}"
: "${MACOS_CERT_PASSWORD:?}"
: "${APPLE_API_KEY_P8_BASE64:?}"
: "${APPLE_API_KEY_ID:?}"
: "${APPLE_API_ISSUER_ID:?}"
: "${APPLE_TEAM_ID:?}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/macos/Shardhold.app}"
ENT="$ROOT/export/macos/entitlements.plist"
IDENTITY="Developer ID Application: DONALD HAROLD RELYEA (UK5QRDZ5KQ)"

WORK="$(mktemp -d)"
KEYCHAIN=""
cleanup() {
    if [ -n "$KEYCHAIN" ]; then
        security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

base64 --decode >"$WORK/cert.p12" <<<"$MACOS_CERT_P12_BASE64"
base64 --decode >"$WORK/AuthKey.p8" <<<"$APPLE_API_KEY_P8_BASE64"
chmod 600 "$WORK/cert.p12" "$WORK/AuthKey.p8"

KEYCHAIN="$WORK/shardhold.keychain-db"
KEYCHAIN_PASS="$(openssl rand -base64 24)"
security create-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"

set +e
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$MACOS_CERT_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >"$WORK/import.out" 2>"$WORK/import.err"
import_status=$?
set -e
if [ "$import_status" -ne 0 ]; then
    if grep -q "MAC verification failed" "$WORK/import.err"; then
        echo "PKCS12 import failed: MAC verification failed (wrong password?). Re-enter MACOS_CERT_P12_BASE64 and MACOS_CERT_PASSWORD." >&2
        exit 1
    fi
    echo "PKCS12 import failed." >&2
    cat "$WORK/import.err" >&2
    exit 1
fi

security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASS" "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')

if ! security find-identity -v -p codesigning "$KEYCHAIN" | grep -F "$IDENTITY" >/dev/null; then
    echo "The imported certificate does not contain: $IDENTITY" >&2
    exit 1
fi
echo "Signing with: $IDENTITY"

if [ ! -d "$APP" ]; then
    echo "Missing app: $APP" >&2
    exit 1
fi
if [ ! -f "$ENT" ]; then
    echo "Missing entitlements: $ENT" >&2
    exit 1
fi

# Nested Mach-O first (dylibs and framework binaries), deepest path first.
# The bundle itself is signed last so its seal covers those signatures.
nested=()
while IFS= read -r -d '' bin; do
    if file -b "$bin" | grep -q "Mach-O"; then
        nested+=("$bin")
    fi
done < <(find "$APP" -type f -print0)
if [ "${#nested[@]}" -gt 0 ]; then
    # Longest path first, so a binary inside a framework is signed before nothing else depends on order among files.
    printf '%s\n' "${nested[@]}" | awk '{ print length, $0 }' | sort -nr | cut -d' ' -f2- | while IFS= read -r bin; do
        echo "Signing nested: $bin"
        codesign --force --options runtime --timestamp --sign "$IDENTITY" "$bin"
    done
fi
while IFS= read -r -d '' framework; do
    echo "Signing framework: $framework"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$framework"
done < <(find "$APP" -type d -name '*.framework' -print0)

echo "Signing app: $APP"
codesign --force --options runtime --timestamp --entitlements "$ENT" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

SUBMIT="$WORK/Shardhold-notarize.zip"
ditto -c -k --keepParent "$APP" "$SUBMIT"
xcrun notarytool submit "$SUBMIT" \
    --key "$WORK/AuthKey.p8" \
    --key-id "$APPLE_API_KEY_ID" \
    --issuer "$APPLE_API_ISSUER_ID" \
    --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "spctl assessment:"
spctl --assess --verbose=4 --type execute "$APP"

echo "Signed, notarized, and stapled."
