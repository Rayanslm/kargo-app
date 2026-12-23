"""Détection partagée des colis bloqués (passage en douane ou sans mouvement >= 72 h).

Règles alignées avec Shared/BlocageColis.swift :
- Priorité : douane > sans mouvement (un seul état affiché à la fois).
- Seuil douane : 0 h (alerte dès l'entrée en douane, réglable via CUSTOMS_THRESHOLD_HOURS).
- Seuil sans mouvement : 72 h depuis le dernier événement transporteur valide (jamais derniereMaj).
- Exclusions : livrés, archivés, prêts au retrait (relais/code), commandés (étiquette non remise),
  et colis sans événement ou à date invalide (avant l'an 2000).
- Douane : ignore les libellés de sortie/libération (dédouané, libéré, customs cleared, etc.).
- Épisodes :
  - douane : un seul épisode par séjour continu en douane (clé fixe "douane", réarmé dès sortie).
  - sans mouvement : clé basée sur le timestamp du dernier événement valide ("stagnation|<ts>"),
    réarmé dès l'arrivée d'un nouvel événement.
"""
from __future__ import annotations

import re
import unicodedata
from datetime import datetime, timezone
from typing import Any, Optional

CUSTOMS_THRESHOLD_HOURS: float = 0.0
STAGNATION_THRESHOLD_HOURS: float = 72.0

_MIN_VALID_YEAR = 2000

_CUSTOMS_NEGATED_CLEARED_MARKERS = (
    "non dedouane", "non dedouanee", "non dedouanes", "non dedouanees",
    "pas dedouane", "pas dedouanee", "pas encore dedouane", "pas encore dedouanee",
    "echec dedouanement", "echec du dedouanement", "dedouanement echoue",
    "dedouanement refuse", "refuse par la douane", "refusee par la douane",
    "not cleared", "not yet cleared", "uncleared",
    "customs clearance failed", "import customs clearance failed", "failed customs",
)

_CUSTOMS_EXPORT_MARKERS = (
    "export customs", "dedouanement export", "douane export",
    "douane d export", "douane a l export", "douane exportation",
)

_CUSTOMS_PAID_MARKERS = (
    "droits de douane payes", "droits de douane paye", "droits de douane regles", "droits de douane acquittes",
    "frais de douane payes", "frais de douane regles", "frais de douane acquittes",
    "taxes douanieres payees", "taxes douanieres reglees", "taxes douanieres acquittees",
    "customs duty paid", "customs duties paid", "customs fee paid", "customs fees paid",
    "duty paid", "duties paid", "import duty paid", "import duties paid",
)

_CUSTOMS_CLEARED_MARKERS = (
    "dedouane", "dedouanee", "dedouanes", "dedouanees",
    "dedouanement termine", "dedouanement effectue", "dedouanement acheve",
    "dedouanement reussi", "dedouanement import termine", "dedouanement export termine",
    "libere par la douane", "libere de douane", "liberee par la douane", "liberee de douane",
    "sorti de douane", "sortie de douane", "quitte la douane",
    "valide par la douane", "passe la douane", "passage en douane termine", "controle douanier termine",
    "customs cleared", "cleared customs", "cleared import customs", "cleared export customs",
    "customs clearance completed", "customs clearance complete",
    "import customs clearance completed", "export customs clearance completed",
    "released from customs", "released by customs", "customs released", "customs release",
    "passed customs", "out of customs",
)

_CUSTOMS_HOLD_MARKERS = (
    "retenu en douane", "retenue en douane", "retenu par la douane", "retenue par la douane",
    "bloque en douane", "bloquee en douane", "blocage douane", "blocage douanier",
    "en attente de dedouanement", "attente de dedouanement",
    "dedouanement en cours", "en cours de dedouanement",
    "dedouanement bloque", "dedouanement en attente",
    "arrive en douane", "arrivee en douane", "arrive a la douane", "arrivee a la douane",
    "entree en douane", "entre en douane",
    "controle douanier", "inspection douaniere", "verification douaniere",
    "droits de douane", "frais de douane", "taxes douanieres",
    "documents douaniers", "justificatif douanier", "incident douanier",
    "saisi par la douane", "retenue douaniere", "en douane",
    "presentation en douane", "presente en douane", "formalites douanieres",
    "held in customs", "held by customs", "held at customs",
    "customs hold", "import customs hold", "stuck in customs",
    "detained by customs", "detained at customs", "awaiting customs", "pending customs",
    "customs inspection", "import customs inspection", "customs examination",
    "customs delay", "delayed in customs", "delayed at customs",
    "customs duty", "customs fee", "customs documents", "customs exception",
    "clearance delay", "retained by customs", "seized by customs",
    "in customs", "at customs", "arrived at customs", "arrived in customs", "entered customs",
    "customs clearance delay", "import customs clearance started", "customs clearance started",
    "customs clearance in progress", "import customs clearance in progress",
)

