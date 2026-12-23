"""Prédiction IA d'arrivée des colis (Gemini) avec jours fériés français et fallback heuristique."""
from __future__ import annotations
import fcntl
import hashlib
import json
import os
import tempfile
import threading
import time
from contextlib import contextmanager
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import requests

PARIS = ZoneInfo("Europe/Paris")
GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
MODELES = [m for m in [os.environ.get("KARGO_GEMINI_MODEL"), "gemini-3-flash-preview", "gemini-2.5-flash", "gemini-3.1-flash-lite"] if m]
CACHE_TTL = 30 * 60
_cache: dict[str, tuple[float, dict]] = {}
_lock = threading.Lock()
JOURS = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]


def _paques(annee: int) -> date:
    a = annee % 19; b = annee // 100; c = annee % 100
    d = b // 4; e = b % 4; f = (b + 8) // 25; g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30; i = c // 4; k = c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7; m = (a + 11 * h + 22 * l) // 451
    mois = (h + l - 7 * m + 114) // 31; jour = ((h + l - 7 * m + 114) % 31) + 1
    return date(annee, mois, jour)


def feries_fr(annee: int) -> list[tuple[date, str]]:
    p = _paques(annee)
    return [
        (date(annee, 1, 1), "Jour de l'An"), (p + timedelta(days=1), "Lundi de Pâques"),
        (date(annee, 5, 1), "Fête du Travail"), (date(annee, 5, 8), "Victoire 1945"),
        (p + timedelta(days=39), "Ascension"), (p + timedelta(days=50), "Lundi de Pentecôte"),
        (date(annee, 7, 14), "Fête nationale"), (date(annee, 8, 15), "Assomption"),
        (date(annee, 11, 1), "Toussaint"), (date(annee, 11, 11), "Armistice"),
        (date(annee, 12, 25), "Noël"),
    ]


def contexte_calendrier(now: datetime) -> dict:
    today = now.date()
    feries = [
        {"date": d.isoformat(), "jour": JOURS[d.weekday()], "nom": n}
        for an in (today.year, today.year + 1) for d, n in feries_fr(an)
        if today <= d <= today + timedelta(days=45)
    ]
    periodes = []
    for an in (today.year, today.year + 1):
        for debut, fin, nom in [
            (date(an, 11, 24), date(an, 12, 2), "Black Friday / Cyber Monday : forte affluence transporteurs"),
            (date(an, 12, 10), date(an, 12, 24), "Rush de Noël : volumes records, tri saturé"),
            (date(an, 12, 24), date(an, 12, 24), "Réveillon de Noël : tournées écourtées"),
            (date(an, 12, 31), date(an, 12, 31), "Réveillon du Nouvel An : tournées écourtées"),
            (date(an, 1, 2), date(an, 1, 10), "Retours post-fêtes : forte affluence"),
        ]:
            if fin >= today and debut <= today + timedelta(days=45):
                periodes.append({"debut": debut.isoformat(), "fin": fin.isoformat(), "nom": nom})
    return {
        "maintenant": now.strftime("%Y-%m-%d %H:%M"),
        "fuseau": now.tzname(),
        "jourSemaine": JOURS[now.weekday()],
        "joursFeries": feries,
        "periodesForteAffluence": periodes,
    }


def _cle_cache(c: dict) -> str:
    evs = c.get("evenements") or []
    dernier = evs[0] if evs else {}
    base = json.dumps([c.get("numeroSuivi"), c.get("statut"), dernier, c.get("adresseRelais"), c.get("lieuActuel"), c.get("dateLivraisonEstimee")], sort_keys=True, default=str)
    return hashlib.sha256(base.encode()).hexdigest()


def _jour_ouvre_suivant(d: date) -> date:
    feries = {x for x, _ in feries_fr(d.year)} | {x for x, _ in feries_fr(d.year + 1)}
    d = d + timedelta(days=1)
    while d.weekday() == 6 or d in feries:
        d += timedelta(days=1)
    return d


