"""Catalogue de 33 transporteurs et auto-détection par numéro de suivi."""
from __future__ import annotations
import re
from typing import Optional

CARRIERS: list[dict] = [
    {
        "id": "ups",
        "name": "UPS",
        "country": "INT",
        "url": "https://www.ups.com/track?loc=fr_FR&tracknum={num}",
        "patterns": [r"^1Z[0-9A-Z]{16}$", r"^T\d{10}$"],
        "priority": 100,
    },
    {
        "id": "chronopost",
        "name": "Chronopost",
        "country": "FR",
        "url": "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT={num}",
        "patterns": [
            r"^(XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ|ET|EX)\d{9}[A-Z]{2}$",
            r"^FR\d{11}[A-Z]{2}$",
        ],
        "priority": 99,
    },
    {
        "id": "amazon",
        "name": "Amazon Logistics",
        "country": "INT",
        "url": "https://track.amazon.fr/tracking/{num}",
        "patterns": [r"^TBA\d{12}$", r"^TBC\d{12}$", r"^TBM\d{12}$", r"^FR[A-Z0-9]{10,12}$"],
        "priority": 96,
    },
    {
        "id": "yunexpress",
        "name": "YunExpress",
        "country": "CN",
        "url": "https://www.yuntrack.com/Track/Detail?id={num}",
        "patterns": [r"^YT\d{16}$", r"^YUN\d{14,18}$"],
        "priority": 95,
    },
    {
        "id": "cainiao",
        "name": "Cainiao",
        "country": "CN",
        "url": "https://global.cainiao.com/detail.htm?mailNoList={num}",
        "patterns": [r"^LP\d{14,18}$", r"^CNFR\d{10,16}$", r"^CN[A-Z]{2}\d{10,16}$", r"^CAINIAO\d{8,}$", r"^S\d{15,18}$"],
        "priority": 94,
    },
    {
        "id": "yanwen",
        "name": "Yanwen",
        "country": "CN",
        "url": "https://track.yw56.com.cn/en/querydel?nums={num}",
        "patterns": [r"^YW\d{12,18}$", r"^UV\d{9}UZ$", r"^UD\d{9}NL$", r"^VR\d{9}YP$"],
        "priority": 93,
    },
    {
        "id": "colissimo",
        "name": "Colissimo",
        "country": "FR",
        "url": "https://www.laposte.fr/outils/suivre-vos-envois?code={num}",
        "patterns": [
            r"^[6789][A-Z]\d{11}$",
            r"^C[A-Z]\d{9}FR$",
        ],
        "priority": 92,
    },
    {
        "id": "fourpx",
        "name": "4PX",
        "country": "CN",
        "url": "https://track.4px.com/#/result/0/{num}",
        "patterns": [r"^4PX\d{12,18}$", r"^F\d{15,18}$"],
        "priority": 91,
    },
    {
        "id": "postnl",
        "name": "PostNL",
        "country": "NL",
        "url": "https://postnl.nl/tracktrace/?B={num}&D=FR",
        "patterns": [r"^3S[A-Z0-9]{11,16}$", r"^[A-Z]{2}\d{9}NL$"],
        "priority": 90,
    },
    {
        "id": "usps",
        "name": "USPS",
        "country": "US",
        "url": "https://tools.usps.com/go/TrackConfirmAction?tLabels={num}",
        "patterns": [r"^(94|93|92|95)\d{18,20}$", r"^[A-Z]{2}\d{9}US$"],
        "priority": 89,
    },
    {
        "id": "royalmail",
        "name": "Royal Mail",
        "country": "GB",
        "url": "https://www.royalmail.com/track-your-item#/tracking-results/{num}",
        "patterns": [r"^[A-Z]{2}\d{9}GB$"],
        "priority": 89,
    },
    {
        "id": "bpost",
        "name": "bpost",
        "country": "BE",
        "url": "https://track.bpost.cloud/btr/web/#/search?itemCode={num}",
        "patterns": [r"^3232\d{18,22}$", r"^[A-Z]{2}\d{9}BE$"],
        "priority": 89,
    },
    {
        "id": "correos",
        "name": "Correos",
        "country": "ES",
        "url": "https://www.correos.es/es/en/tools/tracker/items?id={num}",
        "patterns": [r"^[A-Z]{2}\d{9}ES$", r"^PQ\d{18,22}$"],
        "priority": 89,
    },
    {
        "id": "poste_italiane",
        "name": "Poste Italiane",
        "country": "IT",
        "url": "https://www.poste.it/cerca/index.html#/risultati-spedizioni/{num}",
        "patterns": [r"^[A-Z]{2}\d{9}IT$"],
        "priority": 89,
    },
    {
        "id": "swisspost",
        "name": "Swiss Post",
        "country": "CH",
        "url": "https://service.post.ch/ekp-web/ui/entry/shipping/1/parcel/detail?parcelId={num}",
        "patterns": [r"^99\d{16}$", r"^[A-Z]{2}\d{9}CH$"],
        "priority": 89,
    },
    {
        "id": "canadapost",
        "name": "Canada Post",
        "country": "CA",
        "url": "https://www.canadapost-postescanada.ca/track-reperage/en#/search?searchFor={num}",
        "patterns": [r"^[A-Z]{2}\d{9}CA$"],
        "priority": 89,
    },
    {
        "id": "vintedgo",
        "name": "Vinted Go",
        "country": "EU",
        "url": "https://vintedgo.com/fr/tracking/{num}",
        "patterns": [r"^VG[0-9A-Z]{8,16}$", r"^VINT[0-9A-Z]{6,14}$", r"^H[1-9]\d{9,15}$"],
        "priority": 88,
    },
    {
        "id": "dhl_paket",
        "name": "DHL Paket",
        "country": "DE",
        "url": "https://www.dhl.de/en/privatkunden/pakete-empfangen/verfolgen.html?piececode={num}",
        "patterns": [r"^0034\d{16}$", r"^C[YL]\d{9}DE$"],
        "priority": 87,
    },
    {
        "id": "dhl_express",
        "name": "DHL Express",
        "country": "INT",
        "url": "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id={num}",
        "patterns": [r"^J{1,2}D\d{18}$", r"^\d{10}$"],
        "priority": 70,
    },
    {
        "id": "inpost",
        "name": "InPost",
        "country": "EU",
        "url": "https://inpost.fr/suivi-de-colis?number={num}",
        "patterns": [r"^6\d{23}$", r"^IP\d{10,16}$"],
        "priority": 86,
    },
    {
        "id": "shein",
        "name": "Shein Logistics",
        "country": "CN",
        "url": "https://www.17track.net/fr/track?nums={num}",
        "patterns": [r"^SH[A-Z]{0,2}\d{12,16}$", r"^G\d{13,15}$"],
        "priority": 85,
    },
    {
        "id": "jtexpress",
        "name": "J&T Express",
        "country": "CN",
        "url": "https://www.jtexpress.com/trajectoryQuery?waybillNo={num}",
        "patterns": [r"^JT\d{12,16}$", r"^63\d{13,15}$"],
        "priority": 84,
    },
    {
        "id": "colisprive",
        "name": "Colis Privé",
        "country": "FR",
        "url": "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis={num}",
        "patterns": [r"^[QC]\d{11}$", r"^5\d{16}$"],
        "priority": 83,
    },
    {
        "id": "relaiscolis",
        "name": "Relais Colis",
        "country": "FR",
        "url": "https://www.relaiscolis.com/suivi-de-colis/?code={num}",
        "patterns": [r"^[A-Z]{1,2}\d{8,10}RC$", r"^RC\d{8,12}$", r"^5\d{13}$"],
        "priority": 82,
    },
    {
        "id": "evri",
        "name": "Evri / Hermes",
        "country": "GB",
        "url": "https://www.evri.com/track/parcel/{num}",
        "patterns": [r"^H0[0-9A-Z]{14}$", r"^\d{16}$"],
        "priority": 75,
    },
    {
        "id": "dpd",
        "name": "DPD",
        "country": "EU",
        "url": "https://trace.dpd.fr/fr/trace/{num}",
        "patterns": [r"^\d{14}[A-Z]?$"],
        "priority": 66,
    },
    {
        "id": "schenker",
        "name": "DB Schenker",
        "country": "EU",
        "url": "https://www.dbschenker.com/app/tracking-public/?refNumber={num}",
        "patterns": [r"^DE\d{10,16}$", r"^DBS[A-Z0-9]{8,14}$", r"^SC\d{8,14}$"],
        "priority": 65,
    },
    {
        "id": "fedex",
        "name": "FedEx",
        "country": "INT",
        "url": "https://www.fedex.com/fedextrack/?trknbr={num}",
        "patterns": [r"^DT\d{12}$", r"^\d{15}$", r"^\d{20}$", r"^\d{12}$"],
        "priority": 62,
    },
    {
        "id": "gls",
        "name": "GLS",
        "country": "EU",
        "url": "https://gls-group.com/FR/fr/suivi-colis?match={num}",
        "patterns": [r"^Z\d{7,10}$", r"^\d{11}$"],
        "priority": 68,
    },
    {
        "id": "laposte",
        "name": "La Poste",
        "country": "FR",
        "url": "https://www.laposte.fr/outils/suivre-vos-envois?code={num}",
        "patterns": [
            r"^[A-Z]{2}\d{9}[A-Z]{2}$",
            r"^(1K|1H|1D|2C|2K|2L|3C|3D|3K|3S|4G|4N|5A|5B|5C|5D|5K|5R)\d{11}$",
            r"^\d[A-Z]\d{11}$",
        ],
        "priority": 60,
    },
    {
        "id": "mondialrelay",
        "name": "Mondial Relay",
        "country": "FR",
        "url": "https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition={num}",
        "patterns": [r"^MR\d{8,10}$", r"^\d{8}$"],
        "priority": 55,
    },
    {
        "id": "tnt",
        "name": "TNT",
        "country": "EU",
        "url": "https://www.tnt.com/express/fr_fr/site/outils-expedition/suivi.html?searchType=CON&cons={num}",
        "patterns": [r"^GE\d{9}WW$", r"^\d{9}$"],
        "priority": 52,
    },
    {
        "id": "geodis",
        "name": "Geodis",
        "country": "FR",
        "url": "https://www.geodis.com/fr/suivi-colis?ref={num}",
        "patterns": [r"^(?:GEO|GD)[A-Z0-9]{7,14}$", r"^320\d{9,13}$", r"^[A-Z]{2}\d{10,12}$"],
        "priority": 40,
    },
]

