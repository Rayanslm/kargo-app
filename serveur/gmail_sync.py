"""Synchronisation Gmail IMAP SSL chiffrée avec extraction automatique des codes de retrait, dates limites et marchands."""
from __future__ import annotations
import email
import email.utils
import fcntl
import html as html_lib
import imaplib
import json
import os
import re
import tempfile
import threading
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from email.header import decode_header
from typing import Optional
from urllib.parse import parse_qs, unquote, urlparse
from cryptography.fernet import Fernet

from carriers import detect_carrier, get_carrier, normalize_number, tracking_url, infer_carrier_from_context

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
    "h&m": "H&M",
    "nike": "Nike",
    "adidas": "Adidas",
    "zalando": "Zalando",
    "asos": "ASOS",
    "sephora": "Sephora",
    "decathlon": "Decathlon",
    "leroymerlin": "Leroy Merlin",
    "leroy merlin": "Leroy Merlin",
    "ikea": "IKEA",
    "rakuten": "Rakuten",
    "ebay": "eBay",
    "leboncoin": "Leboncoin",
    "backmarket": "Back Market",
    "back market": "Back Market",
    "colissimo": "Colissimo",
    "laposte": "La Poste",
    "la poste": "La Poste",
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
    "vinted go": "Vinted Go",
    "inpost": "InPost",
    "bpost": "bpost",
    "postnl": "PostNL",
    "evri": "Evri",
    "geodis": "Geodis",
    "schenker": "DB Schenker",
    "shop2shop": "Shop2Shop",
    "pickup": "Pickup",
    "cchezvous": "Vir / C Chez Vous",
    "c chez vous": "Vir / C Chez Vous",
    "heppner": "Heppner",
    "stuart": "Stuart",
    "urby": "Urby",
    "myhermes": "Hermes DE",
    "seur": "SEUR",
    "mrw": "MRW",
    "brt": "BRT (Bartolini)",
    "bartolini": "BRT (Bartolini)",
    "packeta": "Packeta",
    "zasilkovna": "Packeta",
    "postnord": "PostNord",
    "ctt": "CTT",
    "anpost": "An Post",
    "an post": "An Post",
    "parcelforce": "Parcelforce",
    "yodel": "Yodel",
    "aramex": "Aramex",
    "auspost": "Australia Post",
    "japanpost": "Japan Post",
    "purolator": "Purolator",
    "asendia": "Asendia",
    "landmarkglobal": "Landmark Global",
    "sunyou": "SunYou",
    "cne": "CNE Express",
    "chinapost": "China Post",
    "singpost": "Singapore Post",
    "sf-express": "SF Express",
    "sf-international": "SF Express",
    "wanbexpress": "Wanb Express",
    "gofo": "Temu / GOFO",
    "koreapost": "Korea Post",
    "hongkongpost": "Hong Kong Post",
    "correos": "Correos",
    "poste.it": "Poste Italiane",
    "post.ch": "Swiss Post",
    "canadapost": "Canada Post",
    "royalmail": "Royal Mail",
    "usps": "USPS",
    "tnt": "TNT",
    "yunexpress": "YunExpress",
    "yanwen": "Yanwen",
    "4px": "4PX",
    "jtexpress": "J&T Express",
}

# Exclusion explicite des livraisons repas / VTC (Uber, Uber Eats, Deliveroo, Just Eat)
EXCLUDED_DELIVERY_RX = re.compile(
    r"(?<!\w)(?:uber\s*eats|uber|deliveroo|just\s*eat|glovo)(?!\w)",
    re.IGNORECASE,
)

# Expéditeurs / services explicitement non-colis (banque, coffre-fort numérique)
EXCLUDED_NON_PARCEL_SENDER_RX = re.compile(
    r"(?<!\w)(?:la\s*banque\s*postale|labanquepostale|digiposte)(?!\w)",
    re.IGNORECASE,
)

# Patterns sensibles à la casse pour les codes transporteurs
# Tuple: (regex, forced_carrier, is_loose)
# - is_loose=False (Tier A) : format transporteur structuré, nécessite contexte livraison proche ou lien officiel.
# - is_loose=True  (Tier B) : format numérique/court ambigu, nécessite lien officiel ou libellé explicite de suivi + mention transporteur.
EXTRACTION_PATTERNS: list[tuple[re.Pattern[str], Optional[str], bool]] = [
    (re.compile(r"\b(1Z[0-9A-Z]{16})\b"), "ups", False),
    (re.compile(r"\b(TBA\d{12}|TBC\d{12}|TBM\d{12})\b"), "amazon", False),
    (re.compile(r"\b(FR\d{11}[A-Z]{2})\b"), "chronopost", False),
    (re.compile(r"\b(YT\d{16}|YUN\d{14,18})\b"), "yunexpress", False),
    (re.compile(r"\b(LP\d{14,18}|CNFR\d{10,16}|[A-Z]{2}FR\d{10,16}[A-Z]{0,3}|CN[A-Z]{2}\d{10,16})\b"), "cainiao", False),
    (re.compile(r"\b(4PX\d{12,18})\b"), "fourpx", False),
    (re.compile(r"\b(YW\d{12,18})\b"), "yanwen", False),
    (re.compile(r"\b(0034\d{16})\b"), "dhl_paket", False),
    (re.compile(r"\b(JJD\d{18}|JD\d{18})\b"), "dhl_express", False),
    (re.compile(r"\b((?:94|93|92|95)\d{18,20})\b"), "usps", False),
    (re.compile(r"\b(3S[A-Z0-9]{11,16})\b"), "postnl", False),
    (re.compile(r"\b(3232\d{18,22})\b"), "bpost", False),
    (re.compile(r"\b([6789][A-Z]\d{11})\b"), "colissimo", False),
    (re.compile(r"\b((?:XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ|ET|EX)\d{9}[A-Z]{2})\b"), "chronopost", False),
    (re.compile(r"\b([A-Z]{2}\d{9}(?:FR|GB|DE|ES|IT|NL|BE|CH|CA|US|CN|HK|SG|JP|KR|AU|PT|AT|PL|SE|NO|DK|FI|IE|LU|CZ|SK|HU|RO|BG|GR|TW|MY|TH|VN|ID|IN|BR|MX|NZ|ZA|IL|TR|AE|SA|UA|LT|LV|EE|HR|SI))\b"), None, False),
    (re.compile(r"\b(H0[0-9A-Z]{14})\b"), "evri", False),
    (re.compile(r"\b(VG[0-9A-Z]{8,16}|VINT[0-9A-Z]{6,14})\b"), "vintedgo", False),
    (re.compile(r"\b(IP\d{10,16})\b"), "inpost", False),
    (re.compile(r"\b(MR\d{8,10})\b"), "mondialrelay", False),
    (re.compile(r"\b(RC\d{8,12}|[A-Z]{1,2}\d{8,10}RC)\b"), "relaiscolis", False),
    (re.compile(r"\b([QC]\d{11})\b"), "colisprive", False),
    (re.compile(r"\b(GE\d{9}WW)\b"), "tnt", False),
    (re.compile(r"\b(DT\d{12})\b"), "fedex", False),
    (re.compile(r"\b(JT\d{12,16})\b"), "jtexpress", False),
    (re.compile(r"\b(SH[A-Z]{0,2}\d{12,16})\b"), "shein", False),
    (re.compile(r"\b(S2S\d{9,14}|2S\d{11,13})\b"), "shop2shop", False),
    (re.compile(r"\b(SY[A-Z]{1,2}\d{9,12})\b"), "sunyou", False),
    (re.compile(r"\b(SF\d{12,15})\b"), "sfexpress", False),
    (re.compile(r"\b(WNBAA\d{10,14})\b"), "wanb", False),
    (re.compile(r"\b(3A5V\d{9,12}|CNE\d{10,16})\b"), "cne", False),
    (re.compile(r"\b(GM\d{16,20})\b"), "dhl_ecommerce", False),
    (re.compile(r"\b(GF\d{12,18})\b"), "temu", False),
    (re.compile(r"\b(LTN\d{8,12}N\d?)\b"), "landmark", False),
    # Formats numériques / courts ambigus (Tier B : preuve forte exigée)
    (re.compile(r"\b(6\d{23})\b"), "inpost", True),
    (re.compile(r"\b(5\d{16})\b"), "colisprive", True),
    (re.compile(r"\b(Z\d{7,10})\b"), "gls", True),
    (re.compile(r"\b(0\d{13})\b"), "dpd", True),
    (re.compile(r"\b(\d{14})\b"), "dpd", True),
    (re.compile(r"\b(\d{12})\b"), "fedex", True),
    (re.compile(r"\b(\d{11})\b"), "gls", True),
    (re.compile(r"\b(\d{10})\b"), "dhl_express", True),
    (re.compile(r"\b(\d{8})\b"), "mondialrelay", True),
    (re.compile(r"(?i:n[°o]?\s*de\s*suivi|num[eé]ro\s*de\s*suivi|tracking\s*(?:number|code|id|#)|suivre\s*(?:mon|votre)\s*colis|num[eé]ro\s*de\s*colis|colis\s*n[°o]?|exp[eé]dition\s*n[°o]?)\s*[:#\-]?\s*([A-Z0-9]{8,26})"), None, False),
]

