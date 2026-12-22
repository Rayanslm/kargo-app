#!/usr/bin/env python3
"""Kargo backend server v1.0.5 — suivi multi-transporteurs, cache TTL, géocodage Nominatim et sync Gmail IMAP."""
from __future__ import annotations
import json
import os
import re
import sys
import threading
import time
import traceback
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Optional
import requests
from requests.adapters import HTTPAdapter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from carriers import CARRIERS, detect_carrier, get_carrier, normalize_number, public_catalog, tracking_url
from geocoder import geocode
from gmail_sync import connect_gmail, disconnect_gmail, gmail_status, sync_gmail

HOST = os.environ.get("KARGO_HOST", "0.0.0.0")
PORT = int(os.environ.get("KARGO_PORT", "8795"))
VERSION = "1.0.5"
TRACK_CACHE_TTL = 300  # 5 minutes

UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1"

_session = requests.Session()
_adapter = HTTPAdapter(pool_connections=12, pool_maxsize=24)
_session.mount("https://", _adapter)
_session.mount("http://", _adapter)

_cache_lock = threading.Lock()
_track_cache: dict[tuple[str, str], tuple[float, dict]] = {}

_EXCEPTION_RX = re.compile(
    r"(?<!\w)(?:"
    r"exception|incident|"
    r"échec(?:\s+de\s+livraison)?|echec(?:\s+de\s+livraison)?|"
    r"livraison\s+report[eé]e|report[eé]e?|"
    r"tentative\s+de\s+livraison|delivery\s+attempt|"
    r"non[\s\-]+livr[eé]e?|non[\s\-]+distribu[eé]e?|undelivered|not\s+delivered|unable\s+to\s+deliver|impossible\s+de\s+livrer|"
    r"retour(?:n[eé]e?)?\s+(?:[àa]\s+l['’]exp[eé]diteur|envoyeur)|return(?:ed)?\s+to\s+sender|"
    r"refus[eé]e?|refused|failed|failure|"
    r"adresse\s+incompl[eè]te|adresse\s+erron[eé]e|insufficient\s+address|wrong\s+address|"
    r"retenu|bloqu[eé]|held|customs\s+hold|on\s+hold|"
    r"probl[eè]me|problem|delayed|retard|alert|lost|perdu|avarie|endommag[eé]|damaged|annul[eé]|cancel+ed|avis[eé]|absent"
    r")(?!\w)",
    re.IGNORECASE,
)

_OUT_FOR_DELIVERY_RX = re.compile(
    r"(?<!\w)(?:"
    r"en\s+cours\s+de\s+livraison|mise\s+en\s+livraison|pr[eé]paration\s+de\s+livraison|en\s+livraison|"
    r"out\s+for\s+delivery|with\s+courier|avec\s+le\s+livreur|dans\s+la\s+tourn[eé]e|"
    r"d[eé]pos[eé]\s+en\s+consigne|en\s+consigne|consigne|locker|parcel\s*locker|"
    r"point\s+relais|disponible\s+en\s+relais|disponible\s+en\s+point|relais\s+pickup|bureau\s+de\s+poste|"
    r"delivered\s+to\s+(?:parcel\s*shop|locker|pick[\s\-]*up|relay)|"
    r"mis\s+[àa]\s+disposition|pr[eê]t\s+[àa]\s+[eê]tre\s+retir[eé]|"
    r"ready\s+for\s+pick[\s\-]*up|available\s+for\s+pick[\s\-]*up|awaiting\s+pick[\s\-]*up|arrived\s+at\s+pick[\s\-]*up"
    r")(?!\w)",
    re.IGNORECASE,
)

_PRE_ADVICE_RX = re.compile(
    r"(?<!\w)(?:"
    r"donn[eé]es\s+re[cç]ues|informations?\s+re[cç]ues|electronic\s+information\s+received|"
    r"order\s+data\s+transmitted|information\s+sent|annonce\s+d['’]exp[eé]dition|"
    r"[eé]tiquette|label\s+created|enregistr[eé]|announced|pre[\s\-]*advice|command[eé]|"
    r"pr[eê]t\s+pour\s+l['’]exp[eé]dition|waiting\s+for\s+pick[\s\-]*up|order\s+placed|created"
    r")(?!\w)",
    re.IGNORECASE,
)

_DELIVERED_RX = re.compile(
    r"(?<!\w)(?:"
    r"livr[eé]e?s?|delivered|successfully\s+delivered|delivered\s+to\s+recipient|"
    r"remis\s+au\s+destinataire|remis\s+en\s+main\s+propre|remis\s+dans\s+la\s+bo[iî]te|"
    r"distribu[eé]e?(?:\s+au\s+destinataire)?|sign[eé]\s+par|signed\s+by|"
    r"picked\s+up\s+by\s+recipient|retir[eé]\s+par\s+le\s+destinataire|colis\s+retir[eé]"
    r")(?!\w)",
    re.IGNORECASE,
)

