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
        "id": "amazon",
        "name": "Amazon Logistics",
        "country": "INT",
        "url": "https://track.amazon.fr/tracking/{num}",
        "patterns": [r"^TBA\d{12}$", r"^TBC\d{12}$", r"^TBM\d{12}$", r"^FR[A-Z0-9]{10,14}$"],
        "priority": 98,
    },
    {
        "id": "colissimo",
        "name": "Colissimo",
        "country": "FR",
        "url": "https://www.laposte.fr/outils/suivre-vos-envois?code={num}",
        "patterns": [
            r"^(6A|6C|6L|6M|6N|6P|6Q|6R|6S|6T|6U|6V|6W|6X|6Y|6Z|7A|7C|7D|7G|7H|7J|7K|7L|7M|7N|7P|7Q|7R|7S|7T|7U|7V|7W|7X|7Y|7Z|8G|8J|8K|8L|8M|8N|8P|8Q|8R|8S|8T|8U|8V|8W|8X|8Y|8Z|9G|9J|9K|9L|9M|9N|9V|9W|CB|CC|CD|CE|CF|CG|CH|CI|CJ|CK|CL|CM|CN|CO|CP|CQ|CR|CS|CT|CU|CV|CW|CX|CY|CZ)\d{11}$",
            r"^6[A-Z]\d{11}$",
            r"^8[A-Z]\d{11}$",
            r"^9[A-Z]\d{11}$",
            r"^C[A-Z]\d{9}FR$",
        ],
        "priority": 92,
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
        "priority": 94,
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
        "id": "vintedgo",
        "name": "Vinted Go",
        "country": "EU",
        "url": "https://vintedgo.com/fr/tracking/{num}",
        "patterns": [r"^VG[0-9A-Z]{8,16}$", r"^VINT[0-9A-Z]{6,14}$", r"^H\d{10,16}$"],
        "priority": 88,
    },
    {
        "id": "mondialrelay",
        "name": "Mondial Relay",
        "country": "FR",
        "url": "https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition={num}",
        "patterns": [r"^MR\d{8,10}$", r"^\d{8}$", r"^\d{10}$"],
        "priority": 55,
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
        "id": "colisprive",
        "name": "Colis Privé",
        "country": "FR",
        "url": "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis={num}",
        "patterns": [r"^Q\d{11}$", r"^C\d{11}$", r"^5\d{16}$"],
        "priority": 83,
    },
    {
        "id": "dpd",
        "name": "DPD",
        "country": "EU",
        "url": "https://trace.dpd.fr/fr/trace/{num}",
        "patterns": [r"^0\d{13}$", r"^\d{14}$", r"^[0-9]{14}[A-Z]?$"],
        "priority": 65,
    },
    {
        "id": "gls",
        "name": "GLS",
        "country": "EU",
        "url": "https://gls-group.com/FR/fr/suivi-colis?match={num}",
        "patterns": [r"^Z\d{7,10}$", r"^\d{11,12}$"],
        "priority": 50,
    },
    {
        "id": "dhl_express",
        "name": "DHL Express",
        "country": "INT",
        "url": "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id={num}",
        "patterns": [r"^JD\d{18}$", r"^JJD\d{18}$", r"^[0-9]{10}$"],
        "priority": 70,
    },
    {
        "id": "dhl_paket",
        "name": "DHL Paket",
        "country": "DE",
        "url": "https://www.dhl.de/en/privatkunden/pakete-empfangen/verfolgen.html?piececode={num}",
        "patterns": [r"^0034\d{16}$", r"^CY\d{9}DE$", r"^CL\d{9}DE$"],
        "priority": 87,
    },
    {
        "id": "fedex",
        "name": "FedEx",
        "country": "INT",
        "url": "https://www.fedex.com/fedextrack/?trknbr={num}",
        "patterns": [r"^\d{12}$", r"^\d{15}$", r"^\d{20}$", r"^DT\d{12}$"],
        "priority": 62,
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
        "id": "yunexpress",
        "name": "YunExpress",
        "country": "CN",
        "url": "https://www.yuntrack.com/Track/Detail?id={num}",
        "patterns": [r"^YT\d{16}$", r"^YUN\d{14,18}$"],
        "priority": 95,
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
        "id": "fourpx",
        "name": "4PX",
        "country": "CN",
        "url": "https://track.4px.com/#/result/0/{num}",
        "patterns": [r"^4PX\d{12,18}$", r"^F\d{15,18}$"],
        "priority": 91,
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
        "id": "shein",
        "name": "Shein Logistics",
        "country": "CN",
        "url": "https://www.17track.net/fr/track?nums={num}",
        "patterns": [r"^SH[A-Z]{0,2}\d{12,16}$", r"^G\d{13,15}$"],
        "priority": 85,
    },
    {
        "id": "usps",
        "name": "USPS",
        "country": "US",
        "url": "https://tools.usps.com/go/TrackConfirmAction?tLabels={num}",
        "patterns": [r"^(94|93|92|95)\d{20}$", r"^(94|93|92|95)\d{18}$", r"^[A-Z]{2}\d{9}US$"],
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
        "id": "postnl",
        "name": "PostNL",
        "country": "NL",
        "url": "https://postnl.nl/tracktrace/?B={num}&D=FR",
        "patterns": [r"^3S[A-Z0-9]{11,16}$", r"^[A-Z]{2}\d{9}NL$"],
        "priority": 90,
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
        "id": "evri",
        "name": "Evri / Hermes",
        "country": "GB",
        "url": "https://www.evri.com/track/parcel/{num}",
        "patterns": [r"^H0[0-9A-Z]{14}$", r"^\d{16}$"],
        "priority": 75,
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
        "patterns": [r"^[A-Z]{2}\d{10,12}$"],
        "priority": 40,
    },
    {
        "id": "schenker",
        "name": "DB Schenker",
        "country": "EU",
        "url": "https://www.dbschenker.com/app/tracking-public/?refNumber={num}",
        "patterns": [r"^DE\d{10,16}$"],
        "priority": 64,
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
]

CARRIER_BY_ID = {c["id"]: c for c in CARRIERS}

_COMPILED = [
    (c, [re.compile(p) for p in c["patterns"]])
    for c in sorted(CARRIERS, key=lambda x: -x["priority"])
]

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
            if num[:2] in {"XT", "XR", "XW", "XS", "XL", "XA", "XB", "XC", "XD", "XE", "XF", "XG", "XH", "XI", "XJ", "XK", "XM", "XN", "XO", "XP", "XQ", "XY", "XZ", "ET", "EX"}
            else CARRIER_BY_ID["colissimo"]
        )
    for carrier, regexes in _COMPILED:
        for rx in regexes:
            if rx.match(num):
                return carrier
    return _FALLBACK


def tracking_url(number: str, carrier_id: Optional[str] = None) -> str:
    num = normalize_number(number)
    c = get_carrier(carrier_id) if carrier_id else detect_carrier(num)
    return c["url"].format(num=num)


def public_catalog() -> list[dict]:
    return [{"id": c["id"], "name": c["name"], "country": c["country"]} for c in CARRIERS]
