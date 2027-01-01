#!/usr/bin/env python3
"""Publie Kargo.ipa et source.json dans SideStore avec rollback compensatoire best-effort."""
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
ALLOW_SAME_BUILD_REPLACE = os.environ.get("ALLOW_SAME_BUILD_REPLACE", "false").strip().lower() == "true"
SKIP_TAG_UPDATE = os.environ.get("SKIP_TAG_UPDATE", "false").strip().lower() == "true"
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
original_release_metadata = {
    "name": release.get("name"),
    "body": release.get("body"),
    "draft": release.get("draft"),
    "prerelease": release.get("prerelease"),
}
original_tag = api(f"{base}/git/ref/tags/{TAG}")
original_tag_object = original_tag["object"]
original_tag_sha = original_tag_object["sha"]
repository_node_id = api(base)["node_id"]

def latest_release_or_none():
    try:
        return api(f"{base}/releases/latest")
    except RuntimeError as error:
        if "GitHub HTTP 404" in str(error):
            return None
        raise

original_latest_release = latest_release_or_none()
original_latest_metadata = (
    {key: original_latest_release.get(key) for key in original_release_metadata}
    if original_latest_release else None
)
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
candidate_version = version_tuple(VERSION)
published_version = version_tuple(old["version"])
candidate_build = int(BUILD)
published_build = int(old["buildVersion"])
same_version_and_build = candidate_version == published_version and candidate_build == published_build
if same_version_and_build:
    if not ALLOW_SAME_BUILD_REPLACE:
        raise SystemExit(
            f"Remplacement du même version/build refusé sans opt-in explicite ({VERSION}, build {BUILD})."
        )
elif candidate_version <= published_version or candidate_build <= published_build:
    raise SystemExit(
        f"Publication refusée : version et build doivent tous deux dépasser la version/build SideStore actuelle "
        f"({old['version']}, build {old['buildVersion']})."
    )

upload_base = release["upload_url"].split("{")[0]
suffix = "".join(c for c in BUILD_ID if c.isalnum() or c in "-_")[:64]
names = [("Kargo.ipa", "application/octet-stream"), ("source.json", "application/json")]
uploaded = {}
old_rename_attempted = set()
release_metadata_update_attempted = False
tag_update_attempted = False
published_release_metadata = {
    "name": "Kargo 3.2 — dernière version SideStore",
    "body": (
        f"Kargo {VERSION} (build {BUILD}) — branche {BRANCH}, commit {COMMIT}. "
        "Compilation validée par GitHub Actions (Xcode 27.3). IPA, app Watch et manifeste SideStore vérifiés."
    ),
    "draft": False,
    "prerelease": False,
}

def release_metadata_fields(value):
    return {key: value.get(key) for key in original_release_metadata}

def restore_latest_release_selection():
    current_latest = latest_release_or_none()
    current_latest_id = current_latest.get("id") if current_latest else None
    original_latest_id = original_latest_release.get("id") if original_latest_release else None
    if current_latest_id == original_latest_id:
        return
    if current_latest_id != release["id"]:
        raise RuntimeError(
            f"Sélection latest courante {current_latest_id!r}, différente de celle écrite "
            "par cette publication; restauration ignorée pour préserver un changement concurrent."
        )

    if original_latest_release is None:
        current_release = api(f"{base}/releases/{release['id']}")
        if release_metadata_fields(current_release) != published_release_metadata:
            raise RuntimeError(
                "Métadonnées de la release latest modifiées concurremment; restauration ignorée."
            )
        api(f"{base}/releases/{release['id']}", "PATCH", {"make_latest": "false"})
        if latest_release_or_none() is not None:
            raise RuntimeError("La sélection latest initialement absente n’a pas pu être restaurée.")
        return

    prior_latest = api(f"{base}/releases/{original_latest_id}")
    if release_metadata_fields(prior_latest) != original_latest_metadata:
        raise RuntimeError(
            "Métadonnées de l’ancienne release latest modifiées concurremment; "
            "restauration de la sélection ignorée."
        )
    try:
        api(f"{base}/releases/{original_latest_id}", "PATCH", {"make_latest": "true"})
    except Exception as patch_error:
        after = latest_release_or_none()
        if after and after.get("id") == original_latest_id:
            return
        raise RuntimeError(f"PATCH de restauration latest échoué : {patch_error}") from patch_error
    after = latest_release_or_none()
    if not after or after.get("id") != original_latest_id:
        raise RuntimeError("La sélection latest initiale n’est pas restaurée après PATCH.")

