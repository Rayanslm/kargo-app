#!/usr/bin/env python3
"""Kargo backend server — suivi multi-transporteurs, géocodage Nominatim et sync Gmail IMAP."""
from __future__ import annotations
import json
import os
import re
import sys
import traceback
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Optional
import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from carriers import CARRIERS, detect_carrier, get_carrier, normalize_number, public_catalog, tracking_url
from geocoder import geocode
from gmail_sync import connect_gmail, disconnect_gmail, gmail_status, sync_gmail

HOST = os.environ.get("KARGO_HOST", "0.0.0.0")
PORT = int(os.environ.get("KARGO_PORT", "8795"))
VERSION = "1.0.0"

UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1"


def _classify_status(text: str) -> tuple[str, float]:
    t = (text or "").lower()
    if any(w in t for w in ["livr", "delivered", "remis au destinataire", "sign", "reçu", "picked up by recipient", "distribué"]):
        if not any(w in t for w in ["en cours de livraison", "out for delivery", "mise en livraison", "préparation de livraison"]):
            return ("delivered", 1.0)
    if any(w in t for w in ["exception", "incident", "retour", "refus", "échec", "failed", "adresse incompl", "retenu", "problème", "problem", "delayed", "retard", "alert", "lost", "avarie"]):
        return ("exception", 0.55)
    if any(w in t for w in ["en cours de livraison", "out for delivery", "avec le livreur", "en livraison", "point relais", "disponible en relais", "ready for pickup", "mise en livraison"]):
        return ("out_for_delivery", 0.85)
    if any(w in t for w in ["douane", "customs", "import clearance", "dedouanement", "dédouanement"]):
        return ("in_transit", 0.65)
    if any(w in t for w in ["transit", "acheminement", "plateforme", "hub", "arriv", "départ", "depart", "in transit", "sorted", "trié", "export", "linehaul"]):
        return ("in_transit", 0.50)
    if any(w in t for w in ["expédi", "expedi", "pris en charge", "shipped", "accepted", "collected", "dropped off", "picked up", "déposé"]):
        return ("shipped", 0.25)
    if any(w in t for w in ["command", "étiquette", "etiquette", "label", "prêt", "enregistr", "announced", "created", "pre-advice"]):
        return ("ordered", 0.12)
    return ("in_transit", 0.40)


def _enrich_events(events: list[dict]) -> list[dict]:
    enriched = []
    for ev in events:
        loc = (ev.get("location") or "").strip()
        lat, lon = ev.get("lat"), ev.get("lon")
        if (lat is None or lon is None) and loc:
            coords = geocode(loc)
            if coords:
                lat, lon = coords[0], coords[1]
        enriched.append({
            "date": ev.get("date") or datetime.now(timezone.utc).isoformat(),
            "title": (ev.get("title") or "Mise à jour")[:120],
            "description": (ev.get("description") or "")[:240],
            "location": loc[:80],
            "status": ev.get("status") or _classify_status((ev.get("title") or "") + " " + (ev.get("description") or ""))[0],
            "lat": lat,
            "lon": lon,
        })
    return enriched


def _track_cainiao(num: str) -> Optional[dict]:
    try:
        r = requests.get(
            f"https://global.cainiao.com/global/detail.json?mailNos={num}&lang=en-US",
            headers={"User-Agent": UA, "Accept": "application/json", "Referer": "https://global.cainiao.com/"},
            timeout=10,
        )
        if r.status_code != 200:
            return None
        payload = r.json()
        modules = payload.get("module") or []
        if not modules:
            return None
        m = modules[0]
        raw_events = m.get("detailList") or []
        if not raw_events:
            return None
        events = []
        for item in raw_events[:25]:
            desc = item.get("desc") or item.get("standerdDesc") or ""
            loc = ""
            m_loc = re.search(r"\[([^\]]{2,40})\]", desc)
            if m_loc:
                loc = m_loc.group(1)
            elif item.get("city"):
                loc = item["city"]
            ts = item.get("time")
            iso = datetime.now(timezone.utc).isoformat()
            if isinstance(ts, (int, float)) and ts > 1000000000:
                iso = datetime.fromtimestamp(ts / 1000.0, tz=timezone.utc).isoformat()
            elif isinstance(item.get("timeStr"), str):
                iso = item["timeStr"]
            st, _ = _classify_status(desc)
            events.append({
                "date": iso,
                "title": desc[:90],
                "description": desc,
                "location": loc,
                "status": st,
            })
        top_status, progress = _classify_status(m.get("statusDesc") or (events[0]["title"] if events else ""))
        return {"events": events, "status": top_status, "progress": progress, "source": "cainiao"}
    except Exception:
        return None


def _track_laposte_public(num: str) -> Optional[dict]:
    try:
        r = requests.get(
            f"https://api.laposte.fr/ssu/v1/tracking/{num}?lang=fr_FR",
            headers={"User-Agent": UA, "Accept": "application/json", "Origin": "https://www.laposte.fr"},
            timeout=10,
        )
        if r.status_code != 200:
            return None
        data = r.json()
        shipment = data.get("shipment") or {}
        raw_events = shipment.get("event") or []
        if not raw_events:
            return None
        events = []
        for ev in raw_events[:25]:
            label = ev.get("label") or ""
            loc = ev.get("site") or ""
            st, _ = _classify_status(label)
            events.append({
                "date": ev.get("date") or datetime.now(timezone.utc).isoformat(),
                "title": label[:90],
                "description": label,
                "location": loc,
                "status": st,
            })
        top_st, prog = _classify_status(events[0]["title"])
        eta = shipment.get("deliveryDate") or None
        return {"events": events, "status": top_st, "progress": prog, "eta": eta, "source": "laposte"}
    except Exception:
        return None


