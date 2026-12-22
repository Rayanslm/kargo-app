"""Synchronisation Gmail IMAP SSL chiffrée pour extraire les colis et numéros de suivi."""
from __future__ import annotations
import email
import email.utils
import html as html_lib
import imaplib
import json
import os
import re
from datetime import datetime, timedelta, timezone
from email.header import decode_header
from typing import Optional
from urllib.parse import parse_qs, unquote, urlparse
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
    "mondial relay": "Mondial Relay",
    "relaiscolis": "Relais Colis",
    "relais colis": "Relais Colis",
    "colisprive": "Colis Privé",
    "colis prive": "Colis Privé",
    "dpd": "DPD",
    "gls": "GLS",
    "ups": "UPS",
    "fedex": "FedEx",
    "dhl": "DHL",
    "cainiao": "Cainiao",
    "vintedgo": "Vinted Go",
    "inpost": "InPost",
    "bpost": "bpost",
    "postnl": "PostNL",
    "evri": "Evri",
    "geodis": "Geodis",
    "schenker": "DB Schenker",
}

# Patterns sensibles à la casse pour les codes transporteurs (évite que des mots minuscules matchent)
EXTRACTION_PATTERNS: list[tuple[re.Pattern[str], Optional[str], bool]] = [
    # (regex, carrier_hint, requires_context)
    (re.compile(r"\b(1Z[0-9A-Z]{16})\b"), "ups", False),
    (re.compile(r"\b(TBA\d{12}|TBC\d{12}|TBM\d{12})\b"), "amazon", False),
    (re.compile(r"\b(FR\d{11}[A-Z]{2})\b"), "chronopost", False),
    (re.compile(r"\b(YT\d{16}|YUN\d{14,18})\b"), "yunexpress", False),
    (re.compile(r"\b(LP\d{14,18}|CNFR\d{10,16})\b"), "cainiao", False),
    (re.compile(r"\b(4PX\d{12,18})\b"), "fourpx", False),
    (re.compile(r"\b(YW\d{12,18})\b"), "yanwen", False),
    (re.compile(r"\b(0034\d{16})\b"), "dhl_paket", False),
    (re.compile(r"\b(JJD\d{18}|JD\d{18})\b"), "dhl_express", False),
    (re.compile(r"\b((?:94|93|92|95)\d{18,20})\b"), "usps", False),
    (re.compile(r"\b(3S[A-Z0-9]{11,16})\b"), "postnl", False),
    (re.compile(r"\b(3232\d{18,22})\b"), "bpost", False),
    (re.compile(r"\b([6789][A-Z]\d{11})\b"), "colissimo", False),
    (re.compile(r"\b((?:XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ|ET|EX)\d{9}[A-Z]{2})\b"), "chronopost", False),
    (re.compile(r"\b([A-Z]{2}\d{9}(?:FR|GB|DE|ES|IT|NL|BE|CH|CA|US|CN|HK|SG|JP))\b"), None, False),
    (re.compile(r"\b(H0[0-9A-Z]{14})\b"), "evri", False),
    (re.compile(r"\b(VG[0-9A-Z]{8,16}|VINT[0-9A-Z]{6,14})\b"), "vintedgo", False),
    (re.compile(r"\b(6\d{23}|IP\d{10,16})\b"), "inpost", False),
    (re.compile(r"\b(MR\d{8,10})\b"), "mondialrelay", False),
    (re.compile(r"\b(RC\d{8,12}|[A-Z]{1,2}\d{8,10}RC)\b"), "relaiscolis", False),
    (re.compile(r"\b([QC]\d{11}|5\d{16})\b"), "colisprive", False),
    (re.compile(r"\b(Z\d{7,10})\b"), "gls", False),
    (re.compile(r"\b(GE\d{9}WW)\b"), "tnt", False),
    (re.compile(r"\b(DT\d{12})\b"), "fedex", False),
    (re.compile(r"\b(JT\d{12,16})\b"), "jtexpress", False),
    (re.compile(r"\b(SH[A-Z]{0,2}\d{12,16})\b"), "shein", False),
    (re.compile(r"\b(0\d{13})\b"), "dpd", True),
    (re.compile(r"\b(\d{14})\b"), "dpd", True),
    (re.compile(r"\b(\d{11})\b"), "gls", True),
    (re.compile(r"\b(\d{8})\b"), "mondialrelay", True),
    (re.compile(r"(?i:n[°o]?\s*de\s*suivi|num[eé]ro\s*de\s*suivi|tracking\s*(?:number|code|id|#)|suivre\s*(?:mon|votre)\s*colis|num[eé]ro\s*de\s*colis|colis\s*n[°o]?|exp[eé]dition\s*n[°o]?)\s*[:#\-]?\s*([A-Z0-9]{8,26})"), None, False),
]