# Sous-domaines et chemins qui ne sont JAMAIS des liens officiels de suivi colis (trackers de clic, sondages, marketing, compte)
_NON_TRACKING_HOST_RX = re.compile(
    r"(?:^|\.)(?:t\d+|click|clicks|trk|link|links|go|news|newsletter|info|form|sondage|avis|moncompte|compte|boutique|aide|faq|email|e|mail)\.",
    re.IGNORECASE,
)
_NON_TRACKING_PATH_RX = re.compile(
    r"(?:^/r(?:/|$)|/webapp/|/unsubscribe|/desabonnement|/panier|/produit|/boutique|/avis|/sondage|/mon-compte|/login|/signin)",
    re.IGNORECASE,
)

# Règles strictes d'URLs officielles de suivi : (host_substr, path_rx, allowed_params, carrier_hint)
OFFICIAL_TRACKING_URL_RULES: list[tuple[str, re.Pattern[str], set[str], Optional[str]]] = [
    ("laposte.fr", re.compile(r"/(?:outils/suivre-vos-envois|suivre-vos-envois|suivi|tracking|colissimo)", re.I), {"code", "numero", "tracking", "trackingnumber"}, None),
    ("chronopost.fr", re.compile(r"/(?:tracking|suivi|track)", re.I), {"listenumeroslt", "trackingnumber", "code", "tracking"}, "chronopost"),
    ("mondialrelay.fr", re.compile(r"/(?:suivi|tracking)", re.I), {"numeroexpedition", "code", "tracking"}, "mondialrelay"),
    ("relaiscolis.com", re.compile(r"/(?:suivi|tracking)", re.I), {"code", "tracking", "numcolis"}, "relaiscolis"),
    ("colisprive.com", re.compile(r"/(?:suivi|tracking|moncolis)", re.I), {"numcolis", "code", "tracking"}, "colisprive"),
    ("dpd.fr", re.compile(r"/(?:trace|tracking|parcel|suivi)", re.I), {"match", "parcelid", "code", "tracking"}, "dpd"),
    ("dpd.de", re.compile(r"/(?:trace|tracking|parcel)", re.I), {"match", "parcelid", "code", "tracking"}, "dpd"),
    ("gls-group.", re.compile(r"/(?:track|parcel|suivi)", re.I), {"match", "tracking", "parcelid"}, "gls"),
    ("ups.com", re.compile(r"/track", re.I), {"tracknum", "trackingnumber", "inquirynumber1"}, "ups"),
    ("fedex.com", re.compile(r"/(?:fedextrack|track)", re.I), {"trknbr", "tracknumbers", "trackingnumber"}, "fedex"),
    ("dhl.", re.compile(r"/(?:track|tracking|suivi)", re.I), {"tracking-id", "trackingnumber", "piececode"}, None),
    ("amazon.", re.compile(r"/(?:progress-tracker|ship-track|track)", re.I), {"trackingid", "tracking_id", "trackingnumber"}, "amazon"),
    ("cainiao.com", re.compile(r"/(?:detail|track)", re.I), {"mailnolist", "mailnos", "trackingnumber"}, "cainiao"),
    ("vintedgo.com", re.compile(r"/(?:track|tracking|suivi)", re.I), {"code", "tracking", "trackingnumber"}, "vintedgo"),
    ("yuntrack.com", re.compile(r"/(?:track|parcel|detail)", re.I), {"nums", "tracking", "code"}, "yunexpress"),
    ("yw56.com.cn", re.compile(r"/(?:track|tracking)", re.I), {"nums", "tracking", "code"}, "yanwen"),
    ("4px.com", re.compile(r"/(?:track|tracking)", re.I), {"nums", "tracking", "code"}, "fourpx"),
    ("inpost.fr", re.compile(r"/(?:suivi|track|tracking)", re.I), {"number", "code", "tracking"}, "inpost"),
    ("bpost.cloud", re.compile(r"/(?:track|trace|suivi)", re.I), {"itemidentifier", "barcode", "code", "tracking"}, "bpost"),
    ("postnl.nl", re.compile(r"/(?:track|trace)", re.I), {"barcode", "code", "tracking"}, "postnl"),
    ("evri.com", re.compile(r"/track", re.I), {"code", "tracking", "barcode"}, "evri"),
    ("17track.net", re.compile(r"/track", re.I), {"nums", "tracking"}, None),
    ("tnt.com", re.compile(r"/(?:track|express)", re.I), {"cons", "trackingnumber"}, "tnt"),
    ("geodis.com", re.compile(r"/(?:suivi|track)", re.I), {"code", "tracking", "refnumber"}, "geodis"),
    ("dbschenker.com", re.compile(r"/(?:track|tracking)", re.I), {"refnumber", "tracking", "code"}, "schenker"),
    ("correos.es", re.compile(r"/(?:localizador|track)", re.I), {"numero", "tracking", "code"}, "correos"),
    ("poste.it", re.compile(r"/(?:cerca|risultati-spedizioni|track)", re.I), {"code", "tracking"}, "poste_it"),
    ("post.ch", re.compile(r"/(?:track|suivi|sendungen)", re.I), {"formattedparcelcodes", "code", "tracking"}, "swisspost"),
    ("usps.com", re.compile(r"/(?:track|go/trackconfirmaction)", re.I), {"tlabels", "qtc_tlabels1", "trackingnumber"}, "usps"),
    ("royalmail.com", re.compile(r"/track", re.I), {"tracknumber", "trackingnumber", "code"}, "royalmail"),
    ("canadapost", re.compile(r"/track", re.I), {"trackingnumber", "code"}, "canadapost"),
]

URL_TRACKING_PATH_RX = re.compile(
    r"/(?:tracking|trace|parcel|suivi|suivre-vos-envois|detail|risultati-spedizioni|idships)/([A-Z0-9]{8,26})(?:[/?#]|$)",
    re.IGNORECASE,
)

