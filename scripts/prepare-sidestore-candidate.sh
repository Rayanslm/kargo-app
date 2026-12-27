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
for required in "$app/Kargo" "$widget/KargoWidget" "$share/KargoShareExtension" App/Kargo.entitlements Widget/KargoWidget.entitlements ShareExtension/KargoShareExtension.entitlements; do
  test -f "$required" || { echo "Élément manquant : $required" >&2; exit 1; }
done

tmp=$(mktemp -d "${TMPDIR:-/tmp}/kargo-entitlements.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
# Signer toutes les extensions imbriquées avant l'application, sans --deep.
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