URL_TRACKING_PARAMS = {
    "code", "tracking", "tracking-id", "trackingnumber", "tracking_number",
    "tracknum", "trknbr", "numeroexpedition", "listenumeroslt", "mailnolist",
    "mailnos", "match", "number", "ref", "refnumber", "itemcode", "piececode",
    "nums", "tlabels", "id", "parcelid", "numcolis", "cons",
}

URL_TRACKING_PATH_RX = re.compile(
    r"/(?:tracking|trace|parcel|suivi|detail|risultati-spedizioni|idships)/([A-Z0-9]{8,26})(?:[/?#]|$)",
    re.IGNORECASE,
)

HREF_RX = re.compile(r"""href\s*=\s*["']([^"']+)["']""", re.IGNORECASE)

SUBJECT_SHIPPING_WORDS = re.compile(
    r"(colis|suivi|livraison|exp[eé]di[eé]|exp[eé]dition|envoy[eé]|en transit|en cours de livraison|livr[eé]|point relais|consigne|locker|tracking|shipped|shipment|dispatched|delivery|out for delivery|delivered|parcel|package|order shipped)",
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


def _decode_bytes(payload: bytes, charset: Optional[str]) -> str:
    for enc in (charset or "utf-8", "utf-8", "latin-1"):
        try:
            return payload.decode(enc, errors="replace")
        except Exception:
            continue
    return payload.decode("latin-1", errors="replace")


def _clean_html_preserving_links(raw_html: str) -> tuple[str, list[str]]:
    """Extrait tous les liens <a href> avant de retirer les balises HTML, scripts et styles."""
    links: list[str] = []
    for m in HREF_RX.finditer(raw_html):
        href = html_lib.unescape(m.group(1)).strip()
        if href.startswith(("http://", "https://")):
            links.append(href)
    cleaned = re.sub(r"<style[^>]*>.*?</style>", " ", raw_html, flags=re.S | re.I)
    cleaned = re.sub(r"<script[^>]*>.*?<\/script>", " ", cleaned, flags=re.S | re.I)
    cleaned = re.sub(r"<!--.*?-->", " ", cleaned, flags=re.S)
    cleaned = re.sub(r"<[^>]+>", " ", cleaned)
    cleaned = html_lib.unescape(cleaned)
    return cleaned, links


def _extract_codes_from_links(links: list[str]) -> list[tuple[str, Optional[str]]]:
    """Extrait les codes de suivi directement depuis les URLs des transporteurs."""
    results: list[tuple[str, Optional[str]]] = []
    known_hosts = (
        "laposte.fr", "chronopost.fr", "mondialrelay.fr", "relaiscolis.com",
        "colisprive.com", "dpd.fr", "dpd.de", "gls-group.", "ups.com",
        "fedex.com", "dhl.", "amazon.", "vintedgo.com", "cainiao.com",
        "yuntrack.com", "yw56.com.cn", "4px.com", "inpost.fr", "bpost.cloud",
        "postnl.nl", "evri.com", "17track.net", "tnt.com", "geodis.com",
        "dbschenker.com", "correos.es", "poste.it", "post.ch", "usps.com",
        "royalmail.com", "canadapost",
    )
    for link in links:
        try:
            u = urlparse(unquote(link))
            host = (u.netloc or "").lower()
            is_carrier_link = any(h in host for h in known_hosts)
            if not is_carrier_link:
                continue
            qs = parse_qs(u.query)
            for k, vals in qs.items():
                if k.lower() in URL_TRACKING_PARAMS:
                    for v in vals:
                        for part in re.split(r"[,;\s]+", v):
                            code = normalize_number(part)
                            if code and not _looks_like_false_positive(code):
                                results.append((code, None))
            m_path = URL_TRACKING_PATH_RX.search(u.path)
            if m_path:
                code = normalize_number(m_path.group(1))
                if code and not _looks_like_false_positive(code):
                    results.append((code, None))
        except Exception:
            continue
    return results


def _extract_body_and_links(msg: email.message.Message) -> tuple[str, list[str]]:
    texts: list[str] = []
    links: list[str] = []
    parts = list(msg.walk()) if msg.is_multipart() else [msg]
    for part in parts:
        if part.is_multipart():
            continue
        ctype = (part.get_content_type() or "").lower()
        disp = str(part.get("Content-Disposition") or "").lower()
        if "attachment" in disp:
            continue
        if ctype not in ("text/plain", "text/html"):
            continue
        payload = part.get_payload(decode=True)
        if not payload:
            continue
        raw = _decode_bytes(payload, part.get_content_charset())
        if ctype == "text/html":
            cleaned, part_links = _clean_html_preserving_links(raw)
            texts.append(cleaned)
            links.extend(part_links)
        else:
            texts.append(html_lib.unescape(raw))
    combined = re.sub(r"\s+", " ", "\n".join(texts))[:20000]
    return combined, links


def _find_text_part_ids_from_bodystructure(raw_struct: str) -> list[str]:
    """Parse légèrement le BODYSTRUCTURE IMAP pour ne récupérer que les parties TEXT/PLAIN et TEXT/HTML."""
    part_ids: list[str] = []

    def tokenize(s: str) -> list[str]:
        tokens: list[str] = []
        i, n = 0, len(s)
        while i < n:
            ch = s[i]
            if ch.isspace():
                i += 1
            elif ch in "()":
                tokens.append(ch)
                i += 1
            elif ch == '"':
                j = i + 1
                buf = []
                while j < n:
                    if s[j] == "\\" and j + 1 < n:
                        buf.append(s[j + 1])
                        j += 2
                    elif s[j] == '"':
                        j += 1
                        break
                    else:
                        buf.append(s[j])
                        j += 1
                tokens.append('"' + "".join(buf) + '"')
                i = j
            else:
                j = i
                while j < n and not s[j].isspace() and s[j] not in "()":
                    j += 1
                tokens.append(s[i:j])
                i = j
        return tokens

    def parse(tokens: list[str], idx: int):
        if idx >= len(tokens) or tokens[idx] != "(":
            return None, idx + 1
        idx += 1
        items = []
        while idx < len(tokens) and tokens[idx] != ")":
            if tokens[idx] == "(":
                sub, idx = parse(tokens, idx)
                items.append(sub)
            else:
                t = tokens[idx]
                if len(t) >= 2 and t[0] == '"' and t[-1] == '"':
                    t = t[1:-1]
                items.append(t)
                idx += 1
        return items, idx + 1

    def walk(node, prefix: str = "") -> None:
        if not isinstance(node, list) or not node:
            return
        if isinstance(node[0], list):
            child_idx = 0
            for item in node:
                if isinstance(item, list):
                    child_idx += 1
                    sub_prefix = f"{prefix}.{child_idx}" if prefix else str(child_idx)
                    walk(item, sub_prefix)
                else:
                    break
        else:
            if len(node) >= 2 and isinstance(node[0], str) and isinstance(node[1], str):
                mtype = node[0].upper()
                msub = node[1].upper()
                if mtype == "TEXT" and msub in ("PLAIN", "HTML"):
                    part_ids.append(prefix or "1")
                elif mtype == "MESSAGE" and msub == "RFC822" and len(node) > 8 and isinstance(node[8], list):
                    walk(node[8], prefix or "1")

    try:
        tokens = tokenize(raw_struct)
        tree, _ = parse(tokens, 0)
        walk(tree, "")
    except Exception:
        return []
    return part_ids[:6]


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
        "EXPEDITION", "LIVRAISON", "COMMANDES", "HTTPSWWW", "INVOICE",
        "FACTURE", "RECEIPT", "SUPPORT",
    }
    if any(w in c for w in bad_words):
        return True
    if re.match(r"^0[1-7]\d{8}$", c):
        return True
    if re.match(r"^202\d[01]\d[0-3]\d$", c):
        return True
    if re.match(r"^202\d\d{6}$", c):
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
    except imaplib.IMAP4.error:
        raise ValueError("Connexion Gmail refusée. Vérifie l'adresse et utilise un mot de passe d'application Google (pas ton mot de passe habituel).")
    except Exception:
        raise ValueError("Impossible de joindre imap.gmail.com.")
    finally:
        try:
            imap.logout()
        except Exception:
            pass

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