HREF_RX = re.compile(r"""href\s*=\s*["']([^"']+)["']""", re.IGNORECASE)

# Mots de pré-filtre dans l'objet (ne suffit JAMAIS seul à créer un colis)
SUBJECT_SHIPPING_WORDS = re.compile(
    r"(colis|suivi|livraison|exp[eé]di[eé]|exp[eé]dition|envoy[eé]|en transit|en cours de livraison|livr[eé]|point relais|consigne|locker|retrait|code pin|tracking|shipped|shipment|dispatched|delivery|out for delivery|delivered|parcel|package|order shipped)",
    re.IGNORECASE,
)

# Contexte local de livraison de colis (exigé près du numéro en l'absence de lien officiel)
PARCEL_CONTEXT_RX = re.compile(
    r"(?<!\w)(?:"
    r"colis|colissimo|chronopost|mondial\s*relay|relais\s*colis|colis\s*priv[eé]|"
    r"suivi\s*(?:de\s*)?(?:votre\s*|mon\s*|du\s*|de\s*la\s*)?(?:colis|livraison|exp[eé]dition|envoi)|"
    r"suivre\s*(?:votre|mon|le)\s*(?:colis|envoi|livraison)|"
    r"n[°o]?\s*(?:de\s*)?suivi|num[eé]ro\s*(?:de\s*)?suivi|num[eé]ro\s*(?:de\s*)?colis|"
    r"livraison|livr[eé]e?s?|exp[eé]di[eé]e?s?|exp[eé]dition|en\s*transit|en\s*route|"
    r"d[eé]douan[eé]|douane|transporteur|point\s*relais|consigne|locker|"
    r"retrait\s*(?:de\s*votre\s*|du\s*)?colis|code\s*(?:de\s*)?retrait|"
    r"tracking|shipped|shipment|dispatched|out\s*for\s*delivery|delivered|parcel|package|in\s*transit|carrier"
    r")(?!\w)",
    re.IGNORECASE,
)

# Mot explicite « colis » (utilisé pour lever l'ambiguïté sur un mail mentionnant courrier/facture/compte)
EXPLICIT_PARCEL_WORD_RX = re.compile(
    r"(?<!\w)(?:colis|colissimo|chronopost|mondial\s*relay|relais\s*colis|colis\s*priv[eé]|parcel|package|shipment|point\s*relais|locker|consigne)(?!\w)",
    re.IGNORECASE,
)

# Libellé explicite de suivi juste avant le numéro (exigé pour les formats numériques ambigus sans lien officiel)
EXPLICIT_TRACKING_LABEL_RX = re.compile(
    r"(?:"
    r"n[°o]?\s*(?:de\s*)?suivi|num[eé]ro\s*(?:de\s*)?suivi|num[eé]ro\s*(?:de\s*)?colis|"
    r"colis\s*n[°o]?|n[°o]?\s*(?:d['’])?exp[eé]dition|exp[eé]dition\s*n[°o]?|"
    r"suivi\s*(?:colis|chronopost|colissimo|mondial\s*relay|dpd|gls|fedex|dhl|ups)|"
    r"tracking\s*(?:number|code|id|no\.?|#)|shipment\s*(?:number|id|#)|"
    r"parcel\s*(?:number|id|#)|waybill|awb|suivre\s*(?:mon|votre|le)\s*colis|"
    r"votre\s*colis|your\s*(?:parcel|package|shipment)\s*(?:is|has|number)?"
    r")(?:[\s:;#\-–—]|(?:est|is|le|de|du|pour|colissimo|chronopost|mondial|relay|dpd|gls|fedex|dhl|ups|out|for|delivery|today)){0,35}$",
    re.IGNORECASE,
)

# Libellés juste avant un numéro qui indiquent qu'il NE s'agit PAS d'un numéro de suivi
NON_TRACKING_PREFIX_RX = re.compile(
    r"(?:"
    r"commande|order|facture|invoice|devis|client|compte|account|iban|bic|rib|"
    r"contrat|contract|dossier|ticket|siret|siren|tva|vat|"
    r"t[eé]l[eé]?phone|t[eé]l\.?|phone|mobile|fax|"
    r"code\s*(?:de\s*)?(?:s[eé]curit[eé]|v[eé]rification|confirmation|promo|postal)|"
    r"otp|carte\s*(?:bancaire|bleue)|"
    r"r[eé]f[eé]rence\s*(?:client|facture|commande|dossier|contrat|paiement)|"
    r"bon\s*d['’]achat|coupon|montant|total"
    r")\s*(?:n[°o]?|num[eé]ro|#)?\s*[:\-–—]?\s*$",
    re.IGNORECASE,
)

# Signaux d'un mail non-colis (courrier/lettre, banque, sécurité/compte, info bureau, facture énergie)
NON_PARCEL_CONTEXT_RX = re.compile(
    r"(?:"
    r"lettre\s+(?:recommand[eé]e|suivie)|courrier\s+(?:suivi|recommand[eé])|"
    r"recommand[eé]\s+[eé]lectronique|lre\b|affranchissement|timbre|"
    r"relev[eé]\s+(?:de\s+compte|bancaire)|virement|pr[eé]l[eè]vement|carte\s+bancaire|"
    r"banque\s+postale|digiposte|coffre[- ]fort|"
    r"code\s+de\s+(?:v[eé]rification|s[eé]curit[eé])|mot\s+de\s+passe|"
    r"double\s+authentification|connexion\s+inhabituelle|s[eé]curit[eé]\s+de\s+votre\s+compte|"
    r"adapte\s+ses\s+horaires|horaires\s+d['’]ouverture|"
    r"bureau\s+de\s+poste.{0,100}(?:horaire|ouverture|fermeture)|"
    r"(?:changement|modification|nouveaux?|nouvelles?|mise\s+[àa]\s+jour).{0,35}horaires|"
    r"horaires.{0,35}(?:modifi|chang|adapt|exceptionnel)|"
    r"(?:fermeture|ouverture)\s+exceptionnelle|factures?\s+d['’][eé]nergie"
    r")",
    re.IGNORECASE,
)

# Mots-clés de mention transporteur exigés pour les formats numériques ambigus (Tier B)
CARRIER_MENTION_KEYWORDS: dict[str, tuple[str, ...]] = {
    "mondialrelay": ("mondial relay", "mondialrelay"),
    "dpd": ("dpd", "dpdgroup"),
    "gls": ("gls",),
    "fedex": ("fedex", "federal express"),
    "dhl_express": ("dhl",),
    "colisprive": ("colis privé", "colis prive", "colisprive"),
    "inpost": ("inpost",),
    "amazon": ("amazon", "amzn"),
}

_VALID_S10_COUNTRIES = {
    "FR", "GB", "DE", "ES", "IT", "NL", "BE", "CH", "CA", "US", "CN", "HK", "SG", "JP",
    "KR", "AU", "PT", "AT", "PL", "SE", "NO", "DK", "FI", "IE", "LU", "CZ", "SK", "HU",
    "RO", "BG", "GR", "TW", "MY", "TH", "VN", "ID", "IN", "BR", "MX", "NZ", "ZA", "IL",
    "TR", "AE", "SA", "UA", "LT", "LV", "EE", "HR", "SI",
}

_CHRONOPOST_S10_PREFIXES = {
    "XT", "XR", "XW", "XS", "XL", "XA", "XB", "XC", "XD", "XE", "XF", "XG",
    "XH", "XI", "XJ", "XK", "XM", "XN", "XO", "XP", "XQ", "XY", "XZ", "ET", "EX",
}

