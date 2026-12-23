"""Géocodage Nominatim/OpenStreetMap haute précision (priorité adresse exacte pour points relais) + hubs logistiques."""
from __future__ import annotations
import fcntl
import json
import os
import re
import tempfile
import threading
import time
from contextlib import contextmanager
from typing import Optional
import requests

CACHE_PATH = os.environ.get("KARGO_GEOCODE_CACHE", "/var/lib/kargo-server/geocode_cache.json")
USER_AGENT = "KargoTracker/1.1 (personal-selfhosted-parcel-tracker)"
FAILURE_TTL_SECONDS = 600  # 10 min

KNOWN_HUBS: dict[str, tuple[float, float]] = {
    "paris": (48.8566, 2.3522),
    "roissy": (49.0097, 2.5479),
    "roissy cdg": (49.0097, 2.5479),
    "roissy-en-france": (49.0040, 2.5177),
    "charleroi": (50.4108, 4.4446),
    "liege": (50.6326, 5.5797),
    "liège": (50.6326, 5.5797),
    "lyon": (45.7640, 4.8357),
    "marseille": (43.2965, 5.3698),
    "toulouse": (43.6047, 1.4442),
    "bordeaux": (44.8378, -0.5792),
    "lille": (50.6292, 3.0573),
    "nantes": (47.2184, -1.5536),
    "strasbourg": (48.5734, 7.7521),
    "nice": (43.7102, 7.2620),
    "rennes": (48.1173, -1.6778),
    "montpellier": (43.6108, 3.8767),
    "reims": (49.2583, 4.0317),
    "grenoble": (45.1885, 5.7245),
    "dijon": (47.3220, 5.0415),
    "orléans": (47.9029, 1.9093),
    "orleans": (47.9029, 1.9093),
    "tours": (47.3941, 0.6848),
    "clermont-ferrand": (45.7772, 3.0870),
    "gennevilliers": (48.9333, 2.3000),
    "chilly-mazarin": (48.7042, 2.3133),
    "corbas": (45.6679, 4.9016),
    "moissy-cramayel": (48.6275, 2.5936),
    "sénart": (48.6275, 2.5936),
    "senart": (48.6275, 2.5936),
    "cavaillon": (43.8376, 5.0372),
    "le havre": (49.4944, 0.1079),
    "shenzhen": (22.5431, 114.0579),
    "guangzhou": (23.1291, 113.2644),
    "shanghai": (31.2304, 121.4737),
    "hangzhou": (30.2741, 120.1551),
    "beijing": (39.9042, 116.4074),
    "hong kong": (22.3193, 114.1694),
    "yiwu": (29.3068, 120.0750),
    "dongguan": (23.0207, 113.7518),
    "zhengzhou": (34.7466, 113.6253),
    "amsterdam": (52.3676, 4.9041),
    "schiphol": (52.3105, 4.7683),
    "brussels": (50.8503, 4.3517),
    "bruxelles": (50.8503, 4.3517),
    "london": (51.5074, -0.1278),
    "londres": (51.5074, -0.1278),
    "frankfurt": (50.1109, 8.6821),
    "francfort": (50.1109, 8.6821),
    "leipzig": (51.3397, 12.3731),
    "cologne": (50.9375, 6.9603),
    "köln": (50.9375, 6.9603),
    "madrid": (40.4168, -3.7038),
    "barcelona": (41.3874, 2.1686),
    "barcelone": (41.3874, 2.1686),
    "milan": (45.4642, 9.1900),
    "milano": (45.4642, 9.1900),
    "memphis": (35.1495, -90.0490),
    "louisville": (38.2527, -85.7585),
    "new york": (40.7128, -74.0060),
    "chicago": (41.8781, -87.6298),
    "los angeles": (34.0522, -118.2437),
}

_HUB_PATTERNS: list[tuple[re.Pattern[str], tuple[float, float]]] = [
    (re.compile(rf"(?<!\w){re.escape(hub)}(?!\w)", re.IGNORECASE), coords)
    for hub, coords in sorted(KNOWN_HUBS.items(), key=lambda kv: -len(kv[0]))
]

_STREET_ADDRESS_RX = re.compile(
    r"(?<!\w)(?:rue|avenue|av\.?|boulevard|bd\.?|place|all[eé]e|chemin|impasse|route|cours|square|quai|passage|faubourg|street|road|str\.?|\d{5})(?!\w)",
    re.IGNORECASE,
)

_lock = threading.Lock()
_last_req = 0.0
_cache: dict[str, list[float]] = {}
_negative_cache: dict[str, float] = {}
_loaded = False
_session = requests.Session()
_session.headers.update({"User-Agent": USER_AGENT, "Accept-Language": "fr,en"})


def _load_cache() -> None:
    global _loaded, _cache
    if _loaded:
        return
    _loaded = True
    try:
        if os.path.exists(CACHE_PATH):
            with open(CACHE_PATH, "r", encoding="utf-8") as f:
                data = json.load(f)
                if isinstance(data, dict):
                    _cache = {
                        k: v for k, v in data.items()
                        if isinstance(v, list) and len(v) == 2
                        and isinstance(v[0], (int, float))
                        and isinstance(v[1], (int, float))
                    }
    except Exception:
        _cache = {}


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


