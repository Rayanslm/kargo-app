#!/usr/bin/env python3
"""Ensure the embedded Share Extension has valid placeholder metadata."""
import plistlib
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("Usage: repair-extension-plist.py PATH/TO/Kargo.app")

app = Path(sys.argv[1])
source = Path("ShareExtension/Info.plist")
extension = app / "PlugIns/KargoShareExtension.appex"
target = extension / "Info.plist"
if not target.is_file() or not source.is_file():
    raise SystemExit(f"Info.plist manquant : {target} ou {source}")

with source.open("rb") as f:
    source_info = plistlib.load(f)
with target.open("rb") as f:
    built_info = plistlib.load(f)

expected = source_info.get("NSExtension")
if not isinstance(expected, dict) or not expected.get("NSExtensionPointIdentifier"):
    raise SystemExit("ShareExtension/Info.plist ne contient pas un dictionnaire NSExtension valide.")

if not isinstance(built_info.get("NSExtension"), dict) or not built_info["NSExtension"].get("NSExtensionPointIdentifier"):
    built_info["NSExtension"] = expected
    built_info["CFBundlePackageType"] = "XPC!"
    with target.open("wb") as f:
        plistlib.dump(built_info, f, sort_keys=False)
    print("NSExtension réparé dans le produit compilé : " + str(target))
else:
    print("NSExtension valide dans le produit compilé : " + str(target))

with target.open("rb") as f:
    verified = plistlib.load(f)
assert isinstance(verified.get("NSExtension"), dict)
assert verified["NSExtension"].get("NSExtensionPointIdentifier") == "com.apple.share-services"
assert verified.get("CFBundlePackageType") == "XPC!"
print("Placeholder Share Extension vérifié.")
