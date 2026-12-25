#!/usr/bin/env python3
"""Génère source.json (SideStore / AltStore) pour Kargo 2.0."""
import json
import os
from datetime import datetime, timezone

repo = os.environ.get("REPO", "Rayanslm/kargo-app")
tag = os.environ.get("TAG", "latest")
ipa = os.environ.get("IPA", "Kargo.ipa")
icon = f"https://raw.githubusercontent.com/{repo}/main/App/Assets.xcassets/AppIcon.appiconset/icon.png"
tint = "#1D4ED8"
description = (
    "Kargo 2.0 — Suivi de colis 100 % autonome sans mini-PC : 73 transporteurs en local, "
    "suivi livreur en direct, page d'accueil unifiée à tri intelligent, Gmail OAuth PKCE & collage d'e-mail, "
    "moteur IA local, carte MapKit, preuves photo, widgets et Live Activities en Liquid Glass."
)

source = {
    "name": "Kargo",
    "identifier": "com.rayanslm.kargo.source",
    "subtitle": "Mises à jour de Kargo 2.0 (autonome)",
    "description": description,
    "iconURL": icon,
    "website": f"https://github.com/{repo}",
    "tintColor": tint,
    "apps": [{
        "name": "Kargo",
        "bundleIdentifier": "com.rayanslm.kargo",
        "developerName": "Rayanslm",
        "subtitle": "Suivi autonome 73 transporteurs, livreur live & Gmail OAuth",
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