_CUSTOMS_RX = re.compile(
    r"(?<!\w)(?:douane|customs|import\s+clearance|d[eé]douanement|dedouanement|clearance)(?!\w)",
    re.IGNORECASE,
)

_IN_TRANSIT_RX = re.compile(
    r"(?<!\w)(?:transit|acheminement|plateforme|hub|arriv[eé]e?|d[eé]part|depart|sorted|tri[eé]|export|linehaul|departed|arrived|en\s+route)(?!\w)",
    re.IGNORECASE,
)

_SHIPPED_RX = re.compile(
    r"(?<!\w)(?:exp[eé]di[eé]e?|pris\s+en\s+charge|shipped|accepted|collected|dropped\s+off|picked\s+up|d[eé]pos[eé]|dispatched|hand\s*over)(?!\w)",
    re.IGNORECASE,
)


def _classify_status(text: str) -> tuple[str, float]:
    t = (text or "").strip()
    if not t:
        return ("in_transit", 0.40)

    # 1) Incidents / échecs / reports AVANT tout le reste
    if _EXCEPTION_RX.search(t):
        return ("exception", 0.55)

    # 2) En cours de livraison / point relais / consigne AVANT « livré »
    if _OUT_FOR_DELIVERY_RX.search(t):
        return ("out_for_delivery", 0.85)

    # 3) Données reçues / étiquette / pré-annonce (jamais « livré »)
    if _PRE_ADVICE_RX.search(t):
        return ("ordered", 0.14)

    # 4) Livré au destinataire (expressions exactes avec frontières de mots)
    if _DELIVERED_RX.search(t):
        return ("delivered", 1.0)

    # 5) Douane / Transit / Expédié
    if _CUSTOMS_RX.search(t):
        return ("in_transit", 0.65)
    if _IN_TRANSIT_RX.search(t):
        return ("in_transit", 0.50)
    if _SHIPPED_RX.search(t):
        return ("shipped", 0.28)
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
        r = _session.get(
            f"https://global.cainiao.com/global/detail.json?mailNos={num}&lang=en-US",
            headers={"User-Agent": UA, "Accept": "application/json", "Referer": "https://global.cainiao.com/"},
            timeout=8,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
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


def _track_bpost(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://track.bpost.cloud/track/items?itemIdentifier={num}",
            headers={"User-Agent": UA, "Accept": "application/json", "Origin": "https://track.bpost.cloud"},
            timeout=7,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        data = r.json()
        items = data.get("items") or []
        if not items:
            return None
        item = items[0]
        raw_events = item.get("events") or []
        if not raw_events:
            return None
        events = []
        for ev in raw_events[:25]:
            key = ev.get("key") or {}
            label = (key.get("fr") or key.get("en") or key.get("nl") or ev.get("description") or "").strip()
            if not label:
                continue
            loc = ((ev.get("location") or {}).get("locationName") or "").strip()
            d = ev.get("date") or ""
            t = ev.get("hour") or "00:00:00"
            iso = f"{d}T{t}+01:00" if d else datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(label)
            events.append({"date": iso, "title": label[:90], "description": label, "location": loc, "status": st})
        if not events:
            return None
        top_st, prog = _classify_status(events[0]["title"])
        eta = ((item.get("deliveryWindow") or {}).get("startDate")) or None
        return {"events": events, "status": top_st, "progress": prog, "eta": eta, "source": "bpost"}
    except Exception:
        return None


def _track_postnl(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://jouw.postnl.nl/track-and-trace/api/trackAndTrace/{num}-FR-?language=fr",
            headers={"User-Agent": UA, "Accept": "application/json", "Referer": "https://jouw.postnl.nl/"},
            timeout=7,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        data = r.json()
        colli = data.get("colli") or {}
        if not colli:
            return None
        first = next(iter(colli.values()), {})
        observations = first.get("observations") or first.get("history") or []
        if not observations:
            return None
        events = []
        for ev in observations[:25]:
            label = (ev.get("description") or ev.get("statusDescription") or "").strip()
            if not label:
                continue
            loc = (ev.get("location") or ev.get("city") or "").strip()
            iso = ev.get("dateTime") or ev.get("date") or datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(label)
            events.append({"date": iso, "title": label[:90], "description": label, "location": loc, "status": st})
        if not events:
            return None
        top_st, prog = _classify_status(events[0]["title"])
        eta = first.get("eta", {}).get("start") if isinstance(first.get("eta"), dict) else None
        return {"events": events, "status": top_st, "progress": prog, "eta": eta, "source": "postnl"}
    except Exception:
        return None


def _track_inpost(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://api-shipx-pl.easypack24.net/v1/tracking/{num}",
            headers={"User-Agent": UA, "Accept": "application/json"},
            timeout=7,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        data = r.json()
        details = data.get("tracking_details") or []
        if not details:
            return None
        events = []
        for ev in details[:25]:
            st_raw = (ev.get("status") or "").replace("_", " ").strip()
            loc = (ev.get("agency") or "").strip()
            iso = ev.get("datetime") or datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(st_raw)
            events.append({"date": iso, "title": st_raw.capitalize()[:90], "description": st_raw, "location": loc, "status": st})
        top_st, prog = _classify_status((data.get("status") or "").replace("_", " "))
        return {"events": events, "status": top_st, "progress": prog, "source": "inpost"}
    except Exception:
        return None


def _track_laposte_public(num: str) -> Optional[dict]:
    api_key = os.environ.get("LAPOSTE_API_KEY", "").strip()
    if api_key:
        try:
            r = _session.get(
                f"https://api.laposte.fr/suivi/v2/idships/{num}?lang=fr_FR",
                headers={"User-Agent": UA, "Accept": "application/json", "X-Okapi-Key": api_key},
                timeout=8,
            )
            if r.status_code == 200 and "json" in r.headers.get("content-type", "").lower():
                shipment = (r.json().get("shipment") or {})
                raw_events = shipment.get("event") or []
                if raw_events:
                    events = []
                    for ev in raw_events[:25]:
                        label = ev.get("label") or ""
                        st, _ = _classify_status(label)
                        events.append({
                            "date": ev.get("date") or datetime.now(timezone.utc).isoformat(),
                            "title": label[:90],
                            "description": label,
                            "location": ev.get("site") or "",
                            "status": st,
                        })
                    top_st, prog = _classify_status(events[0]["title"])
                    return {"events": events, "status": top_st, "progress": prog, "eta": shipment.get("deliveryDate"), "source": "laposte_api"}
        except Exception:
            pass
    return None


def _track_chronopost(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT={num}",
            headers={"User-Agent": UA, "Accept": "text/html,application/xhtml+xml"},
            timeout=7,
        )
        if r.status_code != 200 or "html" not in r.headers.get("content-type", "").lower():
            return None
        html = r.text
        rows = re.findall(r"<tr[^>]*>(.*?)</tr>", html, flags=re.S | re.I)
        events = []
        for row in rows:
            cells = [re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", c)).strip() for c in re.findall(r"<td[^>]*>(.*?)</td>", row, flags=re.S | re.I)]
            if len(cells) >= 2 and re.search(r"\d{2}/\d{2}/\d{4}", cells[0]):
                date_str = cells[0]
                loc = cells[1] if len(cells) >= 3 else ""
                label = cells[2] if len(cells) >= 3 else cells[1]
                iso = datetime.now(timezone.utc).isoformat()
                m_dt = re.search(r"(\d{2})/(\d{2})/(\d{4})(?:\s+(\d{2}):(\d{2}))?", date_str)
                if m_dt:
                    dd, mm, yyyy, hh, mi = m_dt.group(1), m_dt.group(2), m_dt.group(3), m_dt.group(4) or "12", m_dt.group(5) or "00"
                    iso = f"{yyyy}-{mm}-{dd}T{hh}:{mi}:00+01:00"
                st, _ = _classify_status(label)
                events.append({"date": iso, "title": label[:90], "description": label, "location": loc[:80], "status": st})
        if not events:
            return None
        top_st, prog = _classify_status(events[0]["title"])
        return {"events": events[:25], "status": top_st, "progress": prog, "source": "chronopost"}
    except Exception:
        return None


def _track_gls(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://gls-group.com/app/service/open/rest/FR/fr/rstt001?match={num}&type=&caller=witt002",
            headers={"User-Agent": UA, "Accept": "application/json"},
            timeout=6,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        tu_status = r.json().get("tuStatus") or []
        if not tu_status:
            return None
        history = tu_status[0].get("history") or []
        if not history:
            return None
        events = []
        for ev in history[:25]:
            label = (ev.get("evtDscr") or "").strip()
            addr = ev.get("address") or {}
            loc = (addr.get("city") or "").strip()
            d = ev.get("date") or ""
            t = ev.get("time") or "12:00:00"
            iso = f"{d}T{t}+01:00" if d else datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(label)
            events.append({"date": iso, "title": label[:90], "description": label, "location": loc, "status": st})
        top_st, prog = _classify_status(events[0]["title"])
        return {"events": events, "status": top_st, "progress": prog, "source": "gls"}
    except Exception:
        return None


def _track_dpd(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://tracking.dpd.de/rest/plc/fr_FR/{num}",
            headers={"User-Agent": UA, "Accept": "application/json"},
            timeout=6,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        parcellife = (r.json().get("parcellife") or {})
        raw_events = parcellife.get("scanInfo", {}).get("scan") or []
        if not raw_events:
            return None
        events = []
        for ev in reversed(raw_events[-25:]):
            desc = " ".join(ev.get("scanDescription", {}).get("content") or []) or ""
            loc = ((ev.get("scanData") or {}).get("location") or "").strip()
            iso = ev.get("date") or datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(desc)
            events.append({"date": iso, "title": desc[:90], "description": desc, "location": loc, "status": st})
        if not events:
            return None
        top_st, prog = _classify_status(events[0]["title"])
        return {"events": events, "status": top_st, "progress": prog, "source": "dpd"}
    except Exception:
        return None


def _track_vintedgo(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://vintedgo.com/fr/tracking/{num}",
            headers={"User-Agent": UA, "Accept": "text/html"},
            timeout=6,
        )
        if r.status_code != 200:
            return None
        m = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>', r.text, flags=re.S)
        if not m:
            return None
        data = json.loads(m.group(1))
        page_props = ((data.get("props") or {}).get("pageProps") or {})
        raw_events = page_props.get("events") or (page_props.get("tracking") or {}).get("events") or []
        if not raw_events:
            return None
        events = []
        for ev in raw_events[:25]:
            label = (ev.get("description") or ev.get("title") or ev.get("label") or "").strip()
            if not label:
                continue
            loc = (ev.get("location") or ev.get("city") or "").strip()
            iso = ev.get("date") or ev.get("timestamp") or datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(label)
            events.append({"date": iso, "title": label[:90], "description": label, "location": loc, "status": st})
        if not events:
            return None
        top_st, prog = _classify_status(events[0]["title"])
        return {"events": events, "status": top_st, "progress": prog, "source": "vintedgo"}
    except Exception:
        return None


def track_parcel(raw_number: str, carrier_id: Optional[str] = None, force: bool = False) -> dict:
    num = normalize_number(raw_number)
    carrier = get_carrier(carrier_id) if carrier_id and carrier_id != "auto" else detect_carrier(num)
    cid = carrier["id"]
    cache_key = (num, cid)

    if not force:
        with _cache_lock:
            cached = _track_cache.get(cache_key)
            if cached and (time.time() - cached[0]) < TRACK_CACHE_TTL:
                return cached[1]

    url = tracking_url(num, cid)
    live = None

    if cid in ("cainiao", "yunexpress", "yanwen", "fourpx", "shein", "jtexpress"):
        live = _track_cainiao(num)
    elif cid == "bpost":
        live = _track_bpost(num)
    elif cid == "postnl":
        live = _track_postnl(num)
    elif cid == "inpost":
        live = _track_inpost(num)
    elif cid == "chronopost":
        live = _track_chronopost(num) or _track_laposte_public(num)
    elif cid in ("colissimo", "laposte"):
        live = _track_laposte_public(num) or _track_cainiao(num)
    elif cid == "gls":
        live = _track_gls(num)
    elif cid == "dpd":
        live = _track_dpd(num)
    elif cid == "vintedgo":
        live = _track_vintedgo(num)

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
        result = {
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
    else:
        result = {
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

    with _cache_lock:
        _track_cache[cache_key] = (time.time(), result)
        if len(_track_cache) > 500:
            oldest_key = min(_track_cache, key=lambda k: _track_cache[k][0])
            _track_cache.pop(oldest_key, None)

    return result


class KargoHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = 25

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
                res = track_parcel(num, data.get("carrier"), force=bool(data.get("force")))
                self._send_json(200, res)
            elif path == "/track/batch":
                items = (data.get("items") or [])[:30]
                force = bool(data.get("force"))
                valid = [it for it in items if normalize_number(it.get("number") or it.get("tracking_number") or "")]
                results_map: dict[int, dict] = {}
                if valid:
                    with ThreadPoolExecutor(max_workers=6) as pool:
                        futures = {
                            pool.submit(track_parcel, it.get("number") or it.get("tracking_number") or "", it.get("carrier"), force): idx
                            for idx, it in enumerate(valid)
                        }
                        for fut in as_completed(futures):
                            idx = futures[fut]
                            try:
                                results_map[idx] = fut.result()
                            except Exception:
                                pass
                results = [results_map[i] for i in range(len(valid)) if i in results_map]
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
