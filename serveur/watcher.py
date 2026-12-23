#!/usr/bin/env python3
"""Surveillance périodique Kargo (15 min) : vérifie les colis actifs + Gmail et envoie des alertes push (ntfy / webhook)."""
from __future__ import annotations
import fcntl
import json
import os
import sys
import tempfile
import threading
import uuid
from contextlib import contextmanager
from datetime import datetime, timezone
from typing import Callable, Optional
from urllib.parse import urlparse
import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gmail_sync import gmail_status, sync_gmail
from sync_store import get_sync_state
from blocking import detect_blocking, format_blocking_notification

CONFIG_PATH = os.environ.get("KARGO_WATCHER_CONFIG", "/var/lib/kargo-server/watcher_config.json")
STATE_PATH = os.environ.get("KARGO_WATCHER_STATE", "/var/lib/kargo-server/watcher_state.json")

_lock = threading.Lock()

DEFAULT_CONFIG = {
    "enabled": False,
    "ntfy_url": "",
    "webhook_url": "",
    "check_gmail": True,
    "check_parcels": True,
}

STATUS_LABELS_FR = {
    "ordered": "Commandé",
    "shipped": "Expédié",
    "in_transit": "En transit",
    "out_for_delivery": "En livraison / Relais",
    "delivered": "Livré",
    "exception": "Incident",
}


def _read_json(path: str, fallback: dict) -> dict:
    if not os.path.exists(path):
        return dict(fallback)
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else dict(fallback)
    except Exception:
        return dict(fallback)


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


def _write_json(path: str, data: dict) -> None:
    parent = os.path.dirname(os.path.abspath(path)) or "."
    os.makedirs(parent, exist_ok=True)
    raw = json.dumps(data, ensure_ascii=False, indent=2).encode("utf-8")
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(dir=parent, prefix=".tmp-", delete=False) as tf:
            tmp_path = tf.name
            tf.write(raw)
            tf.flush()
            os.fsync(tf.fileno())
        os.chmod(tmp_path, 0o600)
        os.replace(tmp_path, path)
        tmp_path = None
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass


def get_config() -> dict:
    raw = _read_json(CONFIG_PATH, DEFAULT_CONFIG)
    return {
        "enabled": bool(raw.get("enabled", False)),
        "ntfy_url": str(raw.get("ntfy_url") or "").strip(),
        "webhook_url": str(raw.get("webhook_url") or "").strip(),
        "check_gmail": bool(raw.get("check_gmail", True)),
        "check_parcels": bool(raw.get("check_parcels", True)),
    }


def update_config(payload: dict) -> dict:
    with _lock, _file_flock(CONFIG_PATH + ".lock"):
        cfg = get_config()
        if "enabled" in payload:
            cfg["enabled"] = bool(payload["enabled"])
        if "ntfy_url" in payload:
            url = str(payload["ntfy_url"] or "").strip()
            if url and not url.startswith(("http://", "https://")):
                raise ValueError("L'URL ntfy doit commencer par http:// ou https://")
            cfg["ntfy_url"] = url
        if "webhook_url" in payload:
            url = str(payload["webhook_url"] or "").strip()
            if url and not url.startswith(("http://", "https://")):
                raise ValueError("L'URL webhook doit commencer par http:// ou https://")
            cfg["webhook_url"] = url
        if "check_gmail" in payload:
            cfg["check_gmail"] = bool(payload["check_gmail"])
        if "check_parcels" in payload:
            cfg["check_parcels"] = bool(payload["check_parcels"])
        _write_json(CONFIG_PATH, cfg)
        return get_status()


def _load_state() -> dict:
    return _read_json(STATE_PATH, {
        "parcels": {},
        "gmail_seen": {},
        "last_run": None,
        "last_summary": None,
        "last_error": None,
        "last_alerts_count": 0,
    })


def get_status() -> dict:
    cfg = get_config()
    st = _load_state()
    return {
        **cfg,
        "last_run": st.get("last_run"),
        "last_summary": st.get("last_summary"),
        "last_error": st.get("last_error"),
        "last_alerts_count": int(st.get("last_alerts_count") or 0),
        "tracked_count": len(st.get("parcels") or {}),
    }