_LAPOSTE_LETTER_PREFIX_RX = re.compile(
    r"^(?:1K|1H|1D|1A|1C|2C|2K|2L|3C|3D|3K|3S|4G|4N|5[A-Z])\d{11}$"
)

# --- Extraction code de retrait, date limite & point relais ---

_PICKUP_CODE_RXS: list[re.Pattern[str]] = [
    re.compile(
        r"(?i:code\s+(?:de\s+retrait|pin|d['’]ouverture|d['’]acc[eè]s|secret|casier|locker|de\s+r[eé]cup[eé]ration|pickup|pour\s+ouvrir|unique)|pin\s+de\s+retrait|pickup\s+code|opening\s+code|collection\s+code|mot\s+de\s+passe\s+de\s+retrait)"
        r"(?:\s*(?:est|is|pour\s+ouvrir(?:\s+le\s+casier)?|[:#\-=>]))*\s*([A-Z0-9]{4,8})(?!\w)",
        re.IGNORECASE,
    ),
    re.compile(
        r"(?i:(?:saisir|entrer|composer|taper)\s+le\s+code)\s*[:#\-]?\s*([0-9]{4,8})(?!\w)",
        re.IGNORECASE,
    ),
    re.compile(
        r"(?i:\bpin\b\s*[:#\-]\s*)([0-9]{4,8})(?!\w)",
        re.IGNORECASE,
    ),
]

_PICKUP_BAD_WORDS = {
    "CODE", "POUR", "VOTRE", "RETRAIT", "COLIS", "LOCKER", "CASIER",
    "POINTS", "RELAIS", "SUIVI", "HTTPS", "HTTP", "MAIL", "COMMANDE",
    "MERCI", "EMAIL", "CLIENT", "OUVRIR", "UNIQUE", "SECRET", "PICKUP",
    "VALID", "DISPO", "AVANT", "JOURS", "JOUR", "DATE", "LIEN", "CLICK",
}

_FR_MONTHS: dict[str, int] = {
    "janv": 1, "janvier": 1, "jan": 1, "january": 1,
    "fev": 2, "févr": 2, "fevr": 2, "février": 2, "fevrier": 2, "feb": 2, "february": 2,
    "mars": 3, "mar": 3, "march": 3,
    "avr": 4, "avril": 4, "apr": 4, "april": 4,
    "mai": 5, "may": 5,
    "juin": 6, "jun": 6, "june": 6,
    "juil": 7, "juillet": 7, "jul": 7, "july": 7,
    "aout": 8, "août": 8, "aug": 8, "august": 8,
    "sept": 9, "septembre": 9, "sep": 9, "september": 9,
    "oct": 10, "octobre": 10, "october": 10,
    "nov": 11, "novembre": 11, "november": 11,
    "dec": 12, "déc": 12, "décembre": 12, "decembre": 12, "december": 12,
}

_DEADLINE_NUM_RX = re.compile(
    r"(?i:jusqu['’]au|avant\s+le|limite\s+(?:de\s+retrait\s*)?:?|recuperer\s+avant\s+le|r[eé]cup[eé]rer\s+avant\s+le|date\s+limite(?:\s+de\s+retrait)?\s*:?|retirer\s+avant\s+le|disponible\s+jusqu['’]au|pick\s*up\s+by|collect\s+by|held\s+until)\s*"
    r"(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\s+)?"
    r"(\d{1,2})[/.\-](\d{1,2})(?:[/.\-](\d{2,4}))?",
    re.IGNORECASE,
)

_DEADLINE_WORD_RX = re.compile(
    r"(?i:jusqu['’]au|avant\s+le|limite\s+(?:de\s+retrait\s*)?:?|r[eé]cup[eé]rer\s+avant\s+le|date\s+limite(?:\s+de\s+retrait)?\s*:?|retirer\s+avant\s+le|disponible\s+jusqu['’]au|pick\s*up\s+by|collect\s+by|held\s+until)\s*"
    r"(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\s+)?"
    r"(\d{1,2})\s+([a-zéûîôàèùA-ZÉÛÎÔÀÈÙ]{3,12})\.?(?:\s+(\d{4}))?",
    re.IGNORECASE,
)

_DEADLINE_DAYS_RX = re.compile(
    r"(?i:disponible(?:s)?\s+(?:pendant|durant)|conserv[eé]e?(?:s)?\s+(?:pendant|durant)|gard[eé]e?(?:s)?\s+(?:pendant|durant)?|sous|dans\s+les|available\s+for|held\s+for)\s+"
    r"(\d{1,2})\s*(?:jours?\s*(?:ouvr[eé]s?|calendaires?)?|days?)",
    re.IGNORECASE,
)

_PICKUP_LOCATION_RXS: list[re.Pattern[str]] = [
    re.compile(
        r"(?i:(?:point\s+relais|relais\s+pickup|amazon\s+locker|vinted\s+go\s+locker|locker\s+inpost|consigne|bureau\s+de\s+poste|disponible\s+chez|disponible\s+au\s+point|disponible\s+[àa]\s+la\s+consigne|adresse\s+de\s+retrait)\s*[:\-]\s*)"
        r"([^\n\r|;•<]{4,95})",
        re.IGNORECASE,
    ),
    re.compile(
        r"(?i:(?:au\s+point\s+relais|dans\s+votre\s+locker|au\s+locker|chez\s+votre\s+commer[cç]ant)\s+)"
        r"([A-ZÀ-Ý0-9][^\n\r|;•<.,]{3,75})",
    ),
]


def _resolve_year(month: int, day: int, year_raw: Optional[str], ref_dt: Optional[datetime]) -> Optional[datetime]:
    try:
        if year_raw:
            y = int(year_raw)
            if y < 100:
                y += 2000
        else:
            if ref_dt is None:
                return None
            y = ref_dt.year
            candidate = datetime(y, month, day, 18, 0, tzinfo=timezone.utc)
            if candidate < ref_dt - timedelta(days=30):
                y += 1
        return datetime(y, month, day, 18, 0, tzinfo=timezone.utc)
    except (TypeError, ValueError, OverflowError):
        return None


def _clean_pickup_location(raw: str) -> Optional[str]:
    loc = re.sub(r"\s+", " ", (raw or "")).strip(" -:;,.•")
    for stop in (" vous ", " munissez", " merci", " votre colis", " code ", " horaires", " ouvert", " cliquez", " http"):
        idx = loc.lower().find(stop)
        if idx > 8:
            loc = loc[:idx].strip(" -:;,.•")
    if len(loc) < 4:
        return None
    return loc[:90]


