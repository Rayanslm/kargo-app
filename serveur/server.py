#!/usr/bin/env python3
"""Kargo backend server v1.2.0 — sécurité Bearer, clés API La Poste / 17TRACK, Gmail enrichi + géocodage point relais, synchro multi-appareils + preuves photo chiffrées et watcher push."""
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
from zoneinfo import ZoneInfo

PARIS_TZ = ZoneInfo("Europe/Paris")
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Optional
from urllib.parse import unquote
import requests
from requests.adapters import HTTPAdapter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from carriers import CARRIERS, detect_carrier, get_carrier, normalize_number, public_catalog, tracking_url
from geocoder import geocode
from gmail_sync import connect_gmail, disconnect_gmail, gmail_status, sync_gmail
import security
import sync_store
import watcher
import ai_predict

HOST = os.environ.get("KARGO_HOST", "0.0.0.0")
PORT = int(os.environ.get("KARGO_PORT", "8795"))
VERSION = "1.4.0"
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
    r"non[\s\-]+(?:encore[\s\-]+)?livr[eé]e?|pas[\s\-]+(?:encore[\s\-]+)?livr[eé]e?|non[\s\-]+distribu[eé]e?|pas[\s\-]+distribu[eé]e?|undelivered|not\s+delivered|unable\s+to\s+deliver|impossible\s+de\s+livrer|"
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

_TRACK17_CARRIER_CODES: dict[str, int] = {
    "laposte": 6051,
    "colissimo": 6051,
    "chronopost": 6021,
    "shop2shop": 6021,
    "pickup": 6051,
    "mondialrelay": 100024,
    "relaiscolis": 100060,
    "colisprive": 100072,
    "vintedgo": 100765,
    "cchezvous": 100297,
    "heppner": 100523,
    "geodis": 100111,
    "schenker": 100054,
    "dpd": 100007,
    "gls": 100005,
    "ups": 100002,
    "fedex": 100003,
    "dhl_express": 100001,
    "dhl_paket": 7041,
    "dhl_ecommerce": 7047,
    "bpost": 2061,
    "postnl": 14041,
    "usps": 21051,
    "royalmail": 11031,
    "parcelforce": 11032,
    "yodel": 100017,
    "canadapost": 3041,
    "purolator": 100010,
    "correos": 19061,
    "correos_express": 100105,
    "seur": 100051,
    "mrw": 100090,
    "nacex": 100142,
    "poste_italiane": 9041,
    "brt": 100026,
    "sda": 100027,
    "swisspost": 19081,
    "austrian_post": 1051,
    "ctt": 16041,
    "anpost": 9021,
    "postnord": 19091,
    "post_lu": 12071,
    "poczta_polska": 16031,
    "packeta": 100253,
    "tnt": 100004,
    "evri": 100018,
    "hermes_de": 100031,
    "inpost": 100043,
    "aramex": 100006,
    "auspost": 1151,
    "japanpost": 10041,
    "landmark": 100074,
    "asendia": 100057,
    "spring_gds": 100112,
    "cainiao": 190271,
    "yunexpress": 190008,
    "yanwen": 190012,
    "fourpx": 190094,
    "sunyou": 190072,
    "cne": 190106,
    "chinapost": 3011,
    "singpost": 19011,
    "hongkongpost": 8011,
    "koreapost": 11051,
    "sfexpress": 100012,
    "wanb": 190375,
    "ubi": 190122,
}


_NEGATED_DELIVERED_RX = re.compile(
    r"(?<!\w)(?:non|pas|jamais|not|unable\s+to|impossible\s+de|[eé]chec\s+de)\s+(?:encore\s+)?(?:livr[eé]e?s?|delivered|distribu[eé]e?)(?!\w)",
    re.IGNORECASE,
)


