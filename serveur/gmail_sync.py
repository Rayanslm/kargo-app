"""Synchronisation Gmail IMAP SSL chiffrée pour extraire les colis et numéros de suivi."""
from __future__ import annotations
import email
import imaplib
import json
import os
import re
from datetime import datetime, timedelta, timezone
from email.header import decode_header
from typing import Optional
from cryptography.fernet import Fernet

from carriers import detect_carrier, get_carrier, normalize_number, tracking_url

KEY_PATH = os.environ.get("KARGO_SECRET_KEY", "/opt/kargo-server/secret.key")
STORE_PATH = os.environ.get("KARGO_GMAIL_STORE", "/var/lib/kargo-server/gmail.json")
IMAP_HOST = "imap.gmail.com"
IMAP_PORT = 993

MERCHANT_DOMAINS: dict[str, str] = {
    "amazon": "Amazon",
    "vinted": "Vinted",
    "aliexpress": "AliExpress",
    "shein": "Shein",
    "temu": "Temu",
    "apple": "Apple",
    "fnac": "Fnac",
    "darty": "Darty",
    "cdiscount": "Cdiscount",
    "boulanger": "Boulanger",
    "zara": "Zara",
    "hm.com": "H&M",
    "nike": "Nike",
    "adidas": "Adidas",
    "zalando": "Zalando",
    "asos": "ASOS",
    "sephora": "Sephora",
    "decathlon": "Decathlon",
    "leroymerlin": "Leroy Merlin",
    "ikea": "IKEA",
    "rakuten": "Rakuten",
    "ebay": "eBay",
    "leboncoin": "Leboncoin",
    "backmarket": "Back Market",
    "colissimo": "Colissimo",
    "laposte": "La Poste",
    "chronopost": "Chronopost",
    "mondialrelay": "Mondial Relay",
    "relaiscolis": "Relais Colis",
    "colisprive": "Colis Privé",
    "dpd": "DPD",
    "gls": "GLS",
    "ups": "UPS",
    "fedex": "FedEx",
    "dhl": "DHL",
    "cainiao": "Cainiao",
    "vintedgo": "Vinted Go",
}

EXTRACTION_PATTERNS: list[tuple[str, Optional[str]]] = [
    (r"\b(1Z[0-9A-Z]{16})\b", "ups"),
    (r"\b(TBA\d{12}|TBC\d{12}|TBM\d{12})\b", "amazon"),
    (r"\b(YT\d{16})\b", "yunexpress"),
    (r"\b(LP\d{14,18})\b", "cainiao"),
    (r"\b(CNFR\d{10,16})\b", "cainiao"),
    (r"\b(4PX\d{12,18})\b", "fourpx"),
    (r"\b(YW\d{12,18})\b", "yanwen"),
    (r"\b(0034\d{16})\b", "dhl_paket"),
    (r"\b(JJD\d{18}|JD\d{18})\b", "dhl_express"),
    (r"\b((?:94|93|92|95)\d{18,20})\b", "usps"),
    (r"\b(3S[A-Z0-9]{11,16})\b", "postnl"),
    (r"\b(3232\d{18,22})\b", "bpost"),
    (r"\b((?:6A|6C|6L|6M|6N|6P|6Q|6R|6S|6T|6U|6V|6W|6X|6Y|6Z|7A|7C|7D|7G|7H|7J|7K|7L|7M|7N|7P|7Q|7R|7S|7T|7U|7V|7W|7X|7Y|7Z|8G|8J|8K|8L|8M|8N|8P|8Q|8R|8S|8T|8U|8V|8W|8X|8Y|8Z|9G|9J|9K|9L|9M|9N|9V|9W)\d{11})\b", "colissimo"),
    (r"\b((?:XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ)[0-9]{9}[A-Z]{2})\b", "chronopost"),
    (r"\b([A-Z]{2}\d{9}(?:FR|GB|DE|ES|IT|NL|BE|CH|CA|US|CN|HK|SG|JP))\b", None),
    (r"\b(VG[0-9A-Z]{8,16})\b", "vintedgo"),
    (r"\b(MR\d{8,10})\b", "mondialrelay"),
    (r"\b(RC\d{8,12})\b", "relaiscolis"),
    (r"(?:n[°o]?\s*de\s*suivi|num[eé]ro\s*de\s*suivi|tracking\s*(?:number|code|id|#)|suivre\s*(?:mon|votre)\s*colis|num[eé]ro\s*de\s*colis|colis\s*n[°o]?)\s*[:#\-]?\s*([A-Z0-9]{8,26})", None),
]

SUBJECT_SHIPPING_WORDS = re.compile(
    r"(colis|suivi|livraison|exp[eé]di[eé]|exp[eé]dition|envoy[eé]|en transit|en cours de livraison|livr[eé]|point relais|tracking|shipped|shipment|dispatched|delivery|out for delivery|delivered|parcel|package|order shipped)",
    re.IGNORECASE,
)