def heuristique(c: dict, now: datetime, raison: str = "") -> dict:
    statut = (c.get("statut") or "").lower()
    jours = 0 if "livraison" in statut or "out" in statut else 1 if "transit" in statut else 2
    d = now.date()
    for _ in range(max(jours, 1)):
        d = _jour_ouvre_suivant(d)
    if jours == 0:
        d = now.date()
    mois = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
    label = "Aujourd'hui" if d == now.date() else f"{JOURS[d.weekday()].capitalize()} {d.day} {mois[d.month - 1]}"
    impact = None
    if date(d.year, 12, 10) <= now.date() <= date(d.year, 12, 31):
        impact = "Période de fêtes : risque de +24 h sur le tri et la distribution."
    return {
        "dateEstimeeIA": label, "dateEstimeeISO": d.isoformat(), "confiance": 45,
        "resume": "Estimation calculée sans IA à partir du statut, des dimanches et des jours fériés.",
        "impactFetes": impact, "etapes": [], "conseil": None,
        "source": "heuristique", "raison": raison or None,
    }


PROMPT = """Tu es un expert de la logistique colis en France. Analyse ce colis et prédis sa date réelle d'arrivée.
Tiens compte : position actuelle vs destination/point relais, transporteur (rythmes de tri, pas de distribution le dimanche, samedi variable), jours fériés français et périodes de forte affluence fournis.
Calcule la durée réelle de chaque étape passée à partir des horodatages des événements, et estime la durée des étapes restantes.
Réponds UNIQUEMENT en JSON valide, en français, avec exactement ces clés :
{"dateEstimeeIA": string courte (ex. "Demain matin (23 déc.)"), "dateEstimeeISO": "AAAA-MM-JJ", "confiance": entier 0-100, "resume": 1 à 2 phrases, "impactFetes": string ou null, "etapes": [{"nom": string, "duree": string, "statut": "fait"|"en_cours"|"a_venir", "detail": string}], "conseil": string courte ou null}

Contexte calendrier : {cal}

Fiabilité historique mesurée chez cet utilisateur pour ce transporteur (écart = date réelle - date prédite ; positif = retard) : {hist}
Si des livraisons ont été mesurées, corrige ta date dans le sens de l'écart moyen constaté et ajuste "confiance" selon le taux d'exactitude à ±24 h (moins de 3 mesures = ajustement prudent).

Colis : {colis}
"""


def _appel_gemini(cle: str, prompt: str) -> dict:
    derniere = None
    for model in MODELES:
        try:
            r = requests.post(
                GEMINI_URL.format(model=model),
                headers={"x-goog-api-key": cle, "Content-Type": "application/json"},
                json={
                    "contents": [{"role": "user", "parts": [{"text": prompt}]}],
                    "generationConfig": {"responseMimeType": "application/json", "temperature": 0.3},
                },
                timeout=30,
            )
            if r.status_code != 200:
                derniere = f"{model}: HTTP {r.status_code}"
                continue
            txt = r.json()["candidates"][0]["content"]["parts"][0]["text"]
            data = json.loads(txt)
            if isinstance(data, list) and data:
                data = data[0]
            if not isinstance(data, dict) or "dateEstimeeIA" not in data:
                derniere = f"{model}: JSON inattendu"
                continue
            data["modele"] = model
            return data
        except Exception as e:  # noqa: BLE001
            derniere = f"{model}: {type(e).__name__}"
    raise RuntimeError(derniere or "Gemini indisponible")


def _nettoyer(d: dict) -> dict:
    try:
        conf = int(d.get("confiance") or 0)
    except (TypeError, ValueError):
        conf = 50
    etapes = []
    for e in (d.get("etapes") or [])[:12]:
        if isinstance(e, dict):
            st = e.get("statut") if e.get("statut") in ("fait", "en_cours", "a_venir") else "a_venir"
            etapes.append({"nom": str(e.get("nom") or "Étape"), "duree": str(e.get("duree") or ""), "statut": st, "detail": str(e.get("detail") or "")})
    impact = d.get("impactFetes")
    conseil = d.get("conseil")
    iso = str(d.get("dateEstimeeISO") or "").strip()[:10]
    try:
        iso = date.fromisoformat(iso).isoformat() if iso else None
    except ValueError:
        iso = None
    return {
        "dateEstimeeIA": str(d.get("dateEstimeeIA") or "Inconnue"),
        "dateEstimeeISO": iso,
        "confiance": max(0, min(100, conf)),
        "resume": str(d.get("resume") or ""),
        "impactFetes": str(impact) if impact else None,
        "etapes": etapes,
        "conseil": str(conseil) if conseil else None,
        "source": "gemini",
        "modele": d.get("modele"),
    }