def _paris_iso(date_str: str, time_str: str = "12:00:00") -> str:
    try:
        t_clean = time_str if len(time_str.split(":")) >= 3 else f"{time_str}:00"
        dt = datetime.fromisoformat(f"{date_str}T{t_clean}")
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=PARIS_TZ)
        return dt.isoformat()
    except Exception:
        return datetime.now(timezone.utc).isoformat()


def _classify_status(text: str) -> tuple[str, float]:
    t = (text or "").strip()
    if not t:
        return ("in_transit", 0.40)
    if _EXCEPTION_RX.search(t):
        return ("exception", 0.55)
    if _DELIVERED_RX.search(t) and not _NEGATED_DELIVERED_RX.search(t):
        return ("delivered", 1.0)
    if _OUT_FOR_DELIVERY_RX.search(t):
        return ("out_for_delivery", 0.85)
    if _PRE_ADVICE_RX.search(t):
        return ("ordered", 0.14)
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


def _enrich_gmail_pickup_coords(parcels: list[dict]) -> list[dict]:
    """Géocode automatiquement pickup_location pour épingler précisément le point relais sur la carte."""
    geocoded_count = 0
    for p in parcels:
        loc = (p.get("pickup_location") or "").strip()
        if loc and geocoded_count < 12:
            coords = geocode(loc, exact=True)
            geocoded_count += 1
            if coords:
                p["pickup_lat"] = coords[0]
                p["pickup_lon"] = coords[1]
    return parcels