CARRIER_BY_ID = {c["id"]: c for c in CARRIERS}

# Règles ordonnées par précision pour éviter toute collision (ex: Chronopost FR... vs Amazon, Evri H0... vs Vinted Go, GLS 11 ch. vs FedEx 12 ch.)
_ORDERED_RULES: list[tuple[str, re.Pattern[str]]] = [
    ("ups", re.compile(r"^1Z[0-9A-Z]{16}$")),
    ("ups", re.compile(r"^T\d{10}$")),
    ("chronopost", re.compile(r"^(XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ|ET|EX)\d{9}[A-Z]{2}$")),
    ("chronopost", re.compile(r"^FR\d{11}[A-Z]{2}$")),
    ("amazon", re.compile(r"^TBA\d{12}$")),
    ("amazon", re.compile(r"^TBC\d{12}$")),
    ("amazon", re.compile(r"^TBM\d{12}$")),
    ("amazon", re.compile(r"^FR[A-Z0-9]{10,12}$")),
    ("yunexpress", re.compile(r"^YT\d{16}$")),
    ("yunexpress", re.compile(r"^YUN\d{14,18}$")),
    ("cainiao", re.compile(r"^LP\d{14,18}$")),
    ("cainiao", re.compile(r"^CNFR\d{10,16}$")),
    ("cainiao", re.compile(r"^CN[A-Z]{2}\d{10,16}$")),
    ("cainiao", re.compile(r"^CAINIAO\d{8,}$")),
    ("cainiao", re.compile(r"^S\d{15,18}$")),
    ("yanwen", re.compile(r"^YW\d{12,18}$")),
    ("yanwen", re.compile(r"^UV\d{9}UZ$")),
    ("yanwen", re.compile(r"^UD\d{9}NL$")),
    ("yanwen", re.compile(r"^VR\d{9}YP$")),
    ("colissimo", re.compile(r"^[6789][A-Z]\d{11}$")),
    ("colissimo", re.compile(r"^C[A-Z]\d{9}FR$")),
    ("fourpx", re.compile(r"^4PX\d{12,18}$")),
    ("fourpx", re.compile(r"^F\d{15,18}$")),
    ("postnl", re.compile(r"^3S[A-Z0-9]{11,16}$")),
    ("postnl", re.compile(r"^[A-Z]{2}\d{9}NL$")),
    ("usps", re.compile(r"^(94|93|92|95)\d{18,20}$")),
    ("usps", re.compile(r"^[A-Z]{2}\d{9}US$")),
    ("royalmail", re.compile(r"^[A-Z]{2}\d{9}GB$")),
    ("bpost", re.compile(r"^3232\d{18,22}$")),
    ("bpost", re.compile(r"^[A-Z]{2}\d{9}BE$")),
    ("correos", re.compile(r"^[A-Z]{2}\d{9}ES$")),
    ("correos", re.compile(r"^PQ\d{18,22}$")),
    ("poste_italiane", re.compile(r"^[A-Z]{2}\d{9}IT$")),
    ("swisspost", re.compile(r"^99\d{16}$")),
    ("swisspost", re.compile(r"^[A-Z]{2}\d{9}CH$")),
    ("canadapost", re.compile(r"^[A-Z]{2}\d{9}CA$")),
    ("evri", re.compile(r"^H0[0-9A-Z]{14}$")),
    ("vintedgo", re.compile(r"^VG[0-9A-Z]{8,16}$")),
    ("vintedgo", re.compile(r"^VINT[0-9A-Z]{6,14}$")),
    ("dhl_paket", re.compile(r"^0034\d{16}$")),
    ("dhl_paket", re.compile(r"^C[YL]\d{9}DE$")),
    ("dhl_express", re.compile(r"^J{1,2}D\d{18}$")),
    ("gls", re.compile(r"^Z\d{7,10}$")),
    ("inpost", re.compile(r"^6\d{23}$")),
    ("inpost", re.compile(r"^IP\d{10,16}$")),
    ("shein", re.compile(r"^SH[A-Z]{0,2}\d{12,16}$")),
    ("shein", re.compile(r"^G\d{13,15}$")),
    ("jtexpress", re.compile(r"^JT\d{12,16}$")),
    ("jtexpress", re.compile(r"^63\d{13,15}$")),
    ("colisprive", re.compile(r"^[QC]\d{11}$")),
    ("colisprive", re.compile(r"^5\d{16}$")),
    ("relaiscolis", re.compile(r"^[A-Z]{1,2}\d{8,10}RC$")),
    ("relaiscolis", re.compile(r"^RC\d{8,12}$")),
    ("relaiscolis", re.compile(r"^5\d{13}$")),
    ("mondialrelay", re.compile(r"^MR\d{8,10}$")),
    ("tnt", re.compile(r"^GE\d{9}WW$")),
    ("fedex", re.compile(r"^DT\d{12}$")),
    ("schenker", re.compile(r"^DE\d{10,16}$")),
    ("schenker", re.compile(r"^DBS[A-Z0-9]{8,14}$")),
    ("schenker", re.compile(r"^SC\d{8,14}$")),
    ("geodis", re.compile(r"^(?:GEO|GD)[A-Z0-9]{7,14}$")),
    ("geodis", re.compile(r"^320\d{9,13}$")),
    ("vintedgo", re.compile(r"^H[1-9]\d{9,15}$")),
    ("evri", re.compile(r"^\d{16}$")),
    ("dpd", re.compile(r"^\d{14}[A-Z]?$")),
    ("fedex", re.compile(r"^\d{15}$")),
    ("fedex", re.compile(r"^\d{20}$")),
    ("fedex", re.compile(r"^\d{12}$")),
    ("gls", re.compile(r"^\d{11}$")),
    ("dhl_express", re.compile(r"^\d{10}$")),
    ("laposte", re.compile(r"^[A-Z]{2}\d{9}[A-Z]{2}$")),
    ("laposte", re.compile(r"^(1K|1H|1D|2C|2K|2L|3C|3D|3K|3S|4G|4N|5A|5B|5C|5D|5K|5R)\d{11}$")),
    ("laposte", re.compile(r"^\d[A-Z]\d{11}$")),
    ("mondialrelay", re.compile(r"^\d{8}$")),
    ("tnt", re.compile(r"^\d{9}$")),
    ("geodis", re.compile(r"^[A-Z]{2}\d{10,12}$")),
]