def track_parcel(raw_number: str, carrier_id: Optional[str] = None) -> dict:
    num = normalize_number(raw_number)
    carrier = get_carrier(carrier_id) if carrier_id and carrier_id != "auto" else detect_carrier(num)
    cid = carrier["id"]
    url = tracking_url(num, cid)

    live = None
    if cid in ("cainiao", "yunexpress", "yanwen", "fourpx", "shein", "jtexpress"):
        live = _track_cainiao(num)
    elif cid in ("colissimo", "laposte", "chronopost"):
        live = _track_laposte_public(num)
        if not live:
            live = _track_cainiao(num)

    if live and live.get("events"):
        events = _enrich_events(live["events"])
        top_status = live["status"]
        progress = live["progress"]
        cur_loc = ""
        lat, lon = None, None
        for ev in events:
            if ev.get("location") and not cur_loc:
                cur_loc = ev["location"]
            if ev.get("lat") is not None and ev.get("lon") is not None and lat is None:
                lat, lon = ev["lat"], ev["lon"]
                if not cur_loc:
                    cur_loc = ev["location"]
        return {
            "tracking_number": num,
            "carrier": cid,
            "carrier_name": carrier["name"],
            "status": top_status,
            "progress": progress,
            "eta": live.get("eta"),
            "current_location": cur_loc,
            "latitude": lat,
            "longitude": lon,
            "events": events,
            "tracking_url": url,
            "source": live["source"],
            "live": True,
            "checked_at": datetime.now(timezone.utc).isoformat(),
        }

    return {
        "tracking_number": num,
        "carrier": cid,
        "carrier_name": carrier["name"],
        "status": "in_transit",
        "progress": 0.35,
        "eta": None,
        "current_location": "",
        "latitude": None,
        "longitude": None,
        "events": [],
        "tracking_url": url,
        "source": "official_link",
        "live": False,
        "note": f"Suivi direct indisponible pour {carrier['name']} — ouvre le suivi officiel depuis la fiche colis.",
        "checked_at": datetime.now(timezone.utc).isoformat(),
    }


class KargoHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format: str, *args) -> None:
        sys.stdout.write(f"[{datetime.now().strftime('%H:%M:%S')}] {self.client_address[0]} {format % args}\n")
        sys.stdout.flush()

    def _send_json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _read_json(self) -> dict:
        length = int(self.headers.get("Content-Length") or "0")
        if length <= 0 or length > 2_000_000:
            return {}
        raw = self.rfile.read(length)
        return json.loads(raw.decode("utf-8"))

    def do_GET(self) -> None:
        path = self.path.split("?")[0].rstrip("/") or "/"
        try:
            if path in ("/", "/health"):
                st = gmail_status()
                self._send_json(200, {
                    "status": "ok",
                    "service": "kargo-server",
                    "version": VERSION,
                    "carriers": len(CARRIERS),
                    "gmail_connected": st["connected"],
                    "time": datetime.now(timezone.utc).isoformat(),
                })
            elif path == "/carriers":
                self._send_json(200, {"carriers": public_catalog()})
            elif path == "/gmail/status":
                self._send_json(200, gmail_status())
            else:
                self._send_json(404, {"error": "Not found"})
        except Exception as exc:
            self._send_json(500, {"error": str(exc)[:200]})

    def do_POST(self) -> None:
        path = self.path.split("?")[0].rstrip("/")
        try:
            data = self._read_json()
            if path == "/track":
                num = data.get("number") or data.get("tracking_number") or ""
                if not normalize_number(num):
                    self._send_json(400, {"error": "Numéro de suivi manquant."})
                    return
                res = track_parcel(num, data.get("carrier"))
                self._send_json(200, res)
            elif path == "/track/batch":
                items = data.get("items") or []
                results = []
                for it in items[:30]:
                    num = it.get("number") or it.get("tracking_number") or ""
                    if normalize_number(num):
                        results.append(track_parcel(num, it.get("carrier")))
                self._send_json(200, {"results": results})
            elif path == "/geocode":
                place = data.get("place") or ""
                coords = geocode(place)
                if coords:
                    self._send_json(200, {"place": place, "lat": coords[0], "lon": coords[1]})
                else:
                    self._send_json(404, {"error": "Lieu introuvable"})
            elif path == "/gmail/connect":
                addr = data.get("email") or ""
                pw = data.get("app_password") or ""
                st = connect_gmail(addr, pw)
                self._send_json(200, st)
            elif path == "/gmail/sync":
                days = int(data.get("days") or 45)
                res = sync_gmail(days=days)
                self._send_json(200, res)
            elif path == "/gmail/disconnect":
                self._send_json(200, disconnect_gmail())
            else:
                self._send_json(404, {"error": "Not found"})
        except ValueError as ve:
            self._send_json(400, {"error": str(ve)})
        except Exception as exc:
            traceback.print_exc()
            self._send_json(500, {"error": str(exc)[:200]})


def main() -> None:
    server = ThreadingHTTPServer((HOST, PORT), KargoHandler)
    print(f"kargo-server {VERSION} listening on {HOST}:{PORT} ({len(CARRIERS)} carriers)", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