_READY_FOR_PICKUP_MARKERS = (
    "disponible en point relais",
    "disponible au point relais",
    "pret pour le retrait",
    "pret au retrait",
    "en attente de retrait",
    "mis a disposition",
    "disponible en relais",
    "disponible dans votre relais",
    "disponible en locker",
    "disponible en consigne",
    "ready for pickup",
    "available for pickup",
    "awaiting collection",
    "ready for collection",
    "waiting for pickup",
)


def _normalize_text(text: str) -> str:
    if not text:
        return ""
    nfd = unicodedata.normalize("NFD", text.lower())
    stripped = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    cleaned = re.sub(r"[^a-z0-9]+", " ", stripped)
    return " ".join(cleaned.split())


def _contains_phrase(norm_text: str, phrase: str) -> bool:
    if not norm_text or not phrase:
        return False
    return f" {phrase} " in f" {norm_text} "


def parse_event_date(raw: Any) -> Optional[datetime]:
    """Parse une date d'événement en datetime UTC. Renvoie None si absente ou invalide (< an 2000)."""
    if isinstance(raw, datetime):
        dt = raw if raw.tzinfo is not None else raw.replace(tzinfo=timezone.utc)
        dt = dt.astimezone(timezone.utc)
        return dt if dt.year >= _MIN_VALID_YEAR else None
    if not isinstance(raw, str):
        return None
    s = raw.strip()
    if not s:
        return None
    candidates = [s]
    if s.endswith("Z"):
        candidates.insert(0, s[:-1] + "+00:00")
    for cand in candidates:
        try:
            dt = datetime.fromisoformat(cand)
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            dt = dt.astimezone(timezone.utc)
            if dt.year >= _MIN_VALID_YEAR:
                return dt
            return None
        except ValueError:
            pass
    for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%d"):
        try:
            dt = datetime.strptime(s, fmt).replace(tzinfo=timezone.utc)
            return dt if dt.year >= _MIN_VALID_YEAR else None
        except ValueError:
            continue
    return None


def _event_text(ev: dict) -> str:
    parts = [
        str(ev.get("titre") or ev.get("title") or ""),
        str(ev.get("detail") or ev.get("description") or ""),
        str(ev.get("lieu") or ev.get("location") or ""),
    ]
    return _normalize_text(" ".join(p for p in parts if p))


def is_customs_cleared_text(text: str) -> bool:
    norm = _normalize_text(text)
    if not norm:
        return False
    if any(_contains_phrase(norm, m) for m in _CUSTOMS_NEGATED_CLEARED_MARKERS):
        return False
    return any(_contains_phrase(norm, m) for m in _CUSTOMS_CLEARED_MARKERS)


def is_customs_hold_text(text: str) -> bool:
    norm = _normalize_text(text)
    if not norm:
        return False
    if any(_contains_phrase(norm, m) for m in _CUSTOMS_NEGATED_CLEARED_MARKERS):
        return True
    if any(_contains_phrase(norm, m) for m in _CUSTOMS_EXPORT_MARKERS):
        return False
    if any(_contains_phrase(norm, m) for m in _CUSTOMS_PAID_MARKERS):
        return False
    if any(_contains_phrase(norm, m) for m in _CUSTOMS_CLEARED_MARKERS):
        return False
    return any(_contains_phrase(norm, m) for m in _CUSTOMS_HOLD_MARKERS)


def _is_ready_for_pickup(parcel: dict, latest_event: Optional[dict]) -> bool:
    pin = str(parcel.get("codeRetrait") or parcel.get("pickup_code") or "").strip()
    if pin:
        return True
    status = str(parcel.get("statut") or parcel.get("status") or "").strip().lower()
    note_relais = str(parcel.get("noteRelais") or parcel.get("pickup_location") or "").strip()
    if status == "out_for_delivery" and note_relais:
        return True
    if latest_event is not None:
        txt = _event_text(latest_event)
        if any(m in txt for m in _READY_FOR_PICKUP_MARKERS):
            return True
    return False