_CHRONO_PREFIXES = {
    "XT", "XR", "XW", "XS", "XL", "XA", "XB", "XC", "XD", "XE", "XF", "XG",
    "XH", "XI", "XJ", "XK", "XM", "XN", "XO", "XP", "XQ", "XY", "XZ", "ET", "EX",
}

_FALLBACK = {
    "id": "other",
    "name": "Autre transporteur",
    "country": "INT",
    "url": "https://www.17track.net/fr/track?nums={num}",
    "patterns": [],
    "priority": 0,
}


def normalize_number(raw: str) -> str:
    return re.sub(r"[^A-Za-z0-9]", "", raw or "").upper()


def get_carrier(carrier_id: Optional[str]) -> dict:
    if not carrier_id:
        return _FALLBACK
    return CARRIER_BY_ID.get(carrier_id.lower().strip(), _FALLBACK)


def detect_carrier(raw_number: str) -> dict:
    num = normalize_number(raw_number)
    if not num or len(num) < 8:
        return _FALLBACK
    if re.match(r"^[A-Z]{2}\d{9}FR$", num):
        return (
            CARRIER_BY_ID["chronopost"]
            if num[:2] in _CHRONO_PREFIXES
            else CARRIER_BY_ID["colissimo"]
        )
    for cid, rx in _ORDERED_RULES:
        if rx.match(num):
            return CARRIER_BY_ID[cid]
    return _FALLBACK


def tracking_url(number: str, carrier_id: Optional[str] = None) -> str:
    num = normalize_number(number)
    c = get_carrier(carrier_id) if carrier_id else detect_carrier(num)
    return c["url"].format(num=num)


def public_catalog() -> list[dict]:
    return [{"id": c["id"], "name": c["name"], "country": c["country"]} for c in CARRIERS]
