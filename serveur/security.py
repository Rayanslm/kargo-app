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
_sec_lock = threading.Lock()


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


# --- Jetons par appareil (rôle lecture seule pour Apple TV) & Jumelage sans saisie ---
import secrets
import time

DEVICES_PATH = os.environ.get("KARGO_DEVICES_STORE", "/var/lib/kargo-server/devices.enc")
_PAIR_TTL_SECONDS = 300
_PAIR_MAX_SESSIONS = 16
_PAIR_MAX_FAILED_ATTEMPTS = 5
_pair_lock = threading.Lock()
_pair_sessions: dict[str, dict] = {}
_pair_rate_window: list[float] = []


def _cleanup_pair_sessions(now: Optional[float] = None) -> None:
    t = now if now is not None else time.time()
    expired = [pid for pid, s in _pair_sessions.items() if s.get("expires_at", 0) <= t]
    for pid in expired:
        _pair_sessions.pop(pid, None)


def _load_devices_strict() -> Optional[dict]:
    return _read_encrypted_strict(DEVICES_PATH)


def _save_devices(devices: dict) -> None:
    _write_encrypted(DEVICES_PATH, devices)


def verify_bearer_role(auth_header: Optional[str]) -> Optional[str]:
    """Retourne 'admin', 'readonly', ou None (refusé). Si la protection est désactivée, retourne 'admin'."""
    data = _load_auth_strict()
    if data is None:
        return None
    expected = str(data["token"]) if (data.get("enabled") and data.get("token")) else None
    if not expected:
        return "admin"
    provided = extract_bearer(auth_header)
    if not provided:
        return None
    if hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8")):
        return "admin"

    devices = _load_devices_strict()
    if not isinstance(devices, dict):
        return None
    for dev in devices.get("devices", {}).values():
        if dev.get("revoked"):
            continue
        tok = str(dev.get("token") or "")
        if tok and hmac.compare_digest(provided.encode("utf-8"), tok.encode("utf-8")):
            return str(dev.get("role") or "readonly")
    return None


def start_device_pairing(device_name: str = "Apple TV") -> tuple[int, dict]:
    now = time.time()
    with _pair_lock:
        _cleanup_pair_sessions(now)
        _pair_rate_window[:] = [ts for ts in _pair_rate_window if now - ts < 60.0]
        if len(_pair_rate_window) >= 12:
            return 429, {"error": "Trop de demandes de jumelage. Réessayez dans une minute."}
        _pair_rate_window.append(now)

        if len(_pair_sessions) >= _PAIR_MAX_SESSIONS:
            oldest_id = min(_pair_sessions, key=lambda k: _pair_sessions[k]["created_at"])
            _pair_sessions.pop(oldest_id, None)

        pair_id = secrets.token_urlsafe(12)
        code = f"{secrets.randbelow(1_000_000):06d}"
        device_secret = secrets.token_urlsafe(32)
        clean_name = (device_name or "Apple TV").strip()[:60] or "Apple TV"

        _pair_sessions[pair_id] = {
            "id": pair_id,
            "code": code,
            "device_secret": device_secret,
            "device_name": clean_name,
            "status": "pending",
            "token": None,
            "role": "readonly",
            "created_at": now,
            "expires_at": now + _PAIR_TTL_SECONDS,
            "failed_attempts": 0,
        }
        return 200, {
            "id": pair_id,
            "code": code,
            "device_secret": device_secret,
            "expires_in": _PAIR_TTL_SECONDS,
        }


def poll_device_pairing(pair_id: str, device_secret: str) -> tuple[int, dict]:
    pid = (pair_id or "").strip()
    sec = (device_secret or "").strip()
    if not pid or not sec:
        return 400, {"error": "id et device_secret requis."}

    now = time.time()
    with _pair_lock:
        _cleanup_pair_sessions(now)
        sess = _pair_sessions.get(pid)
        if not sess:
            return 200, {"status": "expired"}
        if not hmac.compare_digest(sec.encode("utf-8"), str(sess["device_secret"]).encode("utf-8")):
            return 403, {"error": "Secret appareil invalide."}

        if sess["status"] == "approved" and sess.get("token"):
            token = sess["token"]
            role = sess.get("role", "readonly")
            # Remise unique du jeton : suppression immédiate de la session
            _pair_sessions.pop(pid, None)
            return 200, {"status": "approved", "token": token, "role": role}

        return 200, {"status": sess["status"]}