def restore_release_metadata():
    current = api(f"{base}/releases/{release['id']}")
    current_metadata = release_metadata_fields(current)
    if current_metadata == original_release_metadata:
        return
    if current_metadata != published_release_metadata:
        raise RuntimeError(
            "État courant différent de celui écrit par cette publication; restauration ignorée "
            "pour ne pas écraser une modification concurrente."
        )

    # GitHub ne permet pas de PATCH conditionnel pour une release : contrôler
    # l’état juste avant le PATCH et revérifier ensuite.
    try:
        api(f"{base}/releases/{release['id']}", "PATCH", original_release_metadata)
    except Exception as patch_error:
        try:
            after = api(f"{base}/releases/{release['id']}")
        except Exception as verify_error:
            raise RuntimeError(
                f"PATCH de restauration échoué ({patch_error}); vérification échouée ({verify_error})."
            ) from patch_error
        if release_metadata_fields(after) == original_release_metadata:
            return
        raise RuntimeError(f"PATCH de restauration échoué : {patch_error}") from patch_error

    after = api(f"{base}/releases/{release['id']}")
    if release_metadata_fields(after) != original_release_metadata:
        raise RuntimeError("Vérification après PATCH : les métadonnées initiales ne sont pas restaurées.")

def delete_candidate_if_unchanged(uploaded_snapshot, candidate_name, published_name):
    asset_id = uploaded_snapshot["id"]
    asset_url = f"{base}/releases/assets/{asset_id}"
    current = api(asset_url)
    if current.get("name") not in {candidate_name, published_name}:
        raise RuntimeError(
            f"Asset candidat {asset_id}: suppression ignorée, son nom a changé "
            f"({current.get('name')!r}) depuis son upload/renommage."
        )
    if any(
        current.get(field) != uploaded_snapshot.get(field)
        for field in ("label", "state", "content_type", "size", "digest", "created_at")
    ):
        raise RuntimeError(
            f"Asset candidat {asset_id}: suppression ignorée, ses métadonnées ont changé "
            "depuis son upload."
        )
    try:
        api(asset_url, "DELETE")
    except Exception as delete_error:
        try:
            api(asset_url)
        except Exception as verify_error:
            if "GitHub HTTP 404" in str(verify_error):
                return
            raise RuntimeError(
                f"DELETE échoué ({delete_error}); vérification échouée ({verify_error})."
            ) from delete_error
        raise RuntimeError(f"DELETE échoué, l’asset candidat existe encore : {delete_error}") from delete_error

def restore_asset_name_if_unchanged(asset_id, original_name, renamed_name):
    asset_url = f"{base}/releases/assets/{asset_id}"
    current = api(asset_url)
    current_name = current.get("name")
    if current_name == original_name:
        return
    if current_name != renamed_name:
        raise RuntimeError(
            f"Asset précédent {original_name}: restauration ignorée; nom courant "
            f"{current_name!r}, différent de l’état écrit par cette publication."
        )
    try:
        api(asset_url, "PATCH", {"name": original_name})
    except Exception as patch_error:
        try:
            after = api(asset_url)
        except Exception as verify_error:
            raise RuntimeError(
                f"PATCH de restauration échoué ({patch_error}); vérification échouée ({verify_error})."
            ) from patch_error
        if after.get("name") == original_name:
            return
        raise RuntimeError(f"PATCH de restauration échoué : {patch_error}") from patch_error
    after = api(asset_url)
    if after.get("name") != original_name:
        raise RuntimeError("Vérification après PATCH : le nom initial de l’asset n’est pas restauré.")

