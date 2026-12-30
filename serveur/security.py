"""Sécurité Bearer et stockage chiffré Fernet des clés API transporteurs pour kargo-server."""
from __future__ import annotations
import fcntl
import hmac
import json
import os
import tempfile
import threading
from contextlib import contextmanager
from datetime import datetime, timezone
from typing import Optional
from cryptography.fernet import Fernet

KEY_PATH = os.environ.get("KARGO_SECRET_KEY", "/opt/kargo-server/secret.key")
AUTH_PATH = os.environ.get("KARGO_AUTH_STORE", "/var/lib/kargo-server/auth.enc")
API_KEYS_PATH = os.environ.get("KARGO_API_KEYS_STORE", "/var/lib/kargo-server/api_keys.enc")
# RLock is required: set_api_keys() holds this lock while encrypted reads call _get_fernet(),
# which also acquires it. A plain Lock deadlocks the request permanently.
_sec_lock = threading.RLock()


@contextmanager
def _file_flock(lock_path: str):
    parent = os.path.dirname(os.path.abspath(lock_path)) or "."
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


def _get_fernet() -> Fernet:
    with _sec_lock, _file_flock(KEY_PATH + ".lock"):
        os.makedirs(os.path.dirname(os.path.abspath(KEY_PATH)) or ".", exist_ok=True)
        if not os.path.exists(KEY_PATH):
            key = Fernet.generate_key()
            _atomic_write_bytes(KEY_PATH, key, mode=0o600)
        with open(KEY_PATH, "rb") as f:
            return Fernet(f.read().strip())


def _write_encrypted(path: str, payload: dict) -> None:
    raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    enc = _get_fernet().encrypt(raw)
    with _sec_lock, _file_flock(path + ".lock"):
        _atomic_write_bytes(path, enc, mode=0o600)


def encrypt_bytes(raw: bytes) -> bytes:
    return _get_fernet().encrypt(raw)


def decrypt_bytes(enc: bytes) -> bytes:
    return _get_fernet().decrypt(enc)


def _read_encrypted_strict(path: str) -> Optional[dict]:
    """Retourne {} si absent, dict si valide, None si le fichier existe mais est illisible/corrompu."""
    if not os.path.exists(path):
        return {}
    try:
        with open(path, "rb") as f:
            enc = f.read()
        if not enc:
            return None
        raw = _get_fernet().decrypt(enc)
        data = json.loads(raw.decode("utf-8"))
        return data if isinstance(data, dict) else None
    except Exception:
        return None


def _read_encrypted(path: str) -> dict:
    data = _read_encrypted_strict(path)
    return data if data is not None else {}


# --- Authentification Bearer optionnelle (fail-closed si auth.enc est corrompu) ---

def _load_auth_strict() -> Optional[dict]:
    return _read_encrypted_strict(AUTH_PATH)


def is_protected() -> bool:
    data = _load_auth_strict()
    if data is None:
        # Fail-closed : un auth.enc existant mais illisible protège le serveur
        return True
    return bool(data.get("enabled") and data.get("token"))


def get_auth_token() -> Optional[str]:
    data = _load_auth_strict()
    if data is None:
        return None
    if data.get("enabled") and data.get("token"):
        return str(data["token"])
    return None


def extract_bearer(auth_header: Optional[str]) -> Optional[str]:
    if not auth_header:
        return None
    parts = auth_header.strip().split(None, 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None
    tok = parts[1].strip()
    return tok if tok else None


def verify_bearer(auth_header: Optional[str]) -> bool:
    data = _load_auth_strict()
    if data is None:
        # Fail-closed : impossible de valider le jeton si auth.enc est corrompu
        return False
    expected = str(data["token"]) if (data.get("enabled") and data.get("token")) else None
    if not expected:
        return True
    provided = extract_bearer(auth_header)
    if not provided:
        return False
    return hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8"))


def auth_status() -> dict:
    data = _load_auth_strict()
    if data is None:
        return {
            "protected": True,
            "corrupted": True,
            "updated_at": None,
        }
    protected = bool(data.get("enabled") and data.get("token"))
    return {
        "protected": protected,
        "updated_at": data.get("updated_at") if protected else None,
    }


def configure_auth(action: str, token: Optional[str] = None, auth_header: Optional[str] = None) -> tuple[int, dict]:
    act = (action or "").strip().lower()
    if act not in ("enable", "disable", "rotate"):
        return 400, {"error": "Action invalide (enable, disable ou rotate)."}

    auth_data = _load_auth_strict()
    if auth_data is None:
        return 503, {"error": "Fichier d'authentification corrompu ou illisible (fail-closed)."}

    currently_protected = bool(auth_data.get("enabled") and auth_data.get("token"))

    if act == "enable":
        if currently_protected and not verify_bearer(auth_header):
            return 401, {"error": "Authentification requise pour modifier le jeton actif."}
        clean = (token or "").strip()
        if len(clean) < 16:
            return 400, {"error": "Le jeton Bearer doit contenir au moins 16 caractères."}
        _write_encrypted(AUTH_PATH, {
            "enabled": True,
            "token": clean,
            "updated_at": datetime.now(timezone.utc).isoformat(),
        })
        return 200, auth_status()

    # disable / rotate exigent le jeton courant si protégé
    if currently_protected and not verify_bearer(auth_header):
        return 401, {"error": "Jeton Bearer invalide ou manquant."}

    if act == "disable":
        _write_encrypted(AUTH_PATH, {
            "enabled": False,
            "token": "",
            "updated_at": datetime.now(timezone.utc).isoformat(),
        })
        return 200, auth_status()

    # rotate
    clean = (token or "").strip()
    if len(clean) < 16:
        return 400, {"error": "Le nouveau jeton Bearer doit contenir au moins 16 caractères."}
    _write_encrypted(AUTH_PATH, {
        "enabled": True,
        "token": clean,
        "updated_at": datetime.now(timezone.utc).isoformat(),
    })
    return 200, auth_status()


# --- Clés API transporteurs optionnelles (La Poste / 17TRACK) ---

def _load_api_keys() -> dict:
    return _read_encrypted(API_KEYS_PATH)


def get_laposte_key() -> str:
    val = str(_load_api_keys().get("laposte_key") or "").strip()
    return val or os.environ.get("LAPOSTE_API_KEY", "").strip()


def get_track17_key() -> str:
    val = str(_load_api_keys().get("track17_key") or "").strip()
    return val or os.environ.get("TRACK17_API_KEY", "").strip()


def keys_status() -> dict:
    return {
        "laposte_configured": bool(get_laposte_key()),
        "track17_configured": bool(get_track17_key()),
    }


def set_api_keys(laposte_key: Optional[str] = None, track17_key: Optional[str] = None) -> dict:
    with _sec_lock, _file_flock(API_KEYS_PATH + ".lock"):
        data = _read_encrypted(API_KEYS_PATH)
        if laposte_key is not None:
            data["laposte_key"] = str(laposte_key).strip()
        if track17_key is not None:
            data["track17_key"] = str(track17_key).strip()
        data["updated_at"] = datetime.now(timezone.utc).isoformat()
        raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
        enc = _get_fernet().encrypt(raw)
        _atomic_write_bytes(API_KEYS_PATH, enc, mode=0o600)
    return keys_status()
