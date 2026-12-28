"""Tests unitaires pour le filtrage et l'extraction Gmail (serveur/gmail_sync.py).

Toutes les fixtures ci-dessous sont intégralement inventées.
"""
import os
import sys
import unittest
from datetime import datetime, timezone

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

import gmail_sync as gs


FIXED_DT = datetime(2026, 12, 20, 10, 0, 0, tzinfo=timezone.utc)


def _valid_s10(prefix: str, digits8: str, country: str) -> str:
    weights = (8, 6, 4, 2, 3, 5, 9, 7)
    total = sum(int(digits8[i]) * weights[i] for i in range(8))
    rem = 11 - (total % 11)
    check = 0 if rem == 10 else (5 if rem == 11 else rem)
    return f"{prefix}{digits8}{check}{country}"


def _valid_ups(body15: str) -> str:
    odd = 0
    even = 0
    for idx, ch in enumerate(body15):
        val = int(ch) if ch.isdigit() else ((ord(ch) - 63) % 10)
        if idx % 2 == 0:
            odd += val
        else:
            even += val
    check = (10 - ((odd + 2 * even) % 10)) % 10
    return f"1Z{body15}{check}"


def _valid_fedex12(digits11: str) -> str:
    weights = (3, 1, 7, 3, 1, 7, 3, 1, 7, 3, 1)
    rem = sum(int(digits11[i]) * weights[i] for i in range(11)) % 11
    check = 0 if rem == 10 else rem
    return f"{digits11}{check}"


def _valid_gs1(prefix_body: str) -> str:
    total = 0
    for idx, ch in enumerate(reversed(prefix_body)):
        total += int(ch) * (3 if idx % 2 == 0 else 1)
    check = (10 - (total % 10)) % 10
    return f"{prefix_body}{check}"