def _send_ntfy(ntfy_url: str, title: str, message: str, priority: int = 3, tags: Optional[list[str]] = None) -> bool:
    if not ntfy_url:
        return False
    try:
        parsed = urlparse(ntfy_url)
        topic = parsed.path.strip("/")
        if topic and "/" not in topic and parsed.scheme in ("http", "https"):
            base_url = f"{parsed.scheme}://{parsed.netloc}/"
            payload = {
                "topic": topic,
                "title": title,
                "message": message,
                "priority": priority,
                "tags": tags or ["package"],
            }
            r = requests.post(base_url, json=payload, timeout=10)
            return 200 <= r.status_code < 300
        ascii_title = title.encode("ascii", "ignore").decode("ascii").strip() or "Kargo"
        headers = {
            "Title": ascii_title,
            "Priority": str(priority),
            "Tags": ",".join(tags or ["package"]),
        }
        r = requests.post(ntfy_url, data=message.encode("utf-8"), headers=headers, timeout=10)
        return 200 <= r.status_code < 300
    except Exception:
        return False


def _send_webhook(webhook_url: str, event: str, title: str, message: str, meta: dict) -> bool:
    if not webhook_url:
        return False
    try:
        payload = {
            "source": "kargo-watcher",
            "event": event,
            "title": title,
            "message": message,
            "meta": meta,
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
        r = requests.post(webhook_url, json=payload, timeout=10)
        return 200 <= r.status_code < 300
    except Exception:
        return False


def _dispatch_alert(cfg: dict, event: str, title: str, message: str, priority: int, tags: list[str], meta: dict) -> bool:
    sent_any = False
    if cfg.get("ntfy_url"):
        sent_any = _send_ntfy(cfg["ntfy_url"], title, message, priority=priority, tags=tags) or sent_any
    if cfg.get("webhook_url"):
        sent_any = _send_webhook(cfg["webhook_url"], event, title, message, meta) or sent_any
    return sent_any


def _map_events_to_ios(num: str, raw_events: list[dict]) -> list[dict]:
    mapped: list[dict] = []
    for ev in raw_events[:40]:
        if not isinstance(ev, dict):
            continue
        date_str = str(ev.get("date") or datetime.now(timezone.utc).isoformat()).replace("+00:00", "Z")
        title = str(ev.get("title") or "Mise à jour")[:120]
        desc = str(ev.get("description") or "")[:240]
        loc = str(ev.get("location") or "")[:80]
        st = str(ev.get("status") or "in_transit")
        if st not in STATUS_LABELS_FR:
            st = "in_transit"
        det_id = str(uuid.uuid5(uuid.NAMESPACE_URL, f"kargo:{num}:{date_str}:{title}")).upper()
        item: dict = {
            "id": det_id,
            "date": date_str,
            "titre": title,
            "detail": desc,
            "lieu": loc,
            "statut": st,
        }
        if ev.get("lat") is not None and ev.get("lon") is not None:
            item["latitude"] = ev["lat"]
            item["longitude"] = ev["lon"]
        mapped.append(item)
    return mapped


def run_watch(force: bool = False, track_fn: Optional[Callable[..., dict]] = None) -> dict:
    with _lock, _file_flock(STATE_PATH + ".lock"):
        cfg = get_config()
        state = _load_state()
        now_iso = datetime.now(timezone.utc).isoformat()

        if not force and not cfg["enabled"]:
            return {
                "ran": False,
                "reason": "Surveillance désactivée",
                "checked_parcels": 0,
                "gmail_checked": False,
                "alerts_sent": 0,
                "ran_at": now_iso,
            }

        if track_fn is None:
            from server import track_parcel as default_track_fn
            track_fn = default_track_fn

        parcels_state: dict = dict(state.get("parcels") or {})
        gmail_seen: dict = dict(state.get("gmail_seen") or {})
        alerts_sent = 0
        checked_parcels = 0
        gmail_checked = False
        new_gmail_count = 0
        errors: list[str] = []

        if cfg["check_parcels"]:
            sync_data = get_sync_state()
            synced_parcels = sync_data.get("parcels") or []
            for p in synced_parcels:
                if not isinstance(p, dict):
                    continue
                if p.get("archive") or p.get("estDemo") or p.get("statut") == "delivered":
                    continue
                num = str(p.get("numeroSuivi") or "").strip().upper()
                if not num:
                    continue
                cid = str(p.get("transporteurId") or "auto")
                nom = str(p.get("nom") or f"Colis {num}")
                checked_parcels += 1
                try:
                    res = track_fn(num, cid, force=True)
                except Exception as exc:
                    errors.append(f"{num}: {str(exc)[:60]}")
                    continue

                prev = parcels_state.get(num)
                prev_blocked_key = (
                    (prev.get("blocked_episode_key") if isinstance(prev, dict) else None)
                    or (str(p.get("episodeBlocageNotifie") or "").strip() or None)
                )

                if not res.get("live"):
                    # Échec ou réponse non-live : ne pas envoyer d'alerte « sans mouvement »
                    continue

                new_status = str(res.get("status") or "in_transit")
                new_loc = str(res.get("current_location") or "")
                carrier_name = str(res.get("carrier_name") or cid)
                new_cid = str(res.get("carrier") or "")
                new_events = res.get("events") if isinstance(res.get("events"), list) else []
                prev_status = prev.get("status") if isinstance(prev, dict) else p.get("statut")

                # Persiste la re-détection transporteur et les mises à jour de suivi dans le store partagé
                redetected = cid in ("other", "auto", "") and new_cid and new_cid != "other"
                status_changed = str(p.get("statut") or "") != new_status
                loc_changed = bool(new_loc) and str(p.get("lieuActuel") or "") != new_loc
                events_changed = len(new_events) > len(p.get("etapes") or [])
                if redetected or status_changed or loc_changed or events_changed:
                    try:
                        import sync_store as _ss
                        q = dict(p)
                        if redetected:
                            q["transporteurId"] = new_cid
                            if str(q.get("marchand") or "") in ("", "Autre transporteur"):
                                q["marchand"] = "AliExpress" if new_cid == "cainiao" else carrier_name
                            if str(q.get("nom") or "") in ("", "Colis Autre transporteur"):
                                q["nom"] = f"Colis {q['marchand']}"
                            q["urlSuivi"] = str(res.get("tracking_url") or q.get("urlSuivi") or "")
                            q["noteServeur"] = ""
                        q["statut"] = new_status
                        if isinstance(res.get("progress"), (int, float)):
                            q["progression"] = float(res["progress"])
                        if new_loc:
                            q["lieuActuel"] = new_loc
                        if res.get("latitude") is not None and res.get("longitude") is not None:
                            q["latitude"] = res["latitude"]
                            q["longitude"] = res["longitude"]
                        if res.get("eta"):
                            q["etaTexte"] = str(res["eta"])
                        if new_events:
                            q["etapes"] = _map_events_to_ios(num, new_events)
                        if new_status == "delivered" and not q.get("dateLivraison"):
                            q["dateLivraison"] = now_iso.replace("+00:00", "Z")
                        q["derniereMaj"] = now_iso.replace("+00:00", "Z")
                        _ss.merge_parcels([q], {})
                    except Exception as exc:
                        errors.append(f"{num}: persist {str(exc)[:60]}")

                if prev_status and prev_status != new_status:
                    label = STATUS_LABELS_FR.get(new_status, new_status)
                    if new_status == "exception":
                        title = f"Incident colis : {nom}"
                        tags = ["warning", "package"]
                        prio = 5
                        ev_type = "exception"
                    elif new_status == "out_for_delivery":
                        title = f"En livraison / Relais : {nom}"
                        tags = ["truck", "package"]
                        prio = 4
                        ev_type = "out_for_delivery"
                    elif new_status == "delivered":
                        title = f"Livré : {nom}"
                        tags = ["white_check_mark", "package"]
                        prio = 3
                        ev_type = "delivered"
                    else:
                        title = f"{nom} · {label}"
                        tags = ["package"]
                        prio = 3
                        ev_type = "status_change"

                    details = [f"{carrier_name} ({num})", f"Statut : {label}"]
                    if new_loc:
                        details.append(f"Position : {new_loc}")
                    pin = str(p.get("codeRetrait") or "").strip()
                    if new_status == "out_for_delivery" and pin:
                        details.append(f"Code de retrait : {pin}")
                    msg = " · ".join(details)
                    if _dispatch_alert(cfg, ev_type, title, msg, prio, tags, {"tracking_number": num, "status": new_status, "location": new_loc}):
                        alerts_sent += 1

                snapshot_for_blocking = dict(p)
                snapshot_for_blocking["statut"] = new_status
                if new_loc:
                    snapshot_for_blocking["lieuActuel"] = new_loc
                if new_events:
                    snapshot_for_blocking["etapes"] = _map_events_to_ios(num, new_events)

                blocking = detect_blocking(snapshot_for_blocking, allow_stagnation=True, exclude_demo=True)
                new_blocked_key = blocking["episode_key"] if blocking else None
                if blocking and new_blocked_key != prev_blocked_key:
                    b_title, b_msg = format_blocking_notification(nom, blocking)
                    ev_kind = "customs_hold" if blocking["reason"] == "customs" else "stagnation_72h"
                    meta_b = {
                        "tracking_number": num,
                        "reason": blocking["reason"],
                        "stuck_days": blocking["stuck_days"],
                        "location": blocking["location"],
                    }
                    if _dispatch_alert(cfg, ev_kind, b_title, b_msg, 4, ["warning", "package"], meta_b):
                        alerts_sent += 1
                        try:
                            import sync_store as _ss
                            q_b = dict(snapshot_for_blocking)
                            q_b["episodeBlocageNotifie"] = new_blocked_key
                            _ss.merge_parcels([q_b], {})
                        except Exception as exc:
                            errors.append(f"{num}: persist_blocked {str(exc)[:60]}")
                elif not blocking and p.get("episodeBlocageNotifie"):
                    try:
                        import sync_store as _ss
                        q_b = dict(snapshot_for_blocking)
                        q_b["episodeBlocageNotifie"] = None
                        _ss.merge_parcels([q_b], {})
                    except Exception as exc:
                        errors.append(f"{num}: clear_blocked {str(exc)[:60]}")

                parcels_state[num] = {
                    "status": new_status,
                    "location": new_loc,
                    "checked_at": now_iso,
                    "blocked_episode_key": new_blocked_key,
                }

        if cfg["check_gmail"] and gmail_status().get("connected"):
            gmail_checked = True
            try:
                gs = sync_gmail(days=14)
                for gp in gs.get("parcels") or []:
                    num = str(gp.get("tracking_number") or "").strip().upper()
                    if not num:
                        continue
                    pin = str(gp.get("pickup_code") or "").strip()
                    prev_g = gmail_seen.get(num)
                    if prev_g is None:
                        new_gmail_count += 1
                        parts = [f"{gp.get('carrier_name', '')} ({num})"]
                        if gp.get("merchant"):
                            parts.append(f"Marchand : {gp['merchant']}")
                        if pin:
                            parts.append(f"Code de retrait : {pin}")
                        if gp.get("pickup_location"):
                            parts.append(f"Relais : {gp['pickup_location']}")
                        title = f"Nouveau colis : {gp.get('title') or num}"
                        if _dispatch_alert(cfg, "new_parcel_gmail", title, " · ".join(parts), 4 if pin else 3, ["envelope", "package"], gp):
                            alerts_sent += 1
                    elif pin and not prev_g.get("pickup_code"):
                        parts = [f"{gp.get('carrier_name', '')} ({num})", f"Code de retrait : {pin}"]
                        if gp.get("pickup_location"):
                            parts.append(gp["pickup_location"])
                        if gp.get("pickup_deadline"):
                            parts.append(f"Avant le {gp['pickup_deadline'][:10]}")
                        title = f"Code de retrait reçu : {gp.get('title') or num}"
                        if _dispatch_alert(cfg, "pickup_code", title, " · ".join(parts), 4, ["key", "package"], gp):
                            alerts_sent += 1
                    gmail_seen[num] = {
                        "pickup_code": pin,
                        "seen_at": now_iso,
                    }
            except Exception as exc:
                errors.append(f"gmail: {str(exc)[:80]}")

        summary_parts = [f"{checked_parcels} colis vérifié(s)"]
        if gmail_checked:
            summary_parts.append(f"Gmail analysé ({new_gmail_count} nouveau(x))")
        summary_parts.append(f"{alerts_sent} alerte(s) envoyée(s)")
        summary = " · ".join(summary_parts)

        state["parcels"] = parcels_state
        state["gmail_seen"] = gmail_seen
        state["last_run"] = now_iso
        state["last_summary"] = summary
        state["last_alerts_count"] = alerts_sent
        state["last_error"] = "; ".join(errors)[:200] if errors else None
        _write_json(STATE_PATH, state)

        return {
            "ran": True,
            "checked_parcels": checked_parcels,
            "gmail_checked": gmail_checked,
            "new_gmail_count": new_gmail_count,
            "alerts_sent": alerts_sent,
            "summary": summary,
            "error": state["last_error"],
            "ran_at": now_iso,
        }


def main() -> None:
    force = "--force" in sys.argv
    res = run_watch(force=force)
    print(json.dumps(res, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