ACCURACY_PATH = os.environ.get("KARGO_AI_ACCURACY", "/var/lib/kargo-server/ai_accuracy.json")


def _nettoyer_hist(h) -> dict | None:
    if not isinstance(h, dict):
        return None
    try:
        n = int(h.get("nbLivraisons") or 0)
        if n <= 0:
            return None
        return {
            "transporteur": str(h.get("transporteur") or "")[:40],
            "nbLivraisons": n,
            "ecartMoyenHeures": round(float(h.get("ecartMoyenHeures") or 0), 1),
            "tauxExact24h": max(0, min(100, int(h.get("tauxExact24h") or 0))),
        }
    except (TypeError, ValueError):
        return None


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


def _enregistrer_hist(h: dict) -> None:
    try:
        parent = os.path.dirname(os.path.abspath(ACCURACY_PATH)) or "."
        os.makedirs(parent, exist_ok=True)
        with _lock, _file_flock(ACCURACY_PATH + ".lock"):
            try:
                with open(ACCURACY_PATH, "r", encoding="utf-8") as f:
                    data = json.load(f)
            except (OSError, ValueError):
                data = {}
            if not isinstance(data, dict):
                data = {}
            data[h["transporteur"] or "inconnu"] = {**h, "maj": datetime.now(PARIS).isoformat()}
            raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
            tmp_path = None
            try:
                with tempfile.NamedTemporaryFile(dir=parent, prefix=".tmp-", delete=False) as tf:
                    tmp_path = tf.name
                    tf.write(raw)
                    tf.flush()
                    os.fsync(tf.fileno())
                os.chmod(tmp_path, 0o600)
                os.replace(tmp_path, ACCURACY_PATH)
                tmp_path = None
            finally:
                if tmp_path and os.path.exists(tmp_path):
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass
    except OSError:
        pass


def _hist_serveur(transporteur: str) -> dict | None:
    try:
        with open(ACCURACY_PATH, "r", encoding="utf-8") as f:
            return _nettoyer_hist((json.load(f) or {}).get(transporteur))
    except (OSError, ValueError, AttributeError):
        return None


def predire(colis: dict, force: bool = False, historique: dict | None = None) -> dict:
    now = datetime.now(PARIS)
    hist = _nettoyer_hist(historique)
    if hist:
        hist["transporteur"] = hist["transporteur"] or str(colis.get("transporteur") or "")
        _enregistrer_hist(hist)
    else:
        hist = _hist_serveur(str(colis.get("transporteur") or ""))
    cle_cache = _cle_cache(colis) + (f"|{hist['nbLivraisons']}|{hist['ecartMoyenHeures']}" if hist else "")
    if not force:
        with _lock:
            hit = _cache.get(cle_cache)
            if hit and time.time() - hit[0] < CACHE_TTL:
                return {**hit[1], "cache": True}
    cle = (os.environ.get("GEMINI_API_KEY") or os.environ.get("LLM_API_KEY") or "").strip()
    if not cle:
        return {**heuristique(colis, now, "Clé Gemini absente sur le serveur."), "historique": hist}
    champs = ["nom", "transporteur", "statut", "numeroSuivi", "dateCommande", "dateLivraisonEstimee", "lieuActuel", "adresseRelais", "marchand", "estRetour"]
    resume = {k: colis.get(k) for k in champs}
    resume["evenements"] = [
        {"date": e.get("date"), "lieu": e.get("lieu"), "description": e.get("description")}
        for e in (colis.get("evenements") or [])[:25] if isinstance(e, dict)
    ]
    prompt = PROMPT.replace("{cal}", json.dumps(contexte_calendrier(now), ensure_ascii=False)).replace("{colis}", json.dumps(resume, ensure_ascii=False, default=str)).replace("{hist}", json.dumps(hist, ensure_ascii=False) if hist else "aucune mesure pour l'instant")
    try:
        res = _nettoyer(_appel_gemini(cle, prompt))
    except Exception as e:  # noqa: BLE001
        return {**heuristique(colis, now, f"Gemini indisponible ({e})."), "historique": hist}
    res["genereLe"] = now.isoformat()
    res["historique"] = hist
    with _lock:
        _cache[cle_cache] = (time.time(), res)
        if len(_cache) > 300:
            for k, _ in sorted(_cache.items(), key=lambda kv: kv[1][0])[:100]:
                _cache.pop(k, None)
    return {**res, "cache": False}