def _track_cainiao(num: str) -> Optional[dict]:
    try:
        r = _session.get(
            f"https://global.cainiao.com/global/detail.json?mailNos={num}&lang=fr-FR&language=fr-FR",
            headers={"User-Agent": UA, "Accept": "application/json", "Referer": "https://global.cainiao.com/"},
            timeout=8,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        modules = r.json().get("module") or []
        if not modules:
            return None
        m = modules[0]
        raw_events = m.get("detailList") or []
        if not raw_events:
            return None
        events = []
        dest_c = (m.get("destCountry") or "").strip()
        orig_c = (m.get("originCountry") or "").strip()
        imp_idx = next((i for i, it in enumerate(raw_events) if "import" in ((it.get("standerdDesc") or "") + (it.get("desc") or "")).lower()), None)
        for idx, item in enumerate(raw_events[:25]):
            std = item.get("standerdDesc") or ""
            desc = std or item.get("desc") or ""
            loc = ""
            m_loc = re.search(r"\[([^\]]{2,40})\]", desc)
            if m_loc:
                loc = m_loc.group(1).strip()
                desc = (desc[:m_loc.start()] + desc[m_loc.end():]).strip() or desc
                country = dest_c if (imp_idx is not None and idx < imp_idx) else orig_c
                if country and country.lower() not in loc.lower():
                    loc = f"{loc.title()}, {country}"
            elif item.get("city"):
                loc = item["city"]
            ts = item.get("time")
            iso = datetime.now(timezone.utc).isoformat()
            if isinstance(ts, (int, float)) and ts > 0:
                secs = ts / 1000.0 if ts > 1e11 else float(ts)
                if secs > 1e9:
                    iso = datetime.fromtimestamp(secs, tz=timezone.utc).isoformat()
            elif isinstance(item.get("timeStr"), str):
                iso = item["timeStr"]
            st, _ = _classify_status(desc)
            events.append({"date": iso, "title": desc[:90], "description": desc, "location": loc, "status": st})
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
        items = r.json().get("items") or []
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
            iso = _paris_iso(d, t) if d else datetime.now(timezone.utc).isoformat()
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
        colli = r.json().get("colli") or {}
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


def _track_laposte_api(num: str) -> Optional[dict]:
    api_key = security.get_laposte_key()
    if not api_key:
        return None
    try:
        r = _session.get(
            f"https://api.laposte.fr/suivi/v2/idships/{num}?lang=fr_FR",
            headers={"User-Agent": UA, "Accept": "application/json", "X-Okapi-Key": api_key},
            timeout=8,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        shipment = r.json().get("shipment") or {}
        raw_events = shipment.get("event") or []
        if not raw_events:
            return None
        events = []
        for ev in raw_events[:25]:
            label = (ev.get("label") or "").strip()
            st, _ = _classify_status(label)
            events.append({
                "date": ev.get("date") or datetime.now(timezone.utc).isoformat(),
                "title": label[:90],
                "description": label,
                "location": (ev.get("site") or "").strip(),
                "status": st,
            })
        top_st, prog = _classify_status(events[0]["title"])
        return {
            "events": events,
            "status": top_st,
            "progress": prog,
            "eta": shipment.get("deliveryDate"),
            "source": "laposte_api",
        }
    except Exception:
        return None


def _track_17track(num: str, carrier_id: str) -> Optional[dict]:
    token = security.get_track17_key()
    if not token:
        return None
    headers = {
        "Content-Type": "application/json",
        "17token": token,
        "User-Agent": UA,
    }
    entry: dict = {"number": num}
    if carrier_id in _TRACK17_CARRIER_CODES:
        entry["carrier"] = _TRACK17_CARRIER_CODES[carrier_id]

    def _query() -> Optional[dict]:
        r = _session.post(
            "https://api.17track.net/track/v2.2/gettrackinfo",
            headers=headers,
            json=[entry],
            timeout=10,
        )
        if r.status_code != 200 or "json" not in r.headers.get("content-type", "").lower():
            return None
        return r.json()

    try:
        payload = _query()
        accepted = ((payload or {}).get("data") or {}).get("accepted") or []
        if not accepted:
            _session.post(
                "https://api.17track.net/track/v2.2/register",
                headers=headers,
                json=[entry],
                timeout=10,
            )
            time.sleep(0.8)
            payload = _query()
            accepted = ((payload or {}).get("data") or {}).get("accepted") or []
        if not accepted:
            return None
        item = accepted[0]
        track_info = item.get("track_info") or {}
        providers = (track_info.get("tracking") or {}).get("providers") or []
        raw_events = []
        for prov in providers:
            if prov.get("events"):
                raw_events = prov["events"]
                break
        if not raw_events:
            latest_ev = track_info.get("latest_event")
            if isinstance(latest_ev, dict) and latest_ev.get("description"):
                raw_events = [latest_ev]
        if not raw_events:
            return None

        events = []
        for ev in raw_events[:25]:
            desc = (ev.get("description") or ev.get("stage") or "").strip()
            if not desc:
                continue
            loc = (ev.get("location") or "").strip()
            if not loc:
                addr = ev.get("address") or {}
                loc = ", ".join(x for x in (addr.get("city"), addr.get("country")) if x)
            iso = ev.get("time_iso") or ev.get("time_utc") or datetime.now(timezone.utc).isoformat()
            st, _ = _classify_status(desc)
            events.append({"date": iso, "title": desc[:90], "description": desc, "location": loc[:80], "status": st})
        if not events:
            return None

        status_block = track_info.get("latest_status") or {}
        status_hint = str(status_block.get("status") or "")
        mapping = {
            "Delivered": ("delivered", 1.0),
            "OutForDelivery": ("out_for_delivery", 0.85),
            "AvailableForPickup": ("out_for_delivery", 0.88),
            "DeliveryFailure": ("exception", 0.55),
            "Exception": ("exception", 0.55),
            "InTransit": ("in_transit", 0.55),
            "InfoReceived": ("ordered", 0.14),
        }
        top_st, prog = mapping.get(status_hint, _classify_status(events[0]["title"]))
        eta = None
        est = (track_info.get("time_metrics") or {}).get("estimated_delivery_date") or {}
        if isinstance(est, dict):
            eta = est.get("from") or est.get("to")
        return {"events": events, "status": top_st, "progress": prog, "eta": eta, "source": "17track"}
    except Exception:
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
        rows = re.findall(r"<tr[^>]*>(.*?)</tr>", r.text, flags=re.S | re.I)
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
                    iso = _paris_iso(f"{yyyy}-{mm}-{dd}", f"{hh}:{mi}:00")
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
            loc = ((ev.get("address") or {}).get("city") or "").strip()
            d = ev.get("date") or ""
            t = ev.get("time") or "12:00:00"
            iso = _paris_iso(d, t) if d else datetime.now(timezone.utc).isoformat()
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
        raw_events = (r.json().get("parcellife") or {}).get("scanInfo", {}).get("scan") or []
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
        page_props = (data.get("props") or {}).get("pageProps") or {}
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

    if cid in ("cainiao", "yunexpress", "yanwen", "fourpx", "shein", "jtexpress", "sunyou", "cne", "chinapost", "singpost", "sfexpress", "wanb", "temu", "ubi", "hongkongpost"):
        live = _track_cainiao(num)
    elif cid == "bpost":
        live = _track_bpost(num)
    elif cid == "postnl":
        live = _track_postnl(num)
    elif cid == "inpost":
        live = _track_inpost(num)
    elif cid in ("chronopost", "shop2shop"):
        live = _track_laposte_api(num) or _track_chronopost(num)
    elif cid in ("colissimo", "laposte", "pickup"):
        live = _track_laposte_api(num) or _track_cainiao(num)
    elif cid == "gls":
        live = _track_gls(num)
    elif cid == "dpd":
        live = _track_dpd(num)
    elif cid == "vintedgo":
        live = _track_vintedgo(num)

    if not live and cid == "other":
        # Sonde active : on interroge les principaux trackers et on adopte le premier qui répond avec des événements réels
        for probe_cid, probe in (("cainiao", _track_cainiao), ("laposte", _track_laposte_api)):
            try:
                live = probe(num)
            except Exception:
                live = None
            if live and live.get("events"):
                carrier = get_carrier(probe_cid); cid = probe_cid; url = tracking_url(num, cid)
                break
            live = None
    if not live:
        live = _track_17track(num, cid)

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
            "note": f"Suivi direct indisponible pour {carrier['name']} — ouvre le suivi officiel ou configure une clé API (La Poste / 17TRACK) dans Réglages.",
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
        try:
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            return

    def _send_bytes(self, code: int, body: bytes, content_type: str = "application/octet-stream") -> None:
        try:
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            return

    def _read_raw_body(self, max_bytes: int = sync_store.MAX_PROOF_BYTES) -> bytes:
        raw_len = self.headers.get("Content-Length")
        if raw_len is None:
            raise ValueError("En-tête Content-Length manquant.")
        try:
            length = int(raw_len)
        except ValueError:
            raise ValueError("En-tête Content-Length invalide.")
        if length <= 0:
            raise ValueError("Contenu image vide.")
        if length > max_bytes:
            raise OverflowError("Image trop volumineuse (maximum 10 Mo).")
        data = self.rfile.read(length)
        if len(data) != length:
            raise ValueError("Corps de requête incomplet.")
        return data

    def _extract_proof_filename(self, raw_path: str) -> Optional[str]:
        """Retourne le nom brut si la route vise /sync/proofs/..., sinon None."""
        prefix = "/sync/proofs/"
        if not raw_path.startswith(prefix):
            return None
        return unquote(raw_path[len(prefix):])

    def _handle_proof_upload(self, filename: str) -> None:
        if not self._require_auth():
            return
        try:
            clean = sync_store.validate_proof_filename(filename)
            raw = self._read_raw_body(sync_store.MAX_PROOF_BYTES)
            res = sync_store.save_proof(clean, raw)
            self._send_json(200, res)
        except OverflowError as oe:
            self._send_json(413, {"error": str(oe)})
        except ValueError as ve:
            self._send_json(400, {"error": str(ve)})

    def _read_json(self) -> dict:
        length = int(self.headers.get("Content-Length") or "0")
        if length <= 0 or length > 5_000_000:
            return {}
        raw = self.rfile.read(length)
        return json.loads(raw.decode("utf-8"))

    def _require_auth(self, allow_readonly: bool = False) -> bool:
        if security.is_protected():
            role = security.verify_bearer_role(self.headers.get("Authorization"))
            if role is None:
                self._send_json(401, {"error": "Jeton Bearer requis ou invalide."})
                return False
            if not allow_readonly and role != "admin":
                self._send_json(403, {"error": "Jeton en lecture seule : opération d'écriture refusée."})
                return False
        return True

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
                    "protected": security.is_protected(),
                    "time": datetime.now(timezone.utc).isoformat(),
                })
                return
            if path == "/auth/status":
                self._send_json(200, security.auth_status())
                return
            if path == "/carriers":
                self._send_json(200, {"carriers": public_catalog()})
                return

            if path == "/sync/parcels":
                if not self._require_auth(allow_readonly=True):
                    return
                self._send_json(200, sync_store.get_sync_state())
                return

            if not self._require_auth(allow_readonly=False):
                return

            if path == "/auth/devices":
                code, resp = security.list_devices(self.headers.get("Authorization"))
                self._send_json(code, resp)
            elif path == "/gmail/status":
                self._send_json(200, gmail_status())
            elif path == "/keys/status":
                self._send_json(200, security.keys_status())
            elif path == "/sync/proofs/status":
                if not self._require_auth():
                    return
                self._send_json(200, sync_store.proofs_status())
                return
            elif path == "/watcher/status":
                self._send_json(200, watcher.get_status())
            elif (proof_name := self._extract_proof_filename(self.path.split("?")[0])) is not None:
                try:
                    data = sync_store.load_proof(proof_name)
                except ValueError as ve:
                    self._send_json(400, {"error": str(ve)})
                    return
                if data is None:
                    self._send_json(404, {"error": "Preuve introuvable."})
                    return
                self._send_bytes(200, data, "image/jpeg")
            else:
                self._send_json(404, {"error": "Not found"})
        except (BrokenPipeError, ConnectionResetError):
            return
        except Exception as exc:
            self._send_json(500, {"error": str(exc)[:200]})

    def do_POST(self) -> None:
        raw_path = self.path.split("?")[0]
        path = raw_path.rstrip("/")
        try:
            proof_name = self._extract_proof_filename(raw_path)
            if proof_name is not None:
                self._handle_proof_upload(proof_name)
                return

            if path == "/auth/configure":
                data = self._read_json()
                code, resp = security.configure_auth(
                    action=data.get("action") or "",
                    token=data.get("token"),
                    auth_header=self.headers.get("Authorization"),
                )
                self._send_json(code, resp)
                return

            if path == "/auth/pair/start":
                data = self._read_json()
                code, resp = security.start_device_pairing(device_name=data.get("device_name") or "Apple TV")
                self._send_json(code, resp)
                return

            if path == "/auth/pair/status":
                data = self._read_json()
                code, resp = security.poll_device_pairing(
                    pair_id=data.get("id") or "",
                    device_secret=data.get("device_secret") or "",
                )
                self._send_json(code, resp)
                return

            if path == "/auth/pair/approve":
                if not self._require_auth(allow_readonly=False):
                    return
                data = self._read_json()
                code, resp = security.approve_device_pairing(
                    auth_header=self.headers.get("Authorization"),
                    pair_id=data.get("id"),
                    code=data.get("code"),
                    device_name=data.get("device_name"),
                )
                self._send_json(code, resp)
                return

            if path.startswith("/auth/devices/") and path.endswith("/revoke"):
                if not self._require_auth(allow_readonly=False):
                    return
                dev_id = path[len("/auth/devices/"):-len("/revoke")].strip("/")
                code, resp = security.revoke_device(dev_id, self.headers.get("Authorization"))
                self._send_json(code, resp)
                return

            allow_ro = path in ("/track", "/track/batch")
            if not self._require_auth(allow_readonly=allow_ro):
                return

            data = self._read_json()

            if path == "/ai/predict":
                colis = data.get("colis") if isinstance(data.get("colis"), dict) else data
                hist = data.get("historiqueTransporteur") if isinstance(data.get("historiqueTransporteur"), dict) else None
                self._send_json(200, ai_predict.predire(colis, force=bool(data.get("force")), historique=hist))
                return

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
                exact = bool(data.get("exact"))
                coords = geocode(place, exact=exact)
                if coords:
                    self._send_json(200, {"place": place, "lat": coords[0], "lon": coords[1]})
                else:
                    self._send_json(404, {"error": "Lieu introuvable"})
            elif path == "/gmail/connect":
                addr = data.get("email") or ""
                pw = data.get("app_password") or ""
                self._send_json(200, connect_gmail(addr, pw))
            elif path == "/gmail/sync":
                days = int(data.get("days") or 45)
                res = sync_gmail(days=days)
                if isinstance(res.get("parcels"), list):
                    res["parcels"] = _enrich_gmail_pickup_coords(res["parcels"])
                self._send_json(200, res)
            elif path == "/gmail/disconnect":
                self._send_json(200, disconnect_gmail())
            elif path == "/keys/set":
                lp = data["laposte_key"] if "laposte_key" in data else None
                t17 = data["track17_key"] if "track17_key" in data else None
                st = security.set_api_keys(laposte_key=lp, track17_key=t17)
                with _cache_lock:
                    _track_cache.clear()
                self._send_json(200, st)
            elif path == "/sync/parcels":
                incoming_parcels = data.get("parcels") if isinstance(data.get("parcels"), list) else []
                incoming_deleted = data.get("deleted_ids") if isinstance(data.get("deleted_ids"), dict) else {}
                merged = sync_store.merge_parcels(incoming_parcels, incoming_deleted)
                self._send_json(200, merged)
            elif path == "/watcher/config":
                self._send_json(200, watcher.update_config(data))
            elif path == "/watcher/run":
                res = watcher.run_watch(force=True, track_fn=track_parcel)
                self._send_json(200, res)
            else:
                self._send_json(404, {"error": "Not found"})
        except (BrokenPipeError, ConnectionResetError):
            return
        except ValueError as ve:
            self._send_json(400, {"error": str(ve)})
        except Exception as exc:
            traceback.print_exc()
            self._send_json(500, {"error": str(exc)[:200]})


    def do_PUT(self) -> None:
        raw_path = self.path.split("?")[0]
        try:
            proof_name = self._extract_proof_filename(raw_path)
            if proof_name is not None:
                self._handle_proof_upload(proof_name)
                return
            self._send_json(404, {"error": "Not found"})
        except (BrokenPipeError, ConnectionResetError):
            return
        except Exception as exc:
            traceback.print_exc()
            self._send_json(500, {"error": str(exc)[:200]})

    def do_DELETE(self) -> None:
        raw_path = self.path.split("?")[0]
        try:
            proof_name = self._extract_proof_filename(raw_path)
            if proof_name is not None:
                if not self._require_auth():
                    return
                try:
                    clean = sync_store.validate_proof_filename(proof_name)
                    deleted = sync_store.delete_proof(clean)
                    self._send_json(200, {"ok": True, "filename": clean, "deleted": deleted})
                except ValueError as ve:
                    self._send_json(400, {"error": str(ve)})
                return
            self._send_json(404, {"error": "Not found"})
        except (BrokenPipeError, ConnectionResetError):
            return
        except Exception as exc:
            traceback.print_exc()
            self._send_json(500, {"error": str(exc)[:200]})


def main() -> None:
    server = ThreadingHTTPServer((HOST, PORT), KargoHandler)
    print(f"kargo-server {VERSION} listening on {HOST}:{PORT} ({len(CARRIERS)} carriers)", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