def restore_tag_if_unchanged():
    current = api(f"{base}/git/ref/tags/{TAG}").get("object", {})
    if current.get("sha") == original_tag_sha and current.get("type") == original_tag_object.get("type"):
        return
    if current.get("sha") != COMMIT or current.get("type") != "commit":
        raise RuntimeError(
            f"Référence courante vers {current.get('sha')!r} ({current.get('type')!r}), "
            "différente du commit publié; restauration ignorée pour préserver une modification concurrente."
        )

    mutation = (
        "mutation($repositoryId: ID!, $refUpdates: [RefUpdate!]!) { "
        "updateRefs(input: {repositoryId: $repositoryId, refUpdates: $refUpdates}) "
        "{ clientMutationId } }"
    )
    result = api("https://api.github.com/graphql", "POST", {
        "query": mutation,
        "variables": {
            "repositoryId": repository_node_id,
            "refUpdates": [{
                "name": f"refs/tags/{TAG}",
                "beforeOid": COMMIT,
                "afterOid": original_tag_sha,
                "force": True,
            }],
        },
    })
    if result.get("errors") or not result.get("data", {}).get("updateRefs"):
        raise RuntimeError(
            "CAS GraphQL de restauration du tag refusé : "
            + json.dumps(result.get("errors") or result, ensure_ascii=False)
        )
    after = api(f"{base}/git/ref/tags/{TAG}").get("object", {})
    if after.get("sha") != original_tag_sha or after.get("type") != original_tag_object.get("type"):
        raise RuntimeError("Vérification après CAS : le tag n’est pas revenu à son objet initial.")

try:
    # Upload both candidates before changing either live asset.
    for name, mime in names:
        with open(name, "rb") as f:
            blob = f.read()
        candidate = f"{name}.candidate-{suffix}"
        result = api(f"{upload_base}?name={urllib.parse.quote(candidate)}", "POST", blob, mime)
        uploaded[name] = result
        if result.get("size") != len(blob):
            raise RuntimeError(f"Taille d'asset incorrecte après upload : {name}")

    # Swap names only after both candidate uploads have been verified.
    for name, _ in names:
        old_rename_attempted.add(name)
        api(f"{base}/releases/assets/{assets[name]['id']}", "PATCH",
            {"name": f"{name}.previous-{suffix}"})
        api(f"{base}/releases/assets/{uploaded[name]['id']}", "PATCH", {"name": name})

    release_metadata_update_attempted = True
    api(f"{base}/releases/{release['id']}", "PATCH", {
        **published_release_metadata,
        "make_latest": "true",
    })
    # Move the tag to the exact source commit used for this IPA.
    if SKIP_TAG_UPDATE:
        print(f"Mise à jour du tag {TAG} déléguée au jeton autorisé après publication des assets.")
    else:
        tag_update_attempted = True
        api(f"{base}/git/refs/tags/{TAG}", "PATCH", {"sha": COMMIT, "force": True})
except Exception as publish_error:
    rollback_errors = []

    def attempt_rollback(label, operation):
        try:
            operation()
        except Exception as rollback_error:
            rollback_errors.append(f"{label}: {rollback_error}")

    # The two asset renames are separate PATCH requests, not an atomic swap.
    # Check each live name before undoing only the state this run wrote.
    for name in reversed(names):
        if name in uploaded:
            attempt_rollback(
                f"suppression de l’asset de remplacement {name}",
                lambda name=name: delete_candidate_if_unchanged(
                    uploaded[name], f"{name}.candidate-{suffix}", name
                ),
            )
    for name in reversed(names):
        if name in old_rename_attempted:
            attempt_rollback(
                f"restauration du nom de l’asset {name}",
                lambda name=name: restore_asset_name_if_unchanged(
                    assets[name]["id"], name, f"{name}.previous-{suffix}"
                ),
            )
    if release_metadata_update_attempted:
        attempt_rollback(
            "restauration de la sélection latest",
            restore_latest_release_selection,
        )
        attempt_rollback(
            "restauration des métadonnées de la release",
            restore_release_metadata,
        )
    if tag_update_attempted:
        attempt_rollback(
            f"restauration du SHA initial du tag {TAG}",
            restore_tag_if_unchanged,
        )

    if rollback_errors:
        details = "\n - ".join(rollback_errors)
        raise RuntimeError(
            f"Échec de publication : {publish_error}\n"
            f"ÉCHEC(S) DU ROLLBACK COMPENSATOIRE :\n - {details}"
        ) from publish_error
    raise RuntimeError(
        f"Publication échouée ; rollback compensatoire effectué : {publish_error}"
    ) from publish_error

print(f"PUBLICATION OK : Kargo {VERSION} (build {BUILD}), commit {COMMIT}")
print(f"IPA : https://github.com/{REPO}/releases/download/{TAG}/Kargo.ipa")
print(f"Source : https://github.com/{REPO}/releases/download/{TAG}/source.json")
