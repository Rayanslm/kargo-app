"""Synchronisation multi-appareils iPhone <-> iPad avec fusion par derniereMaj et tombstones."""
from __future__ import annotations
import fcntl
import json
import os
import re
import shutil
import tempfile
import threading
from contextlib import contextmanager
from datetime import datetime, timezone
from typing import Optional

import security

SYNC_PATH = os.environ.get("KARGO_SYNC_STORE", "/var/lib/kargo-server/parcels_sync.json")
PROOFS_DIR = os.environ.get("KARGO_PROOFS_DIR", "/var/lib/kargo-server/proofs")
MAX_PROOF_BYTES = 10 * 1024 * 1024  # 10 Mo
_PROOF_FILENAME_RX = re.compile(r"^[A-Za-z0-9._-]{4,120}\.jpg$")
_lock = threading.Lock()
_proofs_lock = threading.Lock()
PROOFS_META_PATH = os.environ.get("KARGO_PROOFS_META", "/var/lib/kargo-server/proofs_meta.json")


@contextmanager
def _file_flock(lock_path: str):
    parent = os.path.dirname(lock_path) or "."
    os.makedirs(parent, exist_ok=True)
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _atomic_write_bytes(path: str, data: bytes, mode: int = 0o600) -> None:
    parent = os.path.dirname(os.path.abspath(path)) or "."
    os.makedirs(parent, exist_ok=True)
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(dir=parent, prefix=".tmp-", delete=False) as tf:
            tmp_path = tf.name
            tf.write(data)
            tf.flush()
            os.fsync(tf.fileno())
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, path)
        tmp_path = None
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass


def _backup_corrupt(path: str) -> str:
    ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    backup = f"{path}.corrupt.{ts}"
    try:
        shutil.copy2(path, backup)
        os.chmod(backup, 0o600)
    except OSError:
        pass
    return backup