def _save_cache() -> None:
    try:
        parent = os.path.dirname(os.path.abspath(CACHE_PATH)) or "."
        os.makedirs(parent, exist_ok=True)
        with _file_flock(CACHE_PATH + ".lock"):
            merged = {}
            if os.path.exists(CACHE_PATH):
                try:
                    with open(CACHE_PATH, "r", encoding="utf-8") as rf:
                        disk = json.load(rf)
                    if isinstance(disk, dict):
                        merged.update(disk)
                except Exception:
                    pass
            merged.update(_cache)
            raw = json.dumps(merged, ensure_ascii=False).encode("utf-8")
            tmp_path = None
            try:
                with tempfile.NamedTemporaryFile(dir=parent, prefix=".tmp-", delete=False) as tf:
                    tmp_path = tf.name
                    tf.write(raw)
                    tf.flush()
                    os.fsync(tf.fileno())
                os.chmod(tmp_path, 0o644)
                os.replace(tmp_path, CACHE_PATH)
                tmp_path = None
            finally:
                if tmp_path and os.path.exists(tmp_path):
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass
    except Exception:
        pass


def _clean_place(place: str) -> str:
    s = (place or "").strip()
    s = re.sub(
        r"\b(HUB|PDC|PIC|PPDC|PFC|PLATEFORME|CENTRE DE TRI|AGENCE|DEPOT|DÉPÔT|FACILITY|SORTING CENTER|LOGISTICS)\b",
        " ",
        s,
        flags=re.IGNORECASE,
    )
    s = re.sub(r"\s+", " ", s).strip(" ,.-/")
    return s


def _strip_relay_prefix(place: str) -> str:
    s = re.sub(
        r"^(?:point\s+relais|relais\s+pickup|amazon\s+locker|vinted\s+go\s+locker|locker\s+inpost|locker|consigne|bureau\s+de\s+poste|mondial\s+relay)\s*[:\-]?\s*",
        "",
        place.strip(),
        flags=re.IGNORECASE,
    )
    return s.strip(" ,.-/")


def _looks_like_street_address(text: str) -> bool:
    return bool(_STREET_ADDRESS_RX.search(text or ""))


def _match_known_hub(key: str) -> Optional[tuple[float, float]]:
    if key in KNOWN_HUBS:
        return KNOWN_HUBS[key]
    for rx, coords in _HUB_PATTERNS:
        if rx.search(key):
            return coords
    return None


def _nominatim_lookup(query: str) -> tuple[Optional[tuple[float, float]], bool]:
    key = query.lower().strip()
    now = time.time()
    wait_seconds = 0.0
    with _lock:
        _load_cache()
        val = _cache.get(key)
        if val and len(val) == 2:
            return (float(val[0]), float(val[1])), False

        exp = _negative_cache.get(key)
        if exp is not None:
            if now < exp:
                return None, False
            _negative_cache.pop(key, None)

        global _last_req
        scheduled = max(now, _last_req + 1.05)
        wait_seconds = scheduled - now
        _last_req = scheduled

    if wait_seconds > 0:
        time.sleep(wait_seconds)

    result: Optional[tuple[float, float]] = None
    should_cache_neg = False
    try:
        resp = _session.get(
            "https://nominatim.openstreetmap.org/search",
            params={"q": query, "format": "jsonv2", "limit": 1},
            timeout=6,
        )
        if resp.status_code == 200:
            items = resp.json()
            if items and isinstance(items, list):
                lat = float(items[0]["lat"])
                lon = float(items[0]["lon"])
                result = (round(lat, 6), round(lon, 6))
            else:
                should_cache_neg = True
        else:
            should_cache_neg = True
    except Exception:
        should_cache_neg = True

    with _lock:
        if result is not None:
            _cache[key] = [result[0], result[1]]
            _negative_cache.pop(key, None)
            _save_cache()
        elif should_cache_neg:
            _negative_cache[key] = time.time() + FAILURE_TTL_SECONDS

    return result, should_cache_neg


def geocode(place: str, exact: bool = False) -> Optional[tuple[float, float]]:
    """Géocode un lieu ou une adresse précise (point relais / locker).

    Si exact=True ou si le texte contient une rue/code postal, Nominatim est interrogé
    en priorité afin d'épingler la position exacte plutôt que le centre-ville générique.
    """
    if not place or len(place.strip()) < 2:
        return None
    cleaned = _clean_place(place)
    if len(cleaned) < 2:
        cleaned = place.strip()
    key = cleaned.lower()

    prefer_exact = exact or _looks_like_street_address(cleaned)

    if not prefer_exact:
        hub_coords = _match_known_hub(key)
        if hub_coords is not None:
            return hub_coords

    coords, _ = _nominatim_lookup(cleaned)
    if coords is not None:
        return coords

    stripped = _strip_relay_prefix(cleaned)
    if stripped and stripped.lower() != key and len(stripped) >= 4:
        coords, _ = _nominatim_lookup(stripped)
        if coords is not None:
            return coords

    if prefer_exact:
        m_addr = re.search(
            r"(\d{1,4}[A-Za-z]?\s+(?:bis|ter\s+)?(?:rue|avenue|av\.?|boulevard|bd\.?|place|all[eé]e|chemin|impasse|route|cours|square|quai|passage)[^;|\n]{4,80})",
            cleaned,
            re.IGNORECASE,
        )
        if m_addr and m_addr.group(1).lower() != key:
            coords, _ = _nominatim_lookup(m_addr.group(1).strip())
            if coords is not None:
                return coords

    hub_coords = _match_known_hub(key)
    if hub_coords is not None:
        return hub_coords

    return None