def extract_pickup_metadata(text: str, email_dt: Optional[datetime] = None) -> dict:
    """Extrait code_retrait, pickup_deadline (ISO-8601) et pickup_location depuis le texte d'un e-mail."""
    ref_dt = email_dt
    if ref_dt is not None and ref_dt.tzinfo is None:
        ref_dt = ref_dt.replace(tzinfo=timezone.utc)

    src = re.sub(r"\s+", " ", text or "")
    pickup_code: Optional[str] = None
    for rx in _PICKUP_CODE_RXS:
        for m in rx.finditer(src):
            cand = m.group(1).strip().upper()
            if cand in _PICKUP_BAD_WORDS:
                continue
            if not any(ch.isdigit() for ch in cand):
                continue
            if re.match(r"^202[4-9]$", cand) and "pin" not in m.group(0).lower():
                continue
            pickup_code = cand
            break
        if pickup_code:
            break

    pickup_deadline: Optional[str] = None
    m_num = _DEADLINE_NUM_RX.search(src)
    if m_num:
        dd, mm, yy = int(m_num.group(1)), int(m_num.group(2)), m_num.group(3)
        if 1 <= mm <= 12 and 1 <= dd <= 31:
            dt = _resolve_year(mm, dd, yy, ref_dt)
            if dt:
                pickup_deadline = dt.isoformat()

    if not pickup_deadline:
        m_word = _DEADLINE_WORD_RX.search(src)
        if m_word:
            dd = int(m_word.group(1))
            mon_key = m_word.group(2).lower().rstrip(".")
            mm = _FR_MONTHS.get(mon_key)
            if mm and 1 <= dd <= 31:
                dt = _resolve_year(mm, dd, m_word.group(3), ref_dt)
                if dt:
                    pickup_deadline = dt.isoformat()

    if not pickup_deadline:
        m_days = _DEADLINE_DAYS_RX.search(src)
        if m_days and ref_dt is not None:
            nb = int(m_days.group(1))
            if 1 <= nb <= 45:
                dt = (ref_dt + timedelta(days=nb)).replace(hour=18, minute=0, second=0, microsecond=0)
                pickup_deadline = dt.isoformat()

    pickup_location: Optional[str] = None
    for rx in _PICKUP_LOCATION_RXS:
        m_loc = rx.search(src)
        if m_loc:
            cleaned = _clean_pickup_location(m_loc.group(1))
            if cleaned:
                pickup_location = cleaned
                break

    return {
        "pickup_code": pickup_code,
        "pickup_deadline": pickup_deadline,
        "pickup_location": pickup_location,
    }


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


_store_lock = threading.Lock()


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


def _load_store() -> dict:
    with _store_lock, _file_flock(STORE_PATH + ".lock"):
        if not os.path.exists(STORE_PATH):
            return {}
        try:
            with open(STORE_PATH, "r", encoding="utf-8") as f:
                data = json.load(f)
                return data if isinstance(data, dict) else {}
        except Exception:
            return {}


def _save_store(data: dict) -> None:
    parent = os.path.dirname(os.path.abspath(STORE_PATH)) or "."
    os.makedirs(parent, exist_ok=True)
    raw = json.dumps(data, ensure_ascii=False, indent=2).encode("utf-8")
    with _store_lock, _file_flock(STORE_PATH + ".lock"):
        tmp_path = None
        try:
            with tempfile.NamedTemporaryFile(dir=parent, prefix=".tmp-", delete=False) as tf:
                tmp_path = tf.name
                tf.write(raw)
                tf.flush()
                os.fsync(tf.fileno())
            os.chmod(tmp_path, 0o600)
            os.replace(tmp_path, STORE_PATH)
            tmp_path = None
        finally:
            if tmp_path and os.path.exists(tmp_path):
                try:
                    os.remove(tmp_path)
                except OSError:
                    pass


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


def _official_host_matches(host: str, host_rule: str) -> bool:
    """Évite les faux domaines du type www.chronopost.fr.evil.example."""
    rule = host_rule.lower()
    if rule.endswith("."):
        domain_label = rule[:-1]
        labels = host.split(".")
        return len(labels) >= 2 and labels[-2] == domain_label
    if rule == "canadapost":
        domains = ("canadapost.ca", "canadapost-postescanada.ca")
        return any(host == domain or host.endswith("." + domain) for domain in domains)
    return host == rule or host.endswith("." + rule)


def _extract_codes_from_links(links: list[str]) -> list[tuple[str, Optional[str]]]:
    """Extrait uniquement les numéros présents dans des URLs officielles de suivi colis."""
    results: list[tuple[str, Optional[str]]] = []
    seen: set[str] = set()
    for link in links:
        try:
            u = urlparse(unquote(link))
            if u.scheme.lower() != "https" or not u.hostname or u.username or u.password:
                continue
            try:
                if u.port not in (None, 443):
                    continue
            except ValueError:
                continue
            host = u.hostname.lower().rstrip(".")
            path = u.path or ""
            if not host:
                continue
            if _NON_TRACKING_HOST_RX.search(host) or _NON_TRACKING_PATH_RX.search(path):
                continue
            matched_rule = None
            for host_sub, path_rx, allowed_params, carrier_hint in OFFICIAL_TRACKING_URL_RULES:
                if _official_host_matches(host, host_sub) and path_rx.search(path):
                    matched_rule = (allowed_params, carrier_hint)
                    break
            if not matched_rule:
                continue
            allowed_params, carrier_hint = matched_rule
            qs = parse_qs(u.query)
            for k, vals in qs.items():
                if k.lower() in allowed_params:
                    for v in vals:
                        for part in re.split(r"[,;\s]+", v):
                            code = normalize_number(part)
                            if code and code not in seen and not _looks_like_false_positive(code):
                                seen.add(code)
                                results.append((code, carrier_hint))
            m_path = URL_TRACKING_PATH_RX.search(path)
            if m_path:
                code = normalize_number(m_path.group(1))
                if code and code not in seen and not _looks_like_false_positive(code):
                    seen.add(code)
                    results.append((code, carrier_hint))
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


_MERCHANT_DOMAIN_RX: list[tuple[re.Pattern[str], str]] = [
    (re.compile(rf"(?<!\w){re.escape(k)}(?!\w)", re.IGNORECASE), label)
    for k, label in MERCHANT_DOMAINS.items()
]


def _matches_merchant_domain(text: str) -> Optional[str]:
    for rx, label in _MERCHANT_DOMAIN_RX:
        if rx.search(text):
            return label
    return None


def infer_merchant(sender: str, subject: str) -> str:
    hay = f"{sender} {subject}"
    matched = _matches_merchant_domain(hay)
    if matched:
        return matched
    m = re.match(r'\s*"?([^"<]+)"?\s*<', sender or "")
    if m:
        name = m.group(1).strip()
        if 2 <= len(name) <= 32:
            return name
    return "Marchand"


def is_excluded_delivery(sender: str, subject: str) -> bool:
    hay = f"{sender} {subject}"
    if EXCLUDED_DELIVERY_RX.search(hay):
        return True
    if EXCLUDED_NON_PARCEL_SENDER_RX.search(sender or ""):
        return True
    return False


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
    # Numéros de téléphone français (01..09 sur 10 chiffres, +33 sur 11 chiffres)
    if re.match(r"^0[1-9]\d{8}$", c):
        return True
    if re.match(r"^33[1-9]\d{8}$", c):
        return True
    # Dates YYYYMMDD ou timestamps 202xxxxxxx
    if re.match(r"^202\d[01]\d[0-3]\d$", c):
        return True
    if re.match(r"^202\d\d{6}$", c):
        return True
    return False



def _ups_1z_checksum_valid(code: str) -> bool:
    if not re.match(r"^1Z[0-9A-Z]{16}$", code):
        return False
    if not code[17].isdigit():
        return False
    odd = 0
    even = 0
    for idx, ch in enumerate(code[2:17]):
        val = int(ch) if ch.isdigit() else ((ord(ch) - 63) % 10)
        if idx % 2 == 0:
            odd += val
        else:
            even += val
    expected = (10 - ((odd + 2 * even) % 10)) % 10
    return expected == int(code[17])


def _fedex_12_checksum_valid(code: str) -> bool:
    if not re.match(r"^\d{12}$", code):
        return False
    weights = (3, 1, 7, 3, 1, 7, 3, 1, 7, 3, 1)
    total = sum(int(code[i]) * weights[i] for i in range(11))
    rem = total % 11
    expected = 0 if rem == 10 else rem
    return expected == int(code[11])


