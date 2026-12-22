"""Synchronisation multi-appareils iPhone <-> iPad avec fusion par derniereMaj et tombstones."""
from __future__ import annotations
import json
import os
import threading
from datetime import datetime, timezone
from typing import Optional

SYNC_PATH = os.environ.get("KARGO_SYNC_STORE", "/var/lib/kargo-server/parcels_sync.json")
_lock = threading.Lock()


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
        if not isinstance(data, dict):
            return {"parcels": [], "deleted_ids": {}, "updated_at": None}
        parcels = data.get("parcels") if isinstance(data.get("parcels"), list) else []
        deleted = data.get("deleted_ids") if isinstance(data.get("deleted_ids"), dict) else {}
        return {
            "parcels": parcels,
            "deleted_ids": {str(k).upper(): str(v) for k, v in deleted.items() if k and v},
            "updated_at": data.get("updated_at"),
        }
    except Exception:
        return {"parcels": [], "deleted_ids": {}, "updated_at": None}


def _save_unlocked(state: dict) -> None:
    os.makedirs(os.path.dirname(SYNC_PATH), exist_ok=True)
    tmp = SYNC_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, ensure_ascii=False, indent=2)
    os.chmod(tmp, 0o600)
    os.replace(tmp, SYNC_PATH)


def get_sync_state() -> dict:
    with _lock:
        return _load_unlocked()


def save_sync_state(parcels: list[dict], deleted_ids: dict[str, str]) -> dict:
    with _lock:
        state = {
            "parcels": parcels,
            "deleted_ids": {str(k).upper(): str(v) for k, v in deleted_ids.items() if k and v},
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }
        _save_unlocked(state)
        return state


def merge_parcels(incoming_parcels: list[dict], incoming_deleted: dict[str, str]) -> dict:
    """Fusionne les colis par UUID selon derniereMaj et applique les tombstones plus récents."""
    with _lock:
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
        return state
