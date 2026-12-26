from __future__ import annotations

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gmail_sync as gs


class SearchIMAP:
    def __init__(self, xgm_results=None, fallback_results=None):
        self.xgm_results = list(xgm_results or [])
        self.fallback_results = list(fallback_results or [])
        self.calls = []

    def uid(self, command, *args):
        self.calls.append((command, *args))
        if command == "SEARCH" and len(args) > 2 and args[2] == "X-GM-RAW":
            result = self.xgm_results.pop(0) if self.xgm_results else ("OK", [b""])
            if isinstance(result, BaseException):
                raise result
            return result
        if command == "SEARCH":
            return self.fallback_results.pop(0) if self.fallback_results else ("OK", [b""])
        raise AssertionError(f"Unexpected UID command: {command}")


class FetchIMAP:
    def __init__(self, header_data=None, body_data=None, header_status="OK", body_status="OK"):
        self.header_data = header_data
        self.body_data = body_data
        self.header_status = header_status
        self.body_status = body_status

    def uid(self, command, ids, spec):
        if command != "FETCH":
            raise AssertionError(f"Unexpected UID command: {command}")
        if "HEADER.FIELDS" in spec:
            return self.header_status, self.header_data
        return self.body_status, self.body_data


class GmailSyncSafetyTests(unittest.TestCase):
    def test_empty_x_gm_raw_is_a_valid_empty_result_without_fallback(self):
        imap = SearchIMAP(xgm_results=[("OK", [b""]), ("OK", [b""])])
        self.assertEqual(gs._search_candidate_ids(imap, 1), [])
        self.assertEqual(sum(1 for call in imap.calls if call[0] == "SEARCH" and len(call) == 2), 0)

    def test_x_gm_raw_error_uses_day_segmented_since_fallback(self):
        imap = SearchIMAP(
            xgm_results=[("NO", [None]), ("NO", [None])],
            fallback_results=[("OK", [b"11"]), ("OK", [b"12"])],
        )
        self.assertEqual(gs._search_candidate_ids(imap, 1), [b"11", b"12"])
        self.assertEqual(sum(1 for call in imap.calls if call[0] == "SEARCH" and len(call) == 2), 2)

    def test_x_gm_raw_read_exception_does_not_reuse_desynchronised_connection(self):
        imap = SearchIMAP(
            xgm_results=[RuntimeError("oversized or truncated SEARCH response")],
            fallback_results=[("OK", [b"11"]), ("OK", [b"12"])],
        )
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._search_candidate_ids(imap, 1)
        self.assertEqual(sum(1 for call in imap.calls if call[0] == "SEARCH" and len(call) == 2), 0)

    def test_search_rejects_more_than_2000_ids_in_one_segment(self):
        raw = b" ".join(str(i).encode() for i in range(1, 2002))
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._bounded_search_ids(raw)

    def test_search_rejects_invalid_and_duplicate_ids(self):
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._bounded_search_ids(b"1 nope 3")
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._bounded_search_ids(b"1 2 1")

    def test_header_fetch_rejects_duplicate_ids(self):
        headers = b"From: shop@example.com\r\nSubject: Votre colis expedie\r\n\r\n"
        data = [
            (b"99 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {20} RFC822.SIZE 100)", headers),
            (b"99 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {20} RFC822.SIZE 100)", headers),
        ]
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_headers(FetchIMAP(header_data=data), [b"1"])

    def test_header_fetch_rejects_missing_size_and_truncated_header(self):
        no_size = [(b"99 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {10})", b"From: a@b.test\r\n\r\n")]
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_headers(FetchIMAP(header_data=no_size), [b"1"])

        truncated = [
            (b"99 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {65536} RFC822.SIZE 100000)", b"A" * gs.MAX_HEADER_BYTES)
        ]
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_headers(FetchIMAP(header_data=truncated), [b"1"])

    def test_body_fetch_requires_expected_id_and_exact_size(self):
        body = b"From: shop@example.com\r\nSubject: Colis\r\n\r\nbody"
        valid = [(b"99 (UID 7 BODY[]<0> {%d})" % len(body), body)]
        self.assertIsInstance(gs._fetch_message_text_and_links(FetchIMAP(body_data=valid), b"7", len(body)), tuple)

        wrong_id = [(b"100 (UID 8 BODY[]<0> {%d})" % len(body), body)]
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_text_and_links(FetchIMAP(body_data=wrong_id), b"7", len(body))

        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_text_and_links(FetchIMAP(body_data=valid), b"7", len(body) + 1)

    def test_missing_or_invalid_email_date_is_not_fabricated(self):
        self.assertIsNone(gs._parse_email_date(""))
        self.assertIsNone(gs._parse_email_date("not a date"))
        self.assertIsNotNone(gs._parse_email_date("Fri, 25 Dec 2026 10:00:00 +0100"))

    def test_relative_pickup_deadline_requires_real_email_date(self):
        metadata = gs.extract_pickup_metadata("Votre colis sera disponible dans 3 jours", None)
        self.assertIsNone(metadata["pickup_deadline"])

    def test_sync_error_does_not_advance_last_sync(self):
        old_sync = "2026-12-01T10:00:00+00:00"
        store = {"password_enc": "ciphertext", "email": "user@example.test", "last_sync": old_sync}

        class FakeFernet:
            def decrypt(self, value):
                return b"password"

        class FakeIMAP:
            def __init__(self, *args, **kwargs):
                pass

            def login(self, *_):
                return "OK", []

            def select(self, *_args, **_kwargs):
                return "OK", []

            def uid(self, command, *args):
                if command == "SEARCH" and len(args) > 2 and args[2] == "X-GM-RAW":
                    raw = b" ".join(str(i).encode() for i in range(1, 2002))
                    return "OK", [raw]
                return "OK", [b""]

            def logout(self):
                return "BYE", []

        with patch.object(gs, "_load_store", return_value=store), \
             patch.object(gs, "_save_store") as save_store, \
             patch.object(gs, "_get_fernet", return_value=FakeFernet()), \
             patch.object(gs.imaplib, "IMAP4_SSL", FakeIMAP):
            with self.assertRaises(gs.GmailSyncIncompleteError):
                gs.sync_gmail(days=1)

        self.assertEqual(store["last_sync"], old_sync)
        self.assertIsNotNone(store["last_error"])
        save_store.assert_called_once()


    def test_header_fetch_accepts_complete_bounded_headers(self):
        headers = (
            b"From: shop@example.com\r\n"
            b"Subject: Votre colis\r\n"
            b"Date: Fri, 25 Dec 2026 10:00:00 +0100\r\n\r\n"
        )
        meta = b"77 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {%d} RFC822.SIZE %d)" % (len(headers), 120)
        result = gs._fetch_message_headers(FetchIMAP(header_data=[(meta, headers)]), [b"1"])
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0][0], b"1")
        self.assertEqual(result[0][1], "Votre colis")
        self.assertEqual(result[0][4], 120)

    def test_header_fetch_rejects_oversized_header_and_missing_message(self):
        oversized = b"A" * (gs.MAX_HEADER_BYTES + 1) + b"\r\n\r\n"
        meta = b"77 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {%d} RFC822.SIZE 120)" % len(oversized)
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_headers(FetchIMAP(header_data=[(meta, oversized)]), [b"1"])

        headers = b"From: shop@example.com\r\n\r\n"
        meta = b"77 (UID 1 BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {%d} RFC822.SIZE 120)" % len(headers)
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._fetch_message_headers(FetchIMAP(header_data=[(meta, headers)]), [b"1", b"2"])

    def test_search_response_byte_budget_is_enforced(self):
        with self.assertRaises(gs.GmailSyncIncompleteError):
            gs._bounded_search_ids(b"1" + (b" " * gs.MAX_SEARCH_RESPONSE_BYTES_TO_PROCESS))


    def test_late_body_fetch_failure_keeps_last_sync_unchanged(self):
        old_sync = "2026-12-01T10:00:00+00:00"
        store = {"password_enc": "ciphertext", "email": "user@example.test", "last_sync": old_sync}

        class FakeFernet:
            def decrypt(self, value):
                return b"password"

        class FakeIMAP:
            def __init__(self, *args, **kwargs):
                self.search_count = 0

            def login(self, *_):
                return "OK", []

            def select(self, *_args, **_kwargs):
                return "OK", []

            def uid(self, command, *args):
                if command == "SEARCH" and len(args) > 2 and args[2] == "X-GM-RAW":
                    self.search_count += 1
                    return ("OK", [b"7" if self.search_count == 1 else b""])
                return "OK", [b""]

            def logout(self):
                return "BYE", []

        candidate = (b"7", "Votre colis Amazon", "Amazon <suivi@amazon.fr>",
                     "Fri, 25 Dec 2026 10:00:00 +0100", 100)
        with patch.object(gs, "_load_store", return_value=store),              patch.object(gs, "_save_store") as save_store,              patch.object(gs, "_get_fernet", return_value=FakeFernet()),              patch.object(gs.imaplib, "IMAP4_SSL", FakeIMAP),              patch.object(gs, "_fetch_message_headers", return_value=[candidate]),              patch.object(gs, "_fetch_message_text_and_links", side_effect=gs.GmailSyncIncompleteError("FETCH incomplet")):
            with self.assertRaises(gs.GmailSyncIncompleteError):
                gs.sync_gmail(days=1)

        self.assertEqual(store["last_sync"], old_sync)
        self.assertEqual(store["last_error"], "FETCH incomplet")
        save_store.assert_called_once()


if __name__ == "__main__":
    unittest.main()
