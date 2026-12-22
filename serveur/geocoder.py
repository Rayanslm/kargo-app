"""Géocodage Nominatim/OpenStreetMap avec cache persistant, TTL d'échec et rate-limit 1 req/s."""
from __future__ import annotations
import json
import os
import re
import threading
import time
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

# Triés par longueur décroissante et matchés sur frontières de mots pour éviter les faux positifs (ex: Venice ≠ Nice, retours ≠ Tours)
_HUB_PATTERNS: list[tuple[re.Pattern[str], tuple[float, float]]] = [
    (re.compile(rf"(?<!\w){re.escape(hub)}(?!\w)", re.IGNORECASE), coords)
    for hub, coords in sorted(KNOWN_HUBS.items(), key=lambda kv: -len(kv[0]))
]

_lock = threading.Lock()
_last_req = 0.0
_cache: dict[str, list[float]] = {}
_negative_cache: dict[str, float] = {}  # key -> timestamp d'expiration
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


def _save_cache() -> None:
    try:
        os.makedirs(os.path.dirname(CACHE_PATH), exist_ok=True)
        tmp = CACHE_PATH + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(_cache, f, ensure_ascii=False)
        os.replace(tmp, CACHE_PATH)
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


def _match_known_hub(key: str) -> Optional[tuple[float, float]]:
    if key in KNOWN_HUBS:
        return KNOWN_HUBS[key]
    for rx, coords in _HUB_PATTERNS:
        if rx.search(key):
            return coords
    return None


def geocode(place: str) -> Optional[tuple[float, float]]:
    if not place or len(place.strip()) < 2:
        return None
    cleaned = _clean_place(place)
    if len(cleaned) < 2:
        cleaned = place.strip()
    key = cleaned.lower()

    hub_coords = _match_known_hub(key)
    if hub_coords is not None:
        return hub_coords

    now = time.time()
    wait_seconds = 0.0
    with _lock:
        _load_cache()
        val = _cache.get(key)
        if val and len(val) == 2:
            return (float(val[0]), float(val[1]))

        exp = _negative_cache.get(key)
        if exp is not None:
            if now < exp:
                return None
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
            params={"q": cleaned, "format": "jsonv2", "limit": 1},
            timeout=6,
        )
        if resp.status_code == 200:
            items = resp.json()
            if items and isinstance(items, list):
                lat = float(items[0]["lat"])
                lon = float(items[0]["lon"])
                result = (round(lat, 5), round(lon, 5))
            else:
                should_cache_neg = True
        elif resp.status_code in (429, 503, 500, 502, 504):
            # Erreur transitoire : TTL court de 10 min, jamais en cache disque permanent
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

    return result