def _select_mailbox(imap: imaplib.IMAP4_SSL) -> str:
    for folder in ('"[Gmail]/All Mail"', '"[Gmail]/Tous les messages"', "INBOX"):
        try:
            st, _ = imap.select(folder, readonly=True)
            if st == "OK":
                return folder
        except Exception:
            continue
    imap.select("INBOX", readonly=True)
    return "INBOX"


def _search_candidate_ids(imap: imaplib.IMAP4_SSL, days: int) -> list[bytes]:
    gm_query = (
        f'newer_than:{days}d ('
        'colis OR suivi OR livraison OR expedie OR expedition OR tracking OR '
        'shipped OR delivery OR parcel OR shipment OR Chronopost OR Colissimo OR '
        'Mondial OR Vinted OR Amazon OR DPD OR GLS OR UPS OR FedEx OR DHL OR '
        'InPost OR Cainiao OR Relais OR bpost OR PostNL OR AliExpress OR Shein OR Temu'
        ')'
    )
    try:
        status, data = imap.search("UTF-8", "X-GM-RAW", f'"{gm_query}"')
        if status == "OK" and data and data[0]:
            return data[0].split()
    except Exception:
        pass
    since_date = (datetime.now(timezone.utc) - timedelta(days=days)).strftime("%d-%b-%Y")
    status, data = imap.search(None, f'(SINCE "{since_date}")')
    if status == "OK" and data and data[0]:
        return data[0].split()
    return []