class TestGmailFalsePositivesRejected(unittest.TestCase):
    def test_laposte_marketing_newsletter_with_click_trackers_rejected(self):
        subject = "Et si vous offriez des objets collectors de La Poste ?"
        sender = '"La Poste" <newsletter@info.laposte.fr>'
        body = (
            "Découvrez nos idées cadeaux en boutique. "
            "Profitez de nos offres exclusives pour les fêtes. "
            "Pied de page : suivi de colis, envoi, retrait en bureau de poste."
        )
        links = [
            "https://t1.info.laposte.fr/r/?id=h99ab1234,3fe6b9dd,8a33c8&e=abc",
            "https://form.laposte.fr/webApp/lpAvisNLGp?id=FAKEFORMID12345",
            "https://www.laposte.fr/boutique?ref=NOEL202699",
        ]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(res, [])

    def test_laposte_post_office_hours_rejected(self):
        subject = "Votre bureau de poste de Ville-Exemple adapte ses horaires"
        sender = '"La Poste" <info@info.laposte.fr>'
        body = (
            "À partir de lundi, votre bureau de poste ouvre de 9h à 17h. "
            "Retrouvez nos services Colissimo et suivi en ligne."
        )
        links = [
            "https://t1.info.laposte.fr/r/?id=h12cd3456,400cc3e2,9b11a2",
            "https://form.laposte.fr/webApp/lpAvisNLGp?id=SURVEYTOKEN99",
        ]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(res, [])

    def test_laposte_schedule_change_notice_rejected(self):
        subject = "Changement des horaires de votre bureau de poste de Givet"
        sender = '"La Poste" <notifications@laposte.fr>'
        body = (
            "Les horaires de votre bureau sont modifiés à partir de lundi. "
            "Ouverture de 9h à 12h et de 14h à 17h. "
            "Identifiant établissement : 6A12345678901."
        )
        links = ["https://www.laposte.fr/bureaux-de-poste/givet?code=6A12345678901"]
        self.assertFalse(gs.should_scan_email_headers(sender, subject))
        self.assertEqual(gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT), [])

    def test_banque_postale_banking_email_rejected(self):
        subject = "Votre relevé bancaire mensuel est disponible"
        sender = '"La Banque Postale" <nepasrepondre@labanquepostale.fr>'
        body = (
            "Votre virement de 250,00 EUR a été effectué. "
            "Compte n° 12345678901 · Référence 98765432."
        )
        links = ["https://www.labanquepostale.fr/particulier/compte?id=12345678"]
        self.assertFalse(gs.should_scan_email_headers(sender, subject))
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(res, [])

    def test_digiposte_document_rejected(self):
        subject = "Un nouveau document a été déposé dans votre coffre-fort"
        sender = '"Digiposte" <noreply@digiposte.fr>'
        body = "Bulletin de paie disponible. Référence document : 6A12345678901."
        self.assertFalse(gs.should_scan_email_headers(sender, subject))
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(res, [])

    def test_laposte_lettre_recommandee_rejected(self):
        subject = "Votre lettre recommandée 2C12345678901 a été distribuée"
        sender = '"La Poste" <suivi@laposte.fr>'
        body = (
            "Bonjour, votre lettre recommandée n° 2C12345678901 "
            "a bien été remise au destinataire."
        )
        links = ["https://www.laposte.fr/outils/suivre-vos-envois?code=2C12345678901"]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(res, [])

    def test_laposte_security_account_email_rejected(self):
        subject = "Sécurité de votre compte La Poste"
        sender = '"La Poste" <securite@laposte.fr>'
        body = (
            "Connexion inhabituelle détectée. "
            "Votre code de vérification : 84729103. "
            "Si vous n'êtes pas à l'origine de cette demande, changez votre mot de passe."
        )
        links = ["https://moncompte.laposte.fr/securite?id=84729103"]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(res, [])

    def test_invoice_order_and_phone_numbers_rejected(self):
        subject = "Confirmation de commande et facture"
        sender = '"Boutique Exemple" <commandes@amazon.fr>'
        body = (
            "Merci pour votre achat ! "
            "Commande n° 3078714134583188 · Facture n° 84729103 · "
            "SIRET 12345678901234 · Service client : 0123456789 ou +33612345678."
        )
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(res, [])

    def test_sender_alone_never_enough_without_delivery_context(self):
        subject = "Information sur votre dossier"
        sender = '"La Poste" <contact@laposte.fr>'
        body = "Bonjour, nous avons bien enregistré votre demande. Référence interne 6A12345678901."
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(res, [])

    def test_loose_numeric_without_explicit_label_rejected(self):
        subject = "Offre spéciale Mondial Relay"
        sender = '"Mondial Relay" <news@mondialrelay.fr>'
        body = "Profitez de -20% sur votre prochain envoi avec votre numéro client 84729103."
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(res, [])

    def test_invalid_checksums_rejected(self):
        bad_ups = _valid_ups("999AA1012345678")
        bad_ups = bad_ups[:-1] + str((int(bad_ups[-1]) + 1) % 10)
        bad_fedex = _valid_fedex12("78945612345")
        bad_fedex = bad_fedex[:-1] + str((int(bad_fedex[-1]) + 1) % 10)
        bad_s10 = _valid_s10("CY", "12345678", "FR")
        bad_s10 = bad_s10[:10] + str((int(bad_s10[10]) + 1) % 10) + "FR"
        bad_dhl = _valid_gs1("0034043416109404255")
        bad_dhl = bad_dhl[:-1] + str((int(bad_dhl[-1]) + 1) % 10)

        body = (
            f"Votre colis UPS {bad_ups}, votre colis FedEx numéro de suivi : {bad_fedex}, "
            f"votre colis Colissimo {bad_s10} et votre colis DHL {bad_dhl} sont expédiés."
        )
        res = gs.extract_parcels_from_email(
            "Vos colis sont en livraison",
            '"Expédition" <shipping@example.com>',
            body,
            [],
            FIXED_DT,
        )
        self.assertEqual(res, [])

    def test_excluded_meal_delivery_rejected(self):
        subject = "Votre commande Uber Eats est en cours de livraison"
        sender = '"Uber Eats" <noreply@ubereats.com>'
        body = "Votre colis 6A12345678901 arrive bientôt."
        self.assertFalse(gs.should_scan_email_headers(sender, subject))
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(res, [])


