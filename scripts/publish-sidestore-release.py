#!/usr/bin/env python3
"""Publie atomiquement Kargo.ipa et source.json dans la release SideStore latest."""
import json
import os
import subprocess
import urllib.parse

TOKEN = os.environ.get("GITHUB_TOKEN", "")
REPO = os.environ.get("REPO_SLUG", "Rayanslm/kargo-app")
TAG = os.environ.get("RELEASE_TAG", "latest")
VERSION = os.environ["KARGO_VERSION"]
BUILD = os.environ["KARGO_BUILD"]
COMMIT = os.environ.get("CM_COMMIT", "")
BRANCH = os.environ.get("CM_BRANCH", "")
BUILD_ID = os.environ.get("CM_BUILD_ID", os.environ.get("BUILD_NUMBER", "codemagic"))
if not TOKEN:
    raise SystemExit("GITHUB_TOKEN absent : vérifier le groupe Codemagic kargo_release.")
ALLOWED_BRANCHES = {"feat/kargo-3.2", "feat/kargo-3.1-redesign"}
if BRANCH not in ALLOWED_BRANCHES:
    raise SystemExit("Publication refusée depuis la branche inattendue : " + repr(BRANCH) + ". Branches autorisées : " + ", ".join(sorted(ALLOWED_BRANCHES)))
if len(COMMIT) != 40:
    raise SystemExit(f"SHA de compilation Codemagic invalide : {COMMIT!r}")
for path in ("Kargo.ipa", "source.json"):
    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        raise SystemExit(f"Fichier de publication absent ou vide : {path}")

with open("source.json", encoding="utf-8") as f:
    source = json.load(f)
entry = source["apps"][0]["versions"][0]
if entry["version"] != VERSION or str(entry["buildVersion"]) != str(BUILD):
    raise SystemExit("Le manifeste ne correspond pas à la version/build de l'IPA.")
if entry["size"] != os.path.getsize("Kargo.ipa"):
    raise SystemExit("La taille du manifeste ne correspond pas à Kargo.ipa.")
if entry["downloadURL"] != f"https://github.com/{REPO}/releases/download/{TAG}/Kargo.ipa":
    raise SystemExit("URL de téléchargement SideStore inattendue.")

headers = {
    "Authorization": f"Bearer {TOKEN}",
    "Accept": "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "kargo-codemagic-publisher",
}
base = f"https://api.github.com/repos/{REPO}"

def request_bytes(url, method="GET", payload=None, content_type=None, extra_headers=None, authenticated=True):
    command = ["curl", "--silent", "--show-error", "--location",
               "--proto-redir", "=https", "--max-time", "300",
               "--write-out", "__KARGO_HTTP_STATUS__%{http_code}",
               "--request", method, url]
    for key, value in headers.items():
        if authenticated or key.lower() != "authorization":
            command.extend(["--header", f"{key}: {value}"])
    if extra_headers:
        for key, value in extra_headers.items():
            command.extend(["--header", f"{key}: {value}"])
    body = payload
    if isinstance(payload, (dict, list)):
        body = json.dumps(payload).encode()
        command.extend(["--header", "Content-Type: application/json"])
    elif content_type:
        command.extend(["--header", f"Content-Type: {content_type}"])
    if body is not None:
        command.extend(["--data-binary", "@-"])
    result = subprocess.run(command, input=body, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, check=False)
    if result.returncode:
        detail = result.stderr.decode(errors="replace").strip()
        raise RuntimeError(f"curl transport failed ({result.returncode}): {detail}")
    marker = b"__KARGO_HTTP_STATUS__"
    if marker not in result.stdout:
        tail = result.stdout[-500:].decode(errors="replace")
        detail = result.stderr.decode(errors="replace").strip()
        raise RuntimeError(f"Réponse HTTP absente ou incomplète (curl={result.returncode}) ; sortie={tail!r} ; stderr={detail!r}")
    response_body, status_raw = result.stdout.rsplit(marker, 1)
    try:
        status = int(status_raw.strip())
    except ValueError:
        raise RuntimeError("Code HTTP GitHub illisible.")
    if status >= 400:
        detail = response_body.decode(errors="replace").strip()
        try:
            parsed = json.loads(detail)
            detail = parsed.get("message", detail)
            errors = parsed.get("errors")
            if errors:
                detail += f" | détails: {json.dumps(errors, ensure_ascii=False)}"
        except (ValueError, AttributeError):
            detail = detail[:1200]
        raise RuntimeError(f"GitHub HTTP {status} sur {method} {urllib.parse.urlparse(url).hostname}: {detail}")
    return response_body