def _gs1_mod10_checksum_valid(code: str) -> bool:
    if not code.isdigit() or len(code) < 10:
        return False
    digits = [int(ch) for ch in code]
    check = digits[-1]
    body = digits[:-1]
    total = 0
    for idx, d in enumerate(reversed(body)):
        total += d * (3 if idx % 2 == 0 else 1)
    expected = (10 - (total % 10)) % 10
    return expected == check


def _upu_s10_checksum_valid(code: str) -> bool:
    if not re.match(r"^[A-Z]{2}\d{9}[A-Z]{2}$", code):
        return False
    weights = (8, 6, 4, 2, 3, 5, 9, 7)
    total = sum(int(code[2 + i]) * weights[i] for i in range(8))
    rem = 11 - (total % 11)
    if rem == 10:
        expected = 0
    elif rem == 11:
        expected = 5
    else:
        expected = rem
    return expected == int(code[10])


def _is_valid_carrier_code(code: str, carrier_id: str) -> bool:
    """Valide le format et la clé de contrôle (lorsqu'elle existe) d'un numéro de suivi."""
    if not carrier_id or carrier_id == "other":
        return False
    if code.startswith("1Z") and len(code) == 18:
        return _ups_1z_checksum_valid(code)
    if carrier_id == "fedex" and len(code) == 12 and code.isdigit():
        return _fedex_12_checksum_valid(code)
    if carrier_id == "dhl_paket" and re.match(r"^0034\d{16}$", code):
        return _gs1_mod10_checksum_valid(code)
    if carrier_id == "usps" and re.match(r"^(?:94|93|92|95)\d{18,20}$", code):
        return _gs1_mod10_checksum_valid(code)
    if re.match(r"^[A-Z]{2}\d{9}[A-Z]{2}$", code):
        country = code[-2:]
        if country not in _VALID_S10_COUNTRIES:
            return False
        # Chronopost FR domestique (XT..FR, XW..FR, etc.) n'utilise pas systématiquement la clé UPU S10
        if carrier_id == "chronopost" and country == "FR" and code[:2] in _CHRONOPOST_S10_PREFIXES:
            return True
        return _upu_s10_checksum_valid(code)
    return True


def _is_loose_format(code: str, carrier_id: str, pattern_is_loose: bool = False) -> bool:
    if pattern_is_loose:
        return True
    if code.isdigit():
        return True
    if carrier_id == "gls" and re.match(r"^Z\d{7,10}$", code):
        return True
    if carrier_id == "amazon" and re.match(r"^FR[A-Z0-9]{10,12}$", code):
        return True
    if _LAPOSTE_LETTER_PREFIX_RX.match(code):
        return True
    return False


def _carrier_mentioned_in_text(carrier_id: str, text_lower: str) -> bool:
    kws = CARRIER_MENTION_KEYWORDS.get(carrier_id)
    if not kws:
        return True
    return any(kw in text_lower for kw in kws)


def _has_valid_text_evidence(
    code: str,
    carrier_id: str,
    is_loose: bool,
    subject: str,
    sender: str,
    haystack: str,
) -> bool:
    """Vérifie qu'au moins une occurrence textuelle du code possède un contexte de livraison valide."""
    hay_upper = haystack.upper()
    subject_has_parcel_ctx = bool(PARCEL_CONTEXT_RX.search(subject))
    subject_has_explicit_parcel = bool(EXPLICIT_PARCEL_WORD_RX.search(subject))
    subj_len = len(subject)

    # Cherche toutes les occurrences du code dans le texte (y compris avec espaces/tirets éventuels)
    positions: list[int] = []
    start = 0
    while True:
        idx = hay_upper.find(code, start)
        if idx < 0:
            break
        positions.append(idx)
        start = idx + len(code)
    if not positions:
        # Fallback si le code contenait des séparateurs dans le mail
        sep_rx = re.compile(r"[\s\-]?".join(re.escape(ch) for ch in code), re.IGNORECASE)
        for m in sep_rx.finditer(haystack):
            positions.append(m.start())
    if not positions:
        return False

    is_letter_prefix = bool(_LAPOSTE_LETTER_PREFIX_RX.match(code))

    for pos in positions:
        before_short = haystack[max(0, pos - 45):pos]
        before_label = haystack[max(0, pos - 75):pos]
        window = haystack[max(0, pos - 180):pos + len(code) + 180]
        combined_ctx = f"{subject} {window}"

        # Rejette les numéros précédés d'un libellé non-colis (commande, facture, téléphone, client, IBAN...)
        if NON_TRACKING_PREFIX_RX.search(before_short):
            continue

        # Rejette les mails de courrier/lettre, banque, sécurité/compte, info bureau sans mot explicite « colis »
        if NON_PARCEL_CONTEXT_RX.search(combined_ctx):
            if not (subject_has_explicit_parcel or EXPLICIT_PARCEL_WORD_RX.search(window)):
                continue

        # Préfixes La Poste courrier (1K, 2C, etc.) : exigent un mot explicite « colis » à proximité
        if is_letter_prefix and not (subject_has_explicit_parcel or EXPLICIT_PARCEL_WORD_RX.search(window)):
            continue

        if is_loose:
            in_shipping_subject = pos < subj_len and subject_has_parcel_ctx
            has_label = bool(EXPLICIT_TRACKING_LABEL_RX.search(before_label))
            if not (has_label or in_shipping_subject):
                continue
            mention_scope = f"{sender} {subject} {window}".lower()
            if not _carrier_mentioned_in_text(carrier_id, mention_scope):
                continue
            return True
        else:
            # Tier A (format transporteur structuré) : contexte de livraison dans la fenêtre locale ou dans l'objet
            if PARCEL_CONTEXT_RX.search(window) or subject_has_parcel_ctx:
                return True

    return False


def should_scan_email_headers(sender: str, subject: str) -> bool:
    """Pré-filtre IMAP sur les en-têtes : ne suffit jamais seul à importer un colis."""
    if is_excluded_delivery(sender, subject):
        return False
    # Les bulletins d'horaires des bureaux La Poste ne sont pas des notifications colis.
    if "laposte.fr" in sender.lower() and NON_PARCEL_CONTEXT_RX.search(subject):
        return False
    is_merchant = _matches_merchant_domain(f"{sender} {subject}") is not None
    is_shipping = bool(SUBJECT_SHIPPING_WORDS.search(subject))
    return is_merchant or is_shipping