def _extract_valid_events(parcel: dict) -> list[tuple[datetime, dict]]:
    raw_events = parcel.get("etapes")
    if not isinstance(raw_events, list):
        raw_events = parcel.get("events")
    if not isinstance(raw_events, list):
        return []
    valid: list[tuple[datetime, dict]] = []
    for ev in raw_events:
        if not isinstance(ev, dict):
            continue
        dt = parse_event_date(ev.get("date"))
        if dt is None:
            continue
        valid.append((dt, ev))
    valid.sort(key=lambda pair: pair[0], reverse=True)
    return valid


def detect_blocking(
    parcel: dict,
    now: Optional[datetime] = None,
    *,
    allow_stagnation: bool = True,
    exclude_demo: bool = False,
) -> Optional[dict]:
    """Détecte si un colis est en douane ou sans mouvement >= 72 h.

    Retourne None si non bloqué ou exclu, sinon un dictionnaire :
      - reason: "customs" | "stagnation"
      - episode_key: clé d'épisode pour déduplication
      - stuck_seconds: int
      - stuck_days: int
      - latest_event_date: ISO UTC str
      - entry_date: ISO UTC str (pour douane : début du séjour continu en douane)
      - latest_event_title: str
      - location: str
    """
    if not isinstance(parcel, dict):
        return None
    if exclude_demo and bool(parcel.get("estDemo")):
        return None
    if bool(parcel.get("archive")):
        return None

    status = str(parcel.get("statut") or parcel.get("status") or "").strip().lower()
    if status in ("delivered", "ordered"):
        return None

    valid_events = _extract_valid_events(parcel)
    if not valid_events:
        return None

    latest_dt, latest_ev = valid_events[0]
    if _is_ready_for_pickup(parcel, latest_ev):
        return None

    ref_now = now if now is not None else datetime.now(timezone.utc)
    if ref_now.tzinfo is None:
        ref_now = ref_now.replace(tzinfo=timezone.utc)
    else:
        ref_now = ref_now.astimezone(timezone.utc)

    latest_text = _event_text(latest_ev)
    latest_title = str(latest_ev.get("titre") or latest_ev.get("title") or "").strip()
    latest_loc = str(
        latest_ev.get("lieu")
        or latest_ev.get("location")
        or parcel.get("lieuActuel")
        or parcel.get("current_location")
        or ""
    ).strip()

    # 1. Priorité au passage en douane
    if is_customs_hold_text(latest_text):
        # Remonter tant que les étapes contiguës concernent le même séjour en douane
        entry_dt = latest_dt
        for dt, ev in valid_events[1:]:
            if is_customs_hold_text(_event_text(ev)):
                entry_dt = dt
            else:
                break
        age_sec = max(0, int((ref_now - entry_dt).total_seconds()))
        if age_sec >= int(CUSTOMS_THRESHOLD_HOURS * 3600):
            return {
                "reason": "customs",
                "episode_key": "douane",
                "stuck_seconds": age_sec,
                "stuck_days": age_sec // 86400,
                "latest_event_date": latest_dt.isoformat().replace("+00:00", "Z"),
                "entry_date": entry_dt.isoformat().replace("+00:00", "Z"),
                "latest_event_title": latest_title,
                "location": latest_loc,
            }
        return None

    # 2. Sans mouvement >= 72 h depuis le dernier événement transporteur
    if not allow_stagnation:
        return None
    age_sec = max(0, int((ref_now - latest_dt).total_seconds()))
    if age_sec >= int(STAGNATION_THRESHOLD_HOURS * 3600):
        ts_key = int(latest_dt.timestamp())
        return {
            "reason": "stagnation",
            "episode_key": f"stagnation|{ts_key}",
            "stuck_seconds": age_sec,
            "stuck_days": max(3, age_sec // 86400),
            "latest_event_date": latest_dt.isoformat().replace("+00:00", "Z"),
            "entry_date": latest_dt.isoformat().replace("+00:00", "Z"),
            "latest_event_title": latest_title,
            "location": latest_loc,
        }

    return None


def format_blocking_notification(parcel_name: str, info: dict) -> tuple[str, str]:
    """Formate (title, body) sans code PIN ni mention « bloqué » non justifiée."""
    name = (parcel_name or "Colis").strip()
    if info.get("reason") == "customs":
        return (
            "Colis en douane",
            f"{name} est en douane. Vérifie si une démarche est demandée.",
        )
    days = max(3, int(info.get("stuck_days") or 3))
    return (
        "Colis sans mouvement",
        f"{name} n'a pas bougé depuis {days} jours.",
    )