def api(url, method="GET", payload=None, content_type=None):
    raw = request_bytes(url, method, payload, content_type)
    return json.loads(raw.decode()) if raw else {}

release = api(f"{base}/releases/tags/{TAG}")
assets = {a["name"]: a for a in release.get("assets", [])}
if not {"Kargo.ipa", "source.json"}.issubset(assets):
    raise SystemExit("La release latest ne contient pas déjà Kargo.ipa et source.json : arrêt sans publication.")
old_source_url = assets["source.json"]["browser_download_url"]
old_source = json.loads(request_bytes(old_source_url, authenticated=False).decode())
old_app = old_source["apps"][0]
old_versions = old_app.get("versions")
if isinstance(old_versions, list) and old_versions:
    old = old_versions[0]
else:
    # Migration depuis l'ancien manifeste Kargo 2.x, qui ne publiait pas
    # la liste AltStore/SideStore "versions" dans apps[0].
    old = {
        "version": old_app.get("version") or old_source.get("version") or "2.1.0",
        "buildVersion": old_app.get("buildVersion") or old_source.get("buildVersion") or 0,
    }
    print(f"Ancien manifeste sans tableau versions : migration depuis {old['version']} (build {old['buildVersion']}).")

def version_tuple(value):
    return tuple(int(part) for part in str(value).split("."))
if version_tuple(VERSION) <= version_tuple(old["version"]):
    raise SystemExit(f"Version non supérieure à la version SideStore actuelle ({old['version']}).")
if int(BUILD) <= int(old["buildVersion"]):
    raise SystemExit(f"Build non supérieur au build SideStore actuel ({old['buildVersion']}).")

upload_base = release["upload_url"].split("{")[0]
suffix = "".join(c for c in BUILD_ID if c.isalnum() or c in "-_")[:64]
names = [("Kargo.ipa", "application/octet-stream"), ("source.json", "application/json")]
uploaded = {}
renamed_old = []
renamed_new = []
try:
    # Upload both candidates before changing either live asset.
    for name, mime in names:
        with open(name, "rb") as f:
            blob = f.read()
        candidate = f"{name}.candidate-{suffix}"
        result = api(f"{upload_base}?name={urllib.parse.quote(candidate)}", "POST", blob, mime)
        if result.get("size") != len(blob):
            raise RuntimeError(f"Taille d'asset incorrecte après upload : {name}")
        uploaded[name] = result["id"]

    # Swap names only after both candidate uploads have been verified.
    for name, _ in names:
        api(f"{base}/releases/assets/{assets[name]['id']}", "PATCH",
            {"name": f"{name}.previous-{suffix}"})
        renamed_old.append(name)
        api(f"{base}/releases/assets/{uploaded[name]}", "PATCH", {"name": name})
        renamed_new.append(name)

    api(f"{base}/releases/{release['id']}", "PATCH", {
        "name": "Kargo 3.2 — dernière version SideStore",
        "body": (
            f"Kargo {VERSION} (build {BUILD}) — branche {BRANCH}, commit {COMMIT}. "
            "Compilation iOS 27.3 sur Codemagic. IPA, app Watch et manifeste SideStore vérifiés."
        ),
        "draft": False,
        "prerelease": False,
        "make_latest": "true",
    })
    # Move the tag to the exact source commit used for this IPA.
    api(f"{base}/git/refs/tags/{TAG}", "PATCH", {"sha": COMMIT, "force": True})
except Exception:
    # Restore the prior live names if any stage of the swap failed.
    for name in reversed(renamed_new):
        try:
            api(f"{base}/releases/assets/{uploaded[name]}", "PATCH",
                {"name": f"{name}.failed-{suffix}"})
        except Exception:
            pass
    for name in reversed(renamed_old):
        try:
            api(f"{base}/releases/assets/{assets[name]['id']}", "PATCH", {"name": name})
        except Exception:
            pass
    raise

print(f"PUBLICATION OK : Kargo {VERSION} (build {BUILD}), commit {COMMIT}")
print(f"IPA : https://github.com/{REPO}/releases/download/{TAG}/Kargo.ipa")
print(f"Source : https://github.com/{REPO}/releases/download/{TAG}/source.json")