def _fetch_message_text_and_links(imap: imaplib.IMAP4_SSL, msg_id: bytes) -> tuple[str, list[str]]:
    """Télécharge uniquement les parties text/plain et text/html (jamais les pièces jointes lourdes)."""
    try:
        bs_status, bs_data = imap.fetch(msg_id, "(BODYSTRUCTURE)")
        if bs_status == "OK" and bs_data:
            raw_bs = b""
            for item in bs_data:
                if isinstance(item, bytes):
                    raw_bs += item
                elif isinstance(item, tuple):
                    raw_bs += item[0]
            part_ids = _find_text_part_ids_from_bodystructure(raw_bs.decode("latin-1", errors="replace"))
            if part_ids:
                query = "(" + " ".join(f"BODY.PEEK[{pid}]" for pid in part_ids) + ")"
                f_status, f_data = imap.fetch(msg_id, query)
                if f_status == "OK" and f_data:
                    texts: list[str] = []
                    links: list[str] = []
                    for item in f_data:
                        if not isinstance(item, tuple) or len(item) < 2:
                            continue
                        raw_part = item[1]
                        if not raw_part:
                            continue
                        # Tentative de décodage UTF-8 puis latin-1
                        txt = _decode_bytes(raw_part, "utf-8")
                        if "<html" in txt.lower() or "<a " in txt.lower() or "<div" in txt.lower() or "<table" in txt.lower():
                            cleaned, part_links = _clean_html_preserving_links(txt)
                            texts.append(cleaned)
                            links.extend(part_links)
                        else:
                            texts.append(html_lib.unescape(txt))
                    return re.sub(r"\s+", " ", "\n".join(texts))[:20000], links
    except Exception:
        pass

    # Fallback sûr uniquement si l'e-mail est raisonnablement léger (< 1,5 Mo)
    f_status, f_data = imap.fetch(msg_id, "(RFC822)")
    if f_status != "OK" or not f_data or not isinstance(f_data[0], tuple):
        return "", []
    msg = email.message_from_bytes(f_data[0][1])
    return _extract_body_and_links(msg)


