#!/bin/bash
# Transporter les entitlements dans la candidate ; ceci n'est pas une signature Apple.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 Payload/Kargo.app" >&2
  exit 2
fi
app="$1"
widget="$app/PlugIns/KargoWidget.appex"
share="$app/PlugIns/KargoShareExtension.appex"
watch="$app/Watch/KargoWatch.app"
for required in "$app/Kargo" "$widget/KargoWidget" "$share/KargoShareExtension" App/Kargo.entitlements Widget/KargoWidget.entitlements ShareExtension/KargoShareExtension.entitlements; do
  test -f "$required" || { echo "Élément manquant : $required" >&2; exit 1; }
done

if [ "${KARGO_REQUIRE_WATCH:-0}" = "1" ]; then
  test -d "$watch" || { echo "Application Apple Watch absente : $watch" >&2; exit 1; }
  test -x "$watch/KargoWatch" || { echo "Exécutable Apple Watch absent." >&2; exit 1; }
  test -f "$watch/Info.plist" || { echo "Info.plist Apple Watch absent." >&2; exit 1; }
  if [ "${KARGO_WATCH_STANDARD:-0}" = "1" ]; then
    # Kargo 3.2 conserve les identifiants de project.yml.
    watch_bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$watch/Info.plist")
    watch_companion=$(/usr/libexec/PlistBuddy -c 'Print WKCompanionAppBundleIdentifier' "$watch/Info.plist")
    [ "$watch_bundle" = "com.rayanslm.kargo.watchkitapp" ] || { echo "Bundle ID Watch incorrect : $watch_bundle" >&2; exit 1; }
    [ "$watch_companion" = "com.rayanslm.kargo" ] || { echo "Bundle compagnon Watch incorrect : $watch_companion" >&2; exit 1; }
  else
    # Compatibilité des branches historiques qui utilisent le préfixe de provisioning.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.rayanslm.kargo.D9U8KQLD9B.watchkitapp" "$watch/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :WKCompanionAppBundleIdentifier com.rayanslm.kargo.D9U8KQLD9B" "$watch/Info.plist"
    watch_bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$watch/Info.plist")
    watch_companion=$(/usr/libexec/PlistBuddy -c 'Print WKCompanionAppBundleIdentifier' "$watch/Info.plist")
    [ "$watch_bundle" = "com.rayanslm.kargo.D9U8KQLD9B.watchkitapp" ] || { echo "Bundle ID Watch incorrect : $watch_bundle" >&2; exit 1; }
    [ "$watch_companion" = "com.rayanslm.kargo.D9U8KQLD9B" ] || { echo "Bundle compagnon Watch incorrect : $watch_companion" >&2; exit 1; }
  fi
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/kargo-entitlements.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
# Signer les composants imbriqués avant l’application, sans --deep.
if [ "${KARGO_REQUIRE_WATCH:-0}" = "1" ]; then
  codesign --force --sign - --timestamp=none "$watch"
  codesign --verify --strict --verbose=2 "$watch"
fi
codesign --force --sign - --timestamp=none --entitlements ShareExtension/KargoShareExtension.entitlements "$share"
codesign --force --sign - --timestamp=none --entitlements Widget/KargoWidget.entitlements "$widget"
codesign --force --sign - --timestamp=none --entitlements App/Kargo.entitlements "$app"
codesign --verify --strict --verbose=2 "$share"
codesign --verify --strict --verbose=2 "$widget"
codesign --verify --strict --verbose=2 "$app"
codesign --display --entitlements :- "$share" > "$tmp/share.plist" 2> "$tmp/share.log"
codesign --display --entitlements :- "$widget" > "$tmp/widget.plist" 2> "$tmp/widget.log"
codesign --display --entitlements :- "$app" > "$tmp/app.plist" 2> "$tmp/app.log"
"${KARGO_PYTHON:-python3}" - "$tmp/app.plist" "$tmp/widget.plist" "$tmp/share.plist" <<'PY'
import plistlib
import sys

key = 'com.apple.security.application-groups'
expected = ['group.com.rayanslm.kargo']
for label, path in zip(('app', 'widget', 'share extension'), sys.argv[1:]):
    with open(path, 'rb') as f:
        rights = plistlib.load(f)
    if rights.get(key) != expected:
        raise SystemExit(f'Entitlements {label} incorrects : {rights.get(key)!r}')
    print(f'Entitlements ad hoc {label} : {expected[0]}')
print('Candidate contrôlée avant SideStore : la signature ad hoc ne prouve pas les droits Apple ni le partage sur iPhone.')
PY