def extract_parcels_from_email(
    subject: str,
    sender: str,
    body: str,
    links: list[str],
    email_dt: Optional[datetime] = None,
) -> list[dict]:
    """Extrait les colis plausibles d'un e-mail.

    Règle de décision :
    - L'expéditeur seul ne suffit jamais.
    - Chaque numéro doit correspondre à un format transporteur connu (jamais 'other')
      et passer la clé de contrôle lorsqu'elle existe (UPS 1Z, FedEx 12, UPU S10, GS1 mod-10).
    - Il doit en plus être porté par un lien officiel de suivi OU entouré d'un contexte
      local de livraison colis (les formats numériques ambigus exigent un lien officiel
      ou un libellé explicite de suivi + mention du transporteur).
    """
    if is_excluded_delivery(sender, subject):
        return []

    iso_date = email_dt.isoformat() if email_dt is not None else ""

    haystack = f"{subject}\n{body}"
    merchant = infer_merchant(sender, subject)
    title = _clean_title(subject, merchant)
    pickup = extract_pickup_metadata(haystack, email_dt)

    found: dict[str, dict] = {}
    link_codes = _extract_codes_from_links(links)
    def register(
        raw_code: str,
        forced_carrier: Optional[str],
        from_official_link: bool,
        pattern_is_loose: bool = False,
    ) -> None:
        code = normalize_number(raw_code)
        if _looks_like_false_positive(code):
            return
        if not any(ch.isdigit() for ch in code):
            return
        if code in found:
            return

        det = detect_carrier(code)
        carrier = det
        # Un lien officiel ou un pattern dédié peut préciser le transporteur,
        # mais un code non reconnu ('other') sans format valide est TOUJOURS rejeté.
        if carrier["id"] == "other":
            return
        if forced_carrier and det["id"] in ("mondialrelay", "dpd", "gls", "fedex", "dhl_express", "laposte", "colissimo"):
            # Si le lien officiel indique explicitement le transporteur compatible, on le respecte
            if from_official_link and forced_carrier in (det["id"], "colissimo", "laposte"):
                carrier = get_carrier(forced_carrier)

        carrier_id = carrier["id"]
        if not _is_valid_carrier_code(code, carrier_id):
            return

        is_loose = _is_loose_format(code, carrier_id, pattern_is_loose)

        if from_official_link:
            # Même via un lien officiel, rejeter un mail de courrier/lettre sans contexte colis pour un préfixe lettre
            if _LAPOSTE_LETTER_PREFIX_RX.match(code) and NON_PARCEL_CONTEXT_RX.search(haystack):
                if not EXPLICIT_PARCEL_WORD_RX.search(haystack):
                    return
            if is_loose:
                # Format numérique ambigu dans un lien : vérifier que le mail n'est pas clairement non-colis
                if NON_PARCEL_CONTEXT_RX.search(subject) and not EXPLICIT_PARCEL_WORD_RX.search(haystack):
                    return
                if forced_carrier and forced_carrier != carrier_id:
                    carrier = get_carrier(forced_carrier)
                    carrier_id = carrier["id"]
                    if not _is_valid_carrier_code(code, carrier_id):
                        return
        else:
            if not _has_valid_text_evidence(code, carrier_id, is_loose, subject, sender, haystack):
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
            "pickup_code": pickup["pickup_code"],
            "pickup_deadline": pickup["pickup_deadline"],
            "pickup_location": pickup["pickup_location"],
        }

    # 1) Codes issus de liens officiels de suivi
    for code, hint in link_codes:
        register(code, hint, from_official_link=True, pattern_is_loose=False)

    # 2) Codes extraits du texte (objet + corps)
    for rx, forced_carrier, pat_is_loose in EXTRACTION_PATTERNS:
        for m in rx.finditer(haystack):
            code_raw = m.group(1)
            norm = normalize_number(code_raw)
            if norm in found:
                continue
            register(code_raw, forced_carrier, from_official_link=False, pattern_is_loose=pat_is_loose)

    return list(found.values())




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


MAX_SEARCH_RESPONSE_BYTES_TO_PROCESS = 1_000_000
MAX_SEARCH_IDS_PER_SEGMENT = 2_000
MAX_SEARCH_IDS_TOTAL = 10_000
MAX_CANDIDATE_EMAILS = 200
MAX_EMAIL_BYTES = 2_500_000
MAX_HEADER_BYTES = 65_536


class GmailSyncIncompleteError(RuntimeError):
    """Une synchronisation Gmail incomplète ne doit jamais avancer son curseur."""


def _bounded_search_ids(raw: Optional[bytes]) -> list[bytes]:
    if raw is None:
        return []
    if not isinstance(raw, bytes):
        raise GmailSyncIncompleteError("Réponse de recherche IMAP invalide; last_sync est conservé.")
    if len(raw) > MAX_SEARCH_RESPONSE_BYTES_TO_PROCESS:
        raise GmailSyncIncompleteError("Résultat IMAP trop volumineux; réduis la période puis relance la synchronisation.")
    values = raw.split()
    if len(values) > MAX_SEARCH_IDS_PER_SEGMENT:
        raise GmailSyncIncompleteError("Plus de 2 000 messages dans un segment IMAP; synchronisation interrompue sans avancer last_sync.")
    if any(not value.isdigit() for value in values):
        raise GmailSyncIncompleteError("La recherche IMAP a renvoyé des identifiants invalides.")
    if len(set(values)) != len(values):
        raise GmailSyncIncompleteError("La recherche IMAP a renvoyé des identifiants dupliqués.")
    return values


def _append_search_ids(target: list[bytes], seen: set[bytes], values: list[bytes]) -> None:
    if len(target) + len(values) > MAX_SEARCH_IDS_TOTAL:
        raise GmailSyncIncompleteError("Plus de 10 000 messages candidats sur la période; réduis la période puis relance.")
    for value in values:
        if value in seen:
            raise GmailSyncIncompleteError("Un identifiant IMAP apparaît dans plusieurs segments; last_sync est conservé.")
        seen.add(value)
        target.append(value)


def _search_candidate_ids(imap: imaplib.IMAP4_SSL, days: int) -> list[bytes]:
    terms = (
        'colis OR suivi OR livraison OR expedie OR expedition OR tracking OR '
        'shipped OR delivery OR parcel OR shipment OR Chronopost OR Colissimo OR '
        'Mondial OR Vinted OR Amazon OR DPD OR GLS OR UPS OR FedEx OR DHL OR '
        'InPost OR Cainiao OR Relais OR Locker OR bpost OR PostNL OR AliExpress OR '
        'Shein OR Temu OR Fnac OR Darty OR Zalando OR Boulanger OR Cdiscount OR '
        'Sephora OR Decathlon OR IKEA OR BackMarket OR Rakuten OR Leboncoin'
    )
    today = datetime.now(timezone.utc).date()
    first_day = today - timedelta(days=days)
    all_ids: list[bytes] = []
    seen: set[bytes] = set()
    gmail_search_available = True

    # Segmenter X-GM-RAW par jour évite de matérialiser une recherche de 45 à 180 jours.
    for offset in range(days + 1):
        day = first_day + timedelta(days=offset)
        after = day.strftime("%Y/%m/%d")
        before = (day + timedelta(days=1)).strftime("%Y/%m/%d")
        query = f'after:{after} before:{before} ({terms})'
        try:
            status, data = imap.uid("SEARCH", "CHARSET", "UTF-8", "X-GM-RAW", f'"{query}"')
        except Exception as exc:
            # Une exception de lecture peut laisser le flux IMAP désynchronisé.
            # Seul un statut NO/BAD permet le fallback sur la même connexion.
            raise GmailSyncIncompleteError(
                "La recherche Gmail X-GM-RAW a échoué pendant la lecture; last_sync est conservé."
            ) from exc
        if status != "OK":
            gmail_search_available = False
            break
        raw = data[0] if data and data[0] else b""
        _append_search_ids(all_ids, seen, _bounded_search_ids(raw))

    if gmail_search_available:
        return all_ids

    # Le fallback IMAP est également segmenté par jour. Une journée trop chargée
    # ou une erreur interrompt la synchronisation au lieu de renvoyer un succès partiel.
    all_ids = []
    seen = set()
    for offset in range(days + 1):
        day = first_day + timedelta(days=offset)
        since_date = day.strftime("%d-%b-%Y")
        before_date = (day + timedelta(days=1)).strftime("%d-%b-%Y")
        try:
            status, data = imap.uid("SEARCH", f'(SINCE "{since_date}" BEFORE "{before_date}")')
        except Exception as exc:
            raise GmailSyncIncompleteError("La recherche IMAP de secours a échoué; last_sync est conservé.") from exc
        if status != "OK":
            raise GmailSyncIncompleteError("La recherche IMAP de secours a échoué; last_sync est conservé.")
        raw = data[0] if data and data[0] else b""
        _append_search_ids(all_ids, seen, _bounded_search_ids(raw))
    return all_ids


