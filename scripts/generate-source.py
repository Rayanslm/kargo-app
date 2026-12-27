#!/usr/bin/env python3
"""Génère source.json (SideStore / AltStore) pour Kargo."""
import json
import os
from datetime import datetime, timezone

repo = os.environ.get("REPO", "Rayanslm/kargo-app")
tag = os.environ.get("TAG", "latest")
ipa = os.environ.get("IPA", "Kargo.ipa")
release_line = ".".join(os.environ["VERSION"].split(".")[:2])
icon = f"https://raw.githubusercontent.com/{repo}/main/App/Assets.xcassets/AppIcon.appiconset/icon.png"
tint = "#14141A"
description = (
    "Kargo " + release_line + " (iOS 27) — Suivi de colis 100 % autonome sans mini-PC : Hero Carte MapKit plein écran glissable, "
    "Liquid Glass natif iOS 27, palette monochrome sobre, 73 transporteurs en local, suivi livreur en direct, "
    "Gmail direct IMAPS & OAuth, photos de preuve transporteur (POD), moteur IA local, widgets et Live Activities."
)

source = {
    "name": "Kargo",
    "identifier": "com.rayanslm.kargo.source",
    "subtitle": f"Mises à jour de Kargo {release_line} (iOS 27 autonome)",
    "description": description,
    "iconURL": icon,
    "website": f"https://github.com/{repo}",
    "tintColor": tint,
    "apps": [{
        "name": "Kargo",
        "bundleIdentifier": "com.rayanslm.kargo",
        "developerName": "Rayanslm",
        "subtitle": f"Hero Carte MapKit, Liquid Glass iOS 27, 73 transporteurs & Gmail direct — {release_line}",
        "localizedDescription": description,
        "iconURL": icon,
        "tintColor": tint,
        "versions": [{
            "version": os.environ["VERSION"],
            "buildVersion": os.environ["BUILD"],
            "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": os.environ.get("COMMIT_MSG", "").strip() or "Kargo 2.0 autonome.",
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/Kargo.ipa",
            "size": os.path.getsize(ipa),
            "minOSVersion": "27.0",
        }],
    }],
    "news": [],
}

with open("source.json", "w", encoding="utf-8") as f:
    json.dump(source, f, ensure_ascii=False, indent=2)
print(f"source.json : version {os.environ['VERSION']} ({os.environ['BUILD']}), {source['apps'][0]['versions'][0]['size']} octets")