def approve_device_pairing(
    auth_header: Optional[str],
    pair_id: Optional[str] = None,
    code: Optional[str] = None,
    device_name: Optional[str] = None,
) -> tuple[int, dict]:
    if verify_bearer_role(auth_header) != "admin":
        return 403, {"error": "Un jeton administrateur est requis pour autoriser un Apple TV."}

    pid = (pair_id or "").strip()
    clean_code = "".join(ch for ch in (code or "") if ch.isdigit())
    if not pid and not clean_code:
        return 400, {"error": "id ou code requis."}

    now = time.time()
    with _pair_lock:
        _cleanup_pair_sessions(now)
        sess = None
        if pid:
            sess = _pair_sessions.get(pid)
            if sess and clean_code and not hmac.compare_digest(clean_code, sess["code"]):
                sess["failed_attempts"] = sess.get("failed_attempts", 0) + 1
                if sess["failed_attempts"] >= _PAIR_MAX_FAILED_ATTEMPTS:
                    _pair_sessions.pop(pid, None)
                    return 429, {"error": "Trop de tentatives invalides. Code annulé."}
                return 400, {"error": "Code de jumelage incorrect."}
        else:
            for candidate in list(_pair_sessions.values()):
                if candidate["status"] == "pending" and hmac.compare_digest(clean_code, candidate["code"]):
                    sess = candidate
                    break
            if sess is None:
                # Incrémenter le compteur d'échecs sur les sessions actives pour limiter le brute-force
                for k, candidate in list(_pair_sessions.items()):
                    if candidate["status"] == "pending":
                        candidate["failed_attempts"] = candidate.get("failed_attempts", 0) + 1
                        if candidate["failed_attempts"] >= _PAIR_MAX_FAILED_ATTEMPTS:
                            _pair_sessions.pop(k, None)
                return 404, {"error": "Code de jumelage inconnu ou expiré."}

        if not sess or sess["status"] != "pending":
            return 404, {"error": "Session de jumelage introuvable ou déjà utilisée."}

        devices = _load_devices_strict()
        if devices is None:
            return 503, {"error": "Magasin appareils illisible."}
        dev_map = devices.setdefault("devices", {})

        device_id = secrets.token_hex(8)
        readonly_token = "kargo_ro_" + secrets.token_urlsafe(32)
        final_name = (device_name or sess.get("device_name") or "Apple TV").strip()[:60] or "Apple TV"

        dev_map[device_id] = {
            "id": device_id,
            "name": final_name,
            "role": "readonly",
            "token": readonly_token,
            "created_at": datetime.now(timezone.utc).isoformat(),
            "revoked": False,
        }
        _save_devices(devices)

        sess["status"] = "approved"
        sess["token"] = readonly_token
        sess["device_id"] = device_id
        return 200, {
            "approved": True,
            "device": {
                "id": device_id,
                "name": final_name,
                "role": "readonly",
            },
        }


def list_devices(auth_header: Optional[str]) -> tuple[int, dict]:
    if verify_bearer_role(auth_header) != "admin":
        return 403, {"error": "Accès administrateur requis."}
    devices = _load_devices_strict()
    if devices is None:
        return 503, {"error": "Magasin appareils illisible."}
    items = [
        {
            "id": d["id"],
            "name": d.get("name", "Apple TV"),
            "role": d.get("role", "readonly"),
            "created_at": d.get("created_at"),
            "revoked": bool(d.get("revoked", False)),
        }
        for d in devices.get("devices", {}).values()
    ]
    return 200, {"devices": items}


def revoke_device(device_id: str, auth_header: Optional[str]) -> tuple[int, dict]:
    if verify_bearer_role(auth_header) != "admin":
        return 403, {"error": "Accès administrateur requis."}
    devices = _load_devices_strict()
    if devices is None:
        return 503, {"error": "Magasin appareils illisible."}
    dev_map = devices.get("devices", {})
    dev = dev_map.get(device_id)
    if not dev:
        return 404, {"error": "Appareil introuvable."}
    dev["revoked"] = True
    dev["token"] = ""
    dev["revoked_at"] = datetime.now(timezone.utc).isoformat()
    _save_devices(devices)
    return 200, {"revoked": True, "id": device_id}