def _fetch_message_headers(
    imap: imaplib.IMAP4_SSL,
    batch: list[bytes],
) -> list[tuple[bytes, str, str, str, int]]:
    id_set = b",".join(batch)
    fetch_spec = f"(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)]<0.{MAX_HEADER_BYTES}> RFC822.SIZE)"
    h_status, h_data = imap.uid("FETCH", id_set, fetch_spec)
    if h_status != "OK" or not h_data:
        raise GmailSyncIncompleteError("Échec de lecture des en-têtes Gmail; last_sync est conservé.")

    requested_ids = set(batch)
    seen_ids: set[bytes] = set()
    result: list[tuple[bytes, str, str, str, int]] = []
    for item in h_data:
        if not isinstance(item, tuple) or len(item) < 2:
            continue
        meta = item[0].decode("latin-1", errors="replace")
        match = re.search(r"\bUID\s+(\d+)\b", meta, re.IGNORECASE)
        if not match:
            raise GmailSyncIncompleteError("UID absent des métadonnées FETCH d’en-tête; last_sync est conservé.")
        msg_id = match.group(1).encode("ascii")
        if msg_id not in requested_ids:
            raise GmailSyncIncompleteError("La réponse IMAP contient un identifiant inattendu; last_sync est conservé.")
        if msg_id in seen_ids:
            raise GmailSyncIncompleteError("La réponse IMAP contient un identifiant dupliqué; last_sync est conservé.")
        seen_ids.add(msg_id)

        raw_headers = item[1]
        if not isinstance(raw_headers, bytes) or len(raw_headers) > MAX_HEADER_BYTES:
            raise GmailSyncIncompleteError("En-têtes Gmail absents ou hors budget; last_sync est conservé.")
        if len(raw_headers) == MAX_HEADER_BYTES and not (
            raw_headers.endswith(b"\r\n\r\n") or raw_headers.endswith(b"\n\n")
        ):
            raise GmailSyncIncompleteError("En-têtes Gmail tronqués; last_sync est conservé.")

        size_match = re.search(r"RFC822\.SIZE\s+(\d+)", meta, re.IGNORECASE)
        if not size_match:
            raise GmailSyncIncompleteError("Taille RFC822 absente; last_sync est conservé.")
        message_size = int(size_match.group(1))
        if message_size < 1:
            raise GmailSyncIncompleteError("Taille RFC822 invalide; last_sync est conservé.")

        header_msg = email.message_from_bytes(raw_headers)
        subject = _decode_str(header_msg.get("Subject"))
        sender = _decode_str(header_msg.get("From"))
        date_hdr = header_msg.get("Date") or ""
        result.append((msg_id, subject, sender, date_hdr, message_size))

    missing_ids = requested_ids - seen_ids
    if missing_ids:
        raise GmailSyncIncompleteError("Certains en-têtes Gmail manquent dans la réponse IMAP; last_sync est conservé.")
    return result


def _fetch_message_text_and_links(
    imap: imaplib.IMAP4_SSL,
    msg_id: bytes,
    expected_size: int,
) -> tuple[str, list[str]]:
    if expected_size < 1 or expected_size > MAX_EMAIL_BYTES:
        raise GmailSyncIncompleteError("Message hors budget MIME; last_sync est conservé.")
    fetch_spec = f"(BODY.PEEK[]<0.{MAX_EMAIL_BYTES + 1}>)"
    f_status, f_data = imap.uid("FETCH", msg_id, fetch_spec)
    if f_status != "OK" or not f_data:
        raise GmailSyncIncompleteError("Échec de lecture du corps Gmail; last_sync est conservé.")

    tuples = [item for item in f_data if isinstance(item, tuple) and len(item) >= 2]
    if len(tuples) != 1:
        raise GmailSyncIncompleteError("Réponse FETCH du corps absente, partielle ou ambiguë; last_sync est conservé.")
    meta = tuples[0][0].decode("latin-1", errors="replace")
    match = re.search(r"\bUID\s+(\d+)\b", meta, re.IGNORECASE)
    if not match or match.group(1).encode("ascii") != msg_id:
        raise GmailSyncIncompleteError("UID FETCH du corps inattendu; last_sync est conservé.")

    raw_msg = tuples[0][1]
    if not isinstance(raw_msg, bytes) or len(raw_msg) != expected_size or len(raw_msg) > MAX_EMAIL_BYTES:
        raise GmailSyncIncompleteError("Corps MIME incomplet, divergent ou hors budget; last_sync est conservé.")
    msg = email.message_from_bytes(raw_msg)
    return _extract_body_and_links(msg)


def _parse_email_date(date_header: str) -> Optional[datetime]:
    if not date_header or not date_header.strip():
        return None
    try:
        parsed = email.utils.parsedate_to_datetime(date_header)
        if parsed is None:
            return None
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed.astimezone(timezone.utc)
    except (TypeError, ValueError, OverflowError):
        return None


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

        recent_ids = list(reversed(all_ids))
        candidates: list[tuple[bytes, str, str, str, int]] = []
        for start in range(0, len(recent_ids), 50):
            batch = recent_ids[start:start + 50]
            headers = _fetch_message_headers(imap, batch)
            for msg_id, subject, sender, date_hdr, message_size in headers:
                if not should_scan_email_headers(sender, subject):
                    continue
                candidates.append((msg_id, subject, sender, date_hdr, message_size))
                if len(candidates) > MAX_CANDIDATE_EMAILS:
                    raise GmailSyncIncompleteError(
                        "Plus de 200 e-mails de livraison candidats; réduis la période puis relance."
                    )

        for msg_id, subject, sender, date_hdr, message_size in candidates:
            scanned += 1
            body, links = _fetch_message_text_and_links(imap, msg_id, message_size)
            email_dt = _parse_email_date(date_hdr)
            extracted = extract_parcels_from_email(subject, sender, body, links, email_dt)
            for item in extracted:
                code = item["tracking_number"]
                if code in found:
                    existing = found[code]
                    nouvelle_date = item.get("email_date") or ""
                    date_existante = existing.get("email_date") or ""
                    if nouvelle_date and (not date_existante or nouvelle_date > date_existante):
                        existing["email_date"] = nouvelle_date
                        existing["email_subject"] = item.get("email_subject") or existing.get("email_subject")
                        existing["merchant"] = item.get("merchant") or existing.get("merchant")
                        existing["title"] = item.get("title") or existing.get("title")
                    if not existing.get("tracking_url") and item.get("tracking_url"):
                        existing["tracking_url"] = item["tracking_url"]
                    if not existing.get("pickup_code") and item.get("pickup_code"):
                        existing["pickup_code"] = item["pickup_code"]
                    if not existing.get("pickup_deadline") and item.get("pickup_deadline"):
                        existing["pickup_deadline"] = item["pickup_deadline"]
                    if not existing.get("pickup_location") and item.get("pickup_location"):
                        existing["pickup_location"] = item["pickup_location"]
                    continue
                found[code] = item
    except Exception as exc:
        # Ne jamais toucher last_sync ici : le prochain passage doit reprendre la période.
        store["last_error"] = str(exc)[:180]
        _save_store(store)
        raise
    finally:
        try:
            imap.logout()
        except Exception:
            pass

    parcels = sorted(found.values(), key=lambda item: item["email_date"] or "", reverse=True)
    store["last_sync"] = datetime.now(timezone.utc).isoformat()
    store["found_count"] = len(parcels)
    store["last_error"] = None
    _save_store(store)
    return {"scanned": scanned, "parcels": parcels, "synced_at": store["last_sync"]}