def _parse_iso(ts: Optional[str]) -> float:
    if not ts:
        return 0.0
    s = str(ts).strip()
    if not s:
        return 0.0
    if s.endswith("Z"):
        s = s[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(s)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.timestamp()
    except Exception:
        return 0.0


def _load_unlocked() -> dict:
    if not os.path.exists(SYNC_PATH):
        return {"parcels": [], "deleted_ids": {}, "updated_at": None}
    try:
        with open(SYNC_PATH, "r", encoding="utf-8") as f:
            data = json.load(f)
    except Exception as exc:
        backup = _backup_corrupt(SYNC_PATH)
        raise RuntimeError(f"Store de synchronisation corrompu ({type(exc).__name__}), sauvegarde créée : {os.path.basename(backup)}") from exc
    if not isinstance(data, dict) or (
        "parcels" in data and not isinstance(data.get("parcels"), list)
    ) or (
        "deleted_ids" in data and not isinstance(data.get("deleted_ids"), dict)
    ):
        backup = _backup_corrupt(SYNC_PATH)
        raise RuntimeError(f"Format du store de synchronisation invalide, sauvegarde créée : {os.path.basename(backup)}")
    parcels = data.get("parcels") or []
    deleted = data.get("deleted_ids") or {}
    return {
        "parcels": parcels,
        "deleted_ids": {str(k).upper(): str(v) for k, v in deleted.items() if k and v},
        "updated_at": data.get("updated_at"),
    }


def _save_unlocked(state: dict) -> None:
    payload = json.dumps(state, ensure_ascii=False, indent=2).encode("utf-8")
    _atomic_write_bytes(SYNC_PATH, payload, mode=0o600)


def get_sync_state() -> dict:
    with _lock, _file_flock(SYNC_PATH + ".lock"):
        return _load_unlocked()


def save_sync_state(parcels: list[dict], deleted_ids: dict[str, str]) -> dict:
    with _lock, _file_flock(SYNC_PATH + ".lock"):
        # Vérifie l'intégrité du store existant avant toute écriture destructive
        if os.path.exists(SYNC_PATH):
            _load_unlocked()
        state = {
            "parcels": parcels,
            "deleted_ids": {str(k).upper(): str(v) for k, v in deleted_ids.items() if k and v},
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }
        _save_unlocked(state)
    try:
        purge_orphan_proofs(parcels)
    except Exception:
        pass
    return state


def merge_parcels(incoming_parcels: list[dict], incoming_deleted: dict[str, str]) -> dict:
    """Fusionne les colis par UUID selon derniereMaj et applique les tombstones plus récents."""
    with _lock, _file_flock(SYNC_PATH + ".lock"):
        current = _load_unlocked()
        merged_deleted: dict[str, str] = dict(current["deleted_ids"])
        for raw_id, ts in (incoming_deleted or {}).items():
            if not raw_id or not ts:
                continue
            uid = str(raw_id).upper()
            if uid not in merged_deleted or _parse_iso(ts) >= _parse_iso(merged_deleted[uid]):
                merged_deleted[uid] = str(ts)

        merged_map: dict[str, dict] = {}

        def consider(parcel: dict) -> None:
            if not isinstance(parcel, dict):
                return
            raw_id = parcel.get("id")
            if not raw_id:
                return
            uid = str(raw_id).upper()
            existing = merged_map.get(uid)
            if existing is None or _parse_iso(parcel.get("derniereMaj")) >= _parse_iso(existing.get("derniereMaj")):
                merged_map[uid] = parcel

        for p in current["parcels"]:
            consider(p)
        for p in (incoming_parcels or []):
            consider(p)

        # Applique les tombstones plus récents que derniereMaj
        final_parcels: list[dict] = []
        for uid, p in merged_map.items():
            del_ts = merged_deleted.get(uid)
            if del_ts and _parse_iso(del_ts) >= _parse_iso(p.get("derniereMaj")):
                continue
            final_parcels.append(p)

        final_parcels.sort(key=lambda x: _parse_iso(x.get("derniereMaj")), reverse=True)

        # Limite la taille des tombstones aux 1000 plus récents
        if len(merged_deleted) > 1000:
            items = sorted(merged_deleted.items(), key=lambda kv: _parse_iso(kv[1]), reverse=True)[:1000]
            merged_deleted = dict(items)

        state = {
            "parcels": final_parcels,
            "deleted_ids": merged_deleted,
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }
        _save_unlocked(state)
    try:
        purge_orphan_proofs(final_parcels)
    except Exception:
        pass
    return {**state, "proofs": proofs_status()}


# --- Preuves photo de dépôt chiffrées (Fernet) ---

def validate_proof_filename(filename: str) -> str:
    """Valide strictement le nom d'une preuve JPEG (zéro traversée de chemin)."""
    if not filename or not isinstance(filename, str):
        raise ValueError("Nom de fichier invalide.")
    if ".." in filename or "/" in filename or "\\" in filename or "\x00" in filename:
        raise ValueError("Nom de fichier invalide.")
    if not _PROOF_FILENAME_RX.fullmatch(filename):
        raise ValueError("Nom de fichier invalide (format attendu : .jpg alphanumérique, 4 à 120 caractères).")
    return filename


def _ensure_proofs_dir() -> str:
    os.makedirs(PROOFS_DIR, mode=0o700, exist_ok=True)
    try:
        os.chmod(PROOFS_DIR, 0o700)
    except OSError:
        pass
    return PROOFS_DIR


def _proof_path(filename: str) -> str:
    clean = validate_proof_filename(filename)
    base_dir = os.path.realpath(_ensure_proofs_dir())
    target = os.path.realpath(os.path.join(base_dir, f"{clean}.enc"))
    if os.path.dirname(target) != base_dir:
        raise ValueError("Chemin de preuve non autorisé.")
    return target


def save_proof(filename: str, data: bytes) -> dict:
    clean = validate_proof_filename(filename)
    if not data:
        raise ValueError("Contenu image vide.")
    if len(data) > MAX_PROOF_BYTES:
        raise ValueError("Image trop volumineuse (maximum 10 Mo).")
    with _proofs_lock, _file_flock(PROOFS_META_PATH + ".lock"):
        path = _proof_path(clean)
        enc = security.encrypt_bytes(data)
        _atomic_write_bytes(path, enc, mode=0o600)
    return {"ok": True, "filename": clean, "size": len(data)}


def load_proof(filename: str) -> Optional[bytes]:
    clean = validate_proof_filename(filename)
    with _proofs_lock, _file_flock(PROOFS_META_PATH + ".lock"):
        path = _proof_path(clean)
        if not os.path.exists(path):
            return None
        with open(path, "rb") as f:
            enc = f.read()
        if not enc:
            return None
        return security.decrypt_bytes(enc)


def delete_proof(filename: str) -> bool:
    clean = validate_proof_filename(filename)
    with _proofs_lock, _file_flock(PROOFS_META_PATH + ".lock"):
        path = _proof_path(clean)
        if not os.path.exists(path):
            return False
        os.remove(path)
        return True


ORPHAN_GRACE_SECONDS = 24 * 3600


def purge_orphan_proofs(parcels: list[dict]) -> list[str]:
    """Supprime les preuves .enc non référencées par aucun colis depuis plus de 24h."""
    import time as _time
    referenced = {
        str(p.get("preuveDepotFichier"))
        for p in (parcels or [])
        if isinstance(p, dict) and p.get("preuveDepotFichier")
    }
    removed: list[str] = []
    if not os.path.isdir(PROOFS_DIR):
        return removed
    now = _time.time()
    with _proofs_lock, _file_flock(PROOFS_META_PATH + ".lock"):
        for name in os.listdir(PROOFS_DIR):
            if not name.endswith(".enc"):
                continue
            base = name[:-4]
            if base in referenced:
                continue
            path = os.path.join(PROOFS_DIR, name)
            try:
                if now - os.path.getmtime(path) < ORPHAN_GRACE_SECONDS:
                    continue
                os.remove(path)
                removed.append(base)
            except OSError:
                pass
    _write_proofs_meta(len(removed))
    return removed


def _count_proofs() -> int:
    if not os.path.isdir(PROOFS_DIR):
        return 0
    return sum(1 for n in os.listdir(PROOFS_DIR) if n.endswith(".enc"))


def _read_proofs_meta() -> dict:
    try:
        with open(PROOFS_META_PATH, "r", encoding="utf-8") as f:
            d = json.load(f)
            return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _write_proofs_meta(removed: int) -> None:
    meta = {
        "derniere_purge": datetime.now(timezone.utc).isoformat(),
        "derniere_purge_supprimes": int(removed),
        "nb_preuves": _count_proofs(),
    }
    try:
        with _file_flock(PROOFS_META_PATH + ".lock"):
            _atomic_write_bytes(PROOFS_META_PATH, json.dumps(meta).encode("utf-8"), mode=0o600)
    except OSError:
        pass


def proofs_status() -> dict:
    """Métadonnées non sensibles de la file des preuves (aucun nom de fichier)."""
    meta = _read_proofs_meta()
    return {
        "derniere_purge": meta.get("derniere_purge"),
        "derniere_purge_supprimes": int(meta.get("derniere_purge_supprimes") or 0),
        "nb_preuves": _count_proofs(),
    }
