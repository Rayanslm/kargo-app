#!/usr/bin/env python3
"""Valide strictement source.json (format SideStore / AltStore) avant publication."""
import json
import os
import re
import sys
from datetime import datetime


def fail(msg: str) -> None:
    print(f"ERREUR source.json : {msg}", file=sys.stderr)
    sys.exit(1)


def main() -> None:
    source_path = sys.argv[1] if len(sys.argv) > 1 else "source.json"
    ipa_path = sys.argv[2] if len(sys.argv) > 2 else "Kargo.ipa"

    if not os.path.isfile(source_path):
        fail(f"Fichier introuvable : {source_path}")

    with open(source_path, encoding="utf-8") as f:
        data = json.load(f)

    for key in ("name", "identifier", "subtitle", "description", "iconURL", "website", "tintColor", "apps"):
        if key not in data or not data[key]:
            fail(f"Champ racine manquant ou vide : {key}")

    if not re.match(r"^#[0-9A-Fa-f]{6}$", str(data["tintColor"])):
        fail(f"tintColor invalide : {data['tintColor']}")

    apps = data["apps"]
    if not isinstance(apps, list) or len(apps) < 1:
        fail("apps doit contenir au moins une application")

    app = apps[0]
    if app.get("bundleIdentifier") != "com.rayanslm.kargo":
        fail(f"bundleIdentifier inattendu : {app.get('bundleIdentifier')}")

    versions = app.get("versions")
    if not isinstance(versions, list) or len(versions) < 1:
        fail("versions doit contenir au moins une version")

    v = versions[0]
    for field in ("version", "buildVersion", "date", "localizedDescription", "downloadURL", "size", "minOSVersion"):
        if field not in v or v[field] in (None, ""):
            fail(f"Champ version manquant : {field}")

    if not re.match(r"^\d+\.\d+(\.\d+)?$", str(v["version"])):
        fail(f"Format de version invalide : {v['version']}")

    try:
        datetime.strptime(v["date"], "%Y-%m-%dT%H:%M:%SZ")
    except ValueError:
        fail(f"Date ISO-8601 invalide : {v['date']}")

    if not str(v["downloadURL"]).startswith("https://") or not str(v["downloadURL"]).endswith(".ipa"):
        fail(f"downloadURL invalide : {v['downloadURL']}")

    if not isinstance(v["size"], int) or v["size"] <= 0:
        fail(f"size invalide : {v['size']}")

    if os.path.isfile(ipa_path):
        actual = os.path.getsize(ipa_path)
        if actual != v["size"]:
            fail(f"Taille incohérente : source.json={v['size']} vs {ipa_path}={actual}")

    print(f"OK source.json valide : {app['name']} {v['version']} ({v['buildVersion']}), {v['size']} octets")


if __name__ == "__main__":
    main()