class TestGmailRealParcelsAccepted(unittest.TestCase):
    def test_colissimo_alphanumeric_and_official_link(self):
        subject = "Votre colis Colissimo est en cours de livraison"
        sender = '"Colissimo" <nepasrepondre@laposte.fr>'
        body = "Bonne nouvelle ! Votre colis 6A12345678901 sera livré aujourd'hui."
        links = ["https://www.laposte.fr/outils/suivre-vos-envois?code=6A12345678901"]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], "6A12345678901")
        self.assertEqual(res[0]["carrier"], "colissimo")

    def test_colissimo_s10_valid_checksum(self):
        code = _valid_s10("CY", "45678912", "FR")
        subject = "Expédition de votre colis"
        sender = '"Fnac" <commandes@fnac.com>'
        body = f"Votre colis Colissimo {code} a été remis au transporteur."
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], code)
        self.assertEqual(res[0]["carrier"], "colissimo")

    def test_chronopost_shipping_email(self):
        subject = "Votre colis Chronopost arrive demain"
        sender = '"Chronopost" <info@chronopost.fr>'
        body = "Suivez votre colis Chronopost XT123456789FR livré demain avant 13h."
        links = ["https://www.chronopost.fr/tracking-no-cms/suivi-page?listeNumerosLT=XT123456789FR"]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], "XT123456789FR")
        self.assertEqual(res[0]["carrier"], "chronopost")

    def test_mondial_relay_8_digits_with_explicit_label(self):
        subject = "Votre colis Mondial Relay est disponible en point relais"
        sender = '"Mondial Relay" <noreply@mondialrelay.fr>'
        body = (
            "Votre colis est arrivé au Point Relais Tabac du Centre. "
            "Numéro de suivi : 84729103. Code de retrait : 482910."
        )
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], "84729103")
        self.assertEqual(res[0]["carrier"], "mondialrelay")
        self.assertEqual(res[0]["pickup_code"], "482910")

    def test_mondial_relay_official_link(self):
        subject = "Suivi de votre colis"
        sender = '"Vinted" <no-reply@vinted.fr>'
        body = "Votre commande a été expédiée avec Mondial Relay."
        links = ["https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition=91827364"]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], "91827364")
        self.assertEqual(res[0]["carrier"], "mondialrelay")

    def test_aliexpress_cainiao_shipping_email(self):
        subject = "Colis DOFR1234567890123HD : avec le transporteur local"
        sender = '"AliExpress" <transaction@notice.aliexpress.com>'
        body = (
            "Votre colis DOFR1234567890123HD est en transit. "
            "Numéro de commande : 3078714134583188."
        )
        res = gs.extract_parcels_from_email(subject, sender, body, [], FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], "DOFR1234567890123HD")
        self.assertEqual(res[0]["carrier"], "cainiao")

    def test_amazon_tba_shipping_email(self):
        subject = "Expédié : votre commande Amazon arrive demain"
        sender = '"Amazon.fr" <shipment-tracking@amazon.fr>'
        body = "Votre colis Amazon est en route. Numéro de suivi : TBA123456789012."
        links = ["https://www.amazon.fr/progress-tracker/package?trackingId=TBA123456789012"]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["tracking_number"], "TBA123456789012")
        self.assertEqual(res[0]["carrier"], "amazon")

    def test_ups_and_fedex_valid_checksums(self):
        ups_code = _valid_ups("999AA1012345678")
        fedex_code = _valid_fedex12("78945612345")

        res_ups = gs.extract_parcels_from_email(
            "Votre colis arrive aujourd'hui",
            '"UPS" <pkginfo@ups.com>',
            f"Suivre votre colis UPS {ups_code}",
            [f"https://www.ups.com/track?tracknum={ups_code}"],
            FIXED_DT,
        )
        self.assertEqual([r["tracking_number"] for r in res_ups], [ups_code])
        self.assertEqual(res_ups[0]["carrier"], "ups")

        res_fedex = gs.extract_parcels_from_email(
            f"Your shipment is out for delivery today {fedex_code}",
            '"FedEx Tracking" <TrackingUpdates@fedex.com>',
            f"Your FedEx shipment {fedex_code} is scheduled to arrive today.",
            [f"https://www.fedex.com/apps/fedextrack/?trknbr={fedex_code}"],
            FIXED_DT,
        )
        self.assertEqual([r["tracking_number"] for r in res_fedex], [fedex_code])
        self.assertEqual(res_fedex[0]["carrier"], "fedex")

        # Le chemin officiel FedEx est imbriqué sous /apps/fedextrack/.
        res_fedex_link_only = gs.extract_parcels_from_email(
            "Suivi de votre colis",
            '"Expédition" <shipping@example.com>',
            "Votre colis est en route.",
            [f"https://www.fedex.com/apps/fedextrack/?trknbr={fedex_code}"],
            FIXED_DT,
        )
        self.assertEqual([r["tracking_number"] for r in res_fedex_link_only], [fedex_code])

    def test_spoofed_or_non_https_tracking_hosts_are_rejected(self):
        code = _valid_ups("999AA1012345678")
        subject = "Suivi de votre colis"
        sender = '"Transport" <shipping@example.com>'
        body = "Votre colis sera livré prochainement."
        invalid_links = [
            f"https://www.ups.com.evil.example/track?tracknum={code}",
            f"https://evil-ups.com/track?tracknum={code}",
            f"https://evil.example/?next=www.ups.com/track?tracknum={code}",
            f"http://www.ups.com/track?tracknum={code}",
            f"https://user@www.ups.com/track?tracknum={code}",
            f"https://www.ups.com:444/track?tracknum={code}",
        ]
        for link in invalid_links:
            with self.subTest(link=link):
                self.assertEqual(gs.extract_parcels_from_email(subject, sender, body, [link], FIXED_DT), [])

        valid = gs.extract_parcels_from_email(
            subject, sender, body, [f"https://www.ups.com/track?tracknum={code}"], FIXED_DT
        )
        self.assertEqual([item["tracking_number"] for item in valid], [code])

    def test_missing_email_date_is_not_fabricated_by_parser(self):
        subject = "Votre colis Mondial Relay est disponible"
        sender = '"Mondial Relay" <noreply@mondialrelay.fr>'
        body = "Votre colis sera disponible dans 3 jours. Numéro de suivi : 84729103."
        res = gs.extract_parcels_from_email(subject, sender, body, [], None)
        self.assertEqual(len(res), 1)
        self.assertEqual(res[0]["email_date"], "")
        self.assertIsNone(res[0]["pickup_deadline"])

    def test_multi_parcel_email_keeps_all_parcels(self):
        subject = "Vos 3 colis ont été expédiés"
        sender = '"Decathlon" <suivi@decathlon.fr>'
        body = (
            "Votre commande part en plusieurs colis : "
            "Colis 1 (Colissimo) : 6A11111111112 ; "
            "Colis 2 (Colissimo) : 8G22222222223 ; "
            "Colis 3 (Chronopost) : XT987654321FR."
        )
        links = [
            "https://www.laposte.fr/outils/suivre-vos-envois?code=6A11111111112",
            "https://www.chronopost.fr/tracking-no-cms/suivi-page?listeNumerosLT=XT987654321FR",
        ]
        res = gs.extract_parcels_from_email(subject, sender, body, links, FIXED_DT)
        nums = {r["tracking_number"] for r in res}
        self.assertEqual(nums, {"6A11111111112", "8G22222222223", "XT987654321FR"})


if __name__ == "__main__":
    unittest.main(verbosity=2)