def sync_gmail(days: int = 45) -> dict:
    store = _load_store()
    if not store or not store.get("password_enc"):
        raise ValueError("Gmail n'est pas connecté.")

    days = max(1, min(int(days or 45), 180))
    fernet = _get_fernet()
    addr = store["email"]
    pw = fernet.decrypt(store["password_enc"].encode("ascii")).decode("utf-8")

    found: dict[str, dict] = {}
    scanned = 0

    imap = imaplib.IMAP4_SSL(IMAP_HOST, IMAP_PORT, timeout=25)
    try:
        imap.login(addr, pw)
        _select_mailbox(imap)
        all_ids = _search_candidate_ids(imap, days)
        if not all_ids:
            store["last_sync"] = datetime.now(timezone.utc).isoformat()
            store["found_count"] = 0
            store["last_error"] = None
            _save_store(store)
            return {"scanned": 0, "parcels": [], "synced_at": store["last_sync"]}

        recent_ids = all_ids[-200:]
        recent_ids.reverse()

        # Fetch groupé des en-têtes par paquets de 50
        candidates: list[tuple[bytes, str, str, str, bool]] = []
        for start in range(0, len(recent_ids), 50):
            batch = recent_ids[start:start + 50]
            id_set = b",".join(batch)
            h_status, h_data = imap.fetch(id_set, "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)] RFC822.SIZE)")
            if h_status != "OK" or not h_data:
                continue
            for item in h_data:
                if not isinstance(item, tuple) or len(item) < 2:
                    continue
                meta = item[0].decode("latin-1", errors="replace")
                m_id = re.match(r"^\s*(\d+)", meta)
                if not m_id:
                    continue
                msg_id = m_id.group(1).encode("ascii")
                m_sz = re.search(r"RFC822\.SIZE\s+(\d+)", meta)
                if m_sz and int(m_sz.group(1)) > 2_500_000:
                    continue
                header_msg = email.message_from_bytes(item[1])
                subject = _decode_str(header_msg.get("Subject"))
                sender = _decode_str(header_msg.get("From"))
                date_hdr = header_msg.get("Date") or ""
                is_merchant = any(k in f"{sender} {subject}".lower() for k in MERCHANT_DOMAINS)
                is_shipping = bool(SUBJECT_SHIPPING_WORDS.search(subject))
                if not (is_merchant or is_shipping):
                    continue
                candidates.append((msg_id, subject, sender, date_hdr, is_shipping))

        for msg_id, subject, sender, date_hdr, is_shipping in candidates:
            scanned += 1
            body, links = _fetch_message_text_and_links(imap, msg_id)
            haystack = f"{subject}\n{body}"
            hay_lower = haystack.lower()
            has_shipping_context = is_shipping or bool(SUBJECT_SHIPPING_WORDS.search(hay_lower))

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

            def register(raw_code: str, forced_carrier: Optional[str]) -> None:
                code = normalize_number(raw_code)
                if _looks_like_false_positive(code):
                    return
                if not any(ch.isdigit() for ch in code):
                    return
                if code in found:
                    return
                carrier = detect_carrier(code)
                if forced_carrier and carrier["id"] == "other":
                    carrier = get_carrier(forced_carrier)
                if carrier["id"] == "other" and not is_shipping:
                    return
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

            # 1) Codes extraits directement des liens <a href="..."> (très fiables)
            for code, hint in _extract_codes_from_links(links):
                register(code, hint)

            # 2) Codes extraits du texte nettoyé (sensibles à la casse)
            for rx, forced_carrier, req_ctx in EXTRACTION_PATTERNS:
                if req_ctx and not has_shipping_context:
                    continue
                if req_ctx and forced_carrier == "mondialrelay" and "mondial" not in hay_lower:
                    continue
                if req_ctx and forced_carrier == "dpd" and "dpd" not in hay_lower:
                    continue
                if req_ctx and forced_carrier == "gls" and "gls" not in hay_lower:
                    continue
                for m in rx.finditer(haystack):
                    register(m.group(1), forced_carrier)
    except Exception as exc:
        store["last_error"] = str(exc)[:180]
        _save_store(store)
        raise
    finally:
        try:
            imap.logout()
        except Exception:
            pass

    parcels = sorted(found.values(), key=lambda x: x["email_date"], reverse=True)
    store["last_sync"] = datetime.now(timezone.utc).isoformat()
    store["found_count"] = len(parcels)
    store["last_error"] = None
    _save_store(store)
    return {"scanned": scanned, "parcels": parcels, "synced_at": store["last_sync"]}