def _get_fernet() -> Fernet:
    os.makedirs(os.path.dirname(KEY_PATH), exist_ok=True)
    if not os.path.exists(KEY_PATH):
        key = Fernet.generate_key()
        with open(KEY_PATH, "wb") as f:
            f.write(key)
        os.chmod(KEY_PATH, 0o600)
    with open(KEY_PATH, "rb") as f:
        return Fernet(f.read().strip())


def _mask_email(addr: str) -> str:
    if "@" not in addr:
        return "***"
    local, dom = addr.split("@", 1)
    masked = (local[0] + "***") if len(local) <= 2 else (local[0] + "***" + local[-1])
    return f"{masked}@{dom}"


def _load_store() -> dict:
    if not os.path.exists(STORE_PATH):
        return {}
    try:
        with open(STORE_PATH, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


def _save_store(data: dict) -> None:
    os.makedirs(os.path.dirname(STORE_PATH), exist_ok=True)
    tmp = STORE_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.chmod(tmp, 0o600)
    os.replace(tmp, STORE_PATH)


def _decode_str(value: Optional[str]) -> str:
    if not value:
        return ""
    parts = decode_header(value)
    out = []
    for chunk, enc in parts:
        if isinstance(chunk, bytes):
            try:
                out.append(chunk.decode(enc or "utf-8", errors="replace"))
            except Exception:
                out.append(chunk.decode("latin-1", errors="replace"))
        else:
            out.append(str(chunk))
    return "".join(out)


def _extract_body_text(msg: email.message.Message) -> str:
    texts = []
    if msg.is_multipart():
        for part in msg.walk():
            ctype = part.get_content_type()
            disp = str(part.get("Content-Disposition") or "")
            if "attachment" in disp.lower():
                continue
            if ctype in ("text/plain", "text/html"):
                payload = part.get_payload(decode=True)
                if not payload:
                    continue
                charset = part.get_content_charset() or "utf-8"
                try:
                    raw = payload.decode(charset, errors="replace")
                except Exception:
                    raw = payload.decode("latin-1", errors="replace")
                if ctype == "text/html":
                    raw = re.sub(r"<style[^>]*>.*?</style>", " ", raw, flags=re.S | re.I)
                    raw = re.sub(r"<script[^>]*>.*?<\/script>", " ", raw, flags=re.S | re.I)
                    raw = re.sub(r"<[^>]+>", " ", raw)
                texts.append(raw)
    else:
        payload = msg.get_payload(decode=True)
        if payload:
            charset = msg.get_content_charset() or "utf-8"
            try:
                raw = payload.decode(charset, errors="replace")
            except Exception:
                raw = payload.decode("latin-1", errors="replace")
            if msg.get_content_type() == "text/html":
                raw = re.sub(r"<[^>]+>", " ", raw)
            texts.append(raw)
    combined = "\n".join(texts)
    return re.sub(r"\s+", " ", combined)[:16000]


def _infer_merchant(sender: str, subject: str) -> str:
    hay = f"{sender} {subject}".lower()
    for key, label in MERCHANT_DOMAINS.items():
        if key in hay:
            return label
    m = re.match(r'\s*"?([^"<]+)"?\s*<', sender or "")
    if m:
        name = m.group(1).strip()
        if 2 <= len(name) <= 32:
            return name
    return "Marchand"


def _looks_like_false_positive(candidate: str) -> bool:
    c = normalize_number(candidate)
    if len(c) < 8 or len(c) > 26:
        return True
    if c.isalpha():
        return True
    if len(set(c)) <= 2:
        return True
    bad_words = {
        "TRACKING", "DELIVERY", "SHIPMENT", "PACKAGE", "CONFIRMED",
        "EXPEDITION", "LIVRAISON", "COMMANDES", "HTTPSWWW",
    }
    if any(w in c for w in bad_words):
        return True
    if re.match(r"^0[1-7]\d{8}$", c):
        return True
    if re.match(r"^202\d[01]\d[0-3]\d$", c):
        return True
    return False


def connect_gmail(addr: str, app_password: str) -> dict:
    clean_addr = (addr or "").strip()
    clean_pw = re.sub(r"\s+", "", app_password or "")
    if not clean_addr or "@" not in clean_addr:
        raise ValueError("Adresse Gmail invalide.")
    if len(clean_pw) < 8:
        raise ValueError("Mot de passe d'application invalide (16 caractères recommandés).")

    imap = imaplib.IMAP4_SSL(IMAP_HOST, IMAP_PORT, timeout=15)
    try:
        imap.login(clean_addr, clean_pw)
        imap.logout()
    except imaplib.IMAP4.error:
        raise ValueError("Connexion Gmail refusée. Vérifie l'adresse et utilise un mot de passe d'application Google (pas ton mot de passe habituel).")
    except Exception:
        raise ValueError("Impossible de joindre imap.gmail.com.")

    fernet = _get_fernet()
    enc_pw = fernet.encrypt(clean_pw.encode("utf-8")).decode("ascii")
    store = {
        "email": clean_addr,
        "password_enc": enc_pw,
        "connected_at": datetime.now(timezone.utc).isoformat(),
        "last_sync": None,
        "found_count": 0,
        "last_error": None,
    }
    _save_store(store)
    return gmail_status()


def disconnect_gmail() -> dict:
    if os.path.exists(STORE_PATH):
        os.remove(STORE_PATH)
    return gmail_status()


def gmail_status() -> dict:
    store = _load_store()
    if not store or not store.get("password_enc"):
        return {
            "connected": False,
            "email_masked": None,
            "last_sync": None,
            "found_count": 0,
            "error": None,
        }
    return {
        "connected": True,
        "email_masked": _mask_email(store.get("email", "")),
        "last_sync": store.get("last_sync"),
        "found_count": store.get("found_count", 0),
        "error": store.get("last_error"),
    }


def _clean_title(subject: str, merchant: str) -> str:
    s = re.sub(r"^(Re:|Fwd:|TR:)\s*", "", subject or "", flags=re.I).strip()
    s = re.sub(r"\s+", " ", s)
    if len(s) > 64:
        s = s[:61].rstrip() + "…"
    return s or f"Colis {merchant}"


def sync_gmail(days: int = 45) -> dict:
    store = _load_store()
    if not store or not store.get("password_enc"):
        raise ValueError("Gmail n'est pas connecté.")

    days = max(1, min(int(days or 45), 180))
    fernet = _get_fernet()
    addr = store["email"]
    pw = fernet.decrypt(store["password_enc"].encode("ascii")).decode("utf-8")

    since_date = (datetime.now(timezone.utc) - timedelta(days=days)).strftime("%d-%b-%Y")
    found: dict[str, dict] = {}
    scanned = 0

    imap = imaplib.IMAP4_SSL(IMAP_HOST, IMAP_PORT, timeout=20)
    try:
        imap.login(addr, pw)
        imap.select("INBOX", readonly=True)
        status, data = imap.search(None, f'(SINCE "{since_date}")')
        if status != "OK" or not data or not data[0]:
            store["last_sync"] = datetime.now(timezone.utc).isoformat()
            store["found_count"] = 0
            store["last_error"] = None
            _save_store(store)
            return {"scanned": 0, "parcels": [], "synced_at": store["last_sync"]}

        all_ids = data[0].split()
        recent_ids = all_ids[-180:]
        recent_ids.reverse()

        for msg_id in recent_ids:
            h_status, h_data = imap.fetch(msg_id, "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])")
            if h_status != "OK" or not h_data or not isinstance(h_data[0], tuple):
                continue
            header_msg = email.message_from_bytes(h_data[0][1])
            subject = _decode_str(header_msg.get("Subject"))
            sender = _decode_str(header_msg.get("From"))
            date_hdr = header_msg.get("Date") or ""

            is_merchant = any(k in f"{sender} {subject}".lower() for k in MERCHANT_DOMAINS)
            is_shipping = bool(SUBJECT_SHIPPING_WORDS.search(subject))
            if not (is_merchant or is_shipping):
                continue

            scanned += 1
            f_status, f_data = imap.fetch(msg_id, "(RFC822)")
            if f_status != "OK" or not f_data or not isinstance(f_data[0], tuple):
                continue
            msg = email.message_from_bytes(f_data[0][1])
            body = _extract_body_text(msg)
            haystack = f"{subject}\n{body}"

            iso_date = datetime.now(timezone.utc).isoformat()
            try:
                dt = email.utils.parsedate_to_datetime(date_hdr)
                if dt.tzinfo is None:
                    dt = dt.replace(tzinfo=timezone.utc)
                iso_date = dt.astimezone(timezone.utc).isoformat()
            except Exception:
                pass

            merchant = _infer_merchant(sender, subject)
            title = _clean_title(subject, merchant)

            for pattern, forced_carrier in EXTRACTION_PATTERNS:
                for m in re.finditer(pattern, haystack, flags=re.IGNORECASE):
                    raw_code = m.group(1)
                    code = normalize_number(raw_code)
                    if _looks_like_false_positive(code):
                        continue
                    if not any(ch.isdigit() for ch in code):
                        continue
                    if code in found:
                        continue
                    carrier = detect_carrier(code)
                    if forced_carrier and carrier["id"] == "other":
                        carrier = get_carrier(forced_carrier)
                    if carrier["id"] == "other" and not is_shipping:
                        continue
                    found[code] = {
                        "tracking_number": code,
                        "carrier": carrier["id"],
                        "carrier_name": carrier["name"],
                        "merchant": merchant,
                        "title": title,
                        "email_subject": subject[:120],
                        "email_date": iso_date,
                        "tracking_url": tracking_url(code, carrier["id"]),
                    }

        imap.logout()
    except Exception as exc:
        store["last_error"] = str(exc)[:180]
        _save_store(store)
        raise

    parcels = sorted(found.values(), key=lambda x: x["email_date"], reverse=True)
    store["last_sync"] = datetime.now(timezone.utc).isoformat()
    store["found_count"] = len(parcels)
    store["last_error"] = None
    _save_store(store)
    return {"scanned": scanned, "parcels": parcels, "synced_at": store["last_sync"]}
