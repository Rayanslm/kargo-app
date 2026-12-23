import json
import os
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import patch

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

import blocking
import watcher


def _iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")


class TestBlockingDetection(unittest.TestCase):
    def setUp(self) -> None:
        self.now = datetime(2026, 12, 23, 12, 0, 0, tzinfo=timezone.utc)

    def _parcel(self, *, status="in_transit", events=None, archive=False, demo=False, pin=None, relais=None):
        return {
            "numeroSuivi": "LP00648291045123",
            "nom": "Clavier mécanique",
            "transporteurId": "cainiao",
            "statut": status,
            "archive": archive,
            "estDemo": demo,
            "codeRetrait": pin,
            "noteRelais": relais,
            "lieuActuel": "Roissy CDG",
            "derniereMaj": _iso(self.now),
            "etapes": events if events is not None else [],
        }

    def test_customs_held_french_triggers_immediately(self):
        p = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=2)), "titre": "Retenu en douane à l'import", "detail": "Contrôle douanier", "lieu": "Roissy CDG"},
        ])
        res = blocking.detect_blocking(p, now=self.now)
        self.assertIsNotNone(res)
        self.assertEqual(res["reason"], "customs")
        self.assertEqual(res["episode_key"], "douane")

    def test_customs_held_english_triggers(self):
        p = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=10)), "titre": "Held in customs", "detail": "Awaiting customs inspection", "lieu": "Paris"},
        ])
        res = blocking.detect_blocking(p, now=self.now)
        self.assertIsNotNone(res)
        self.assertEqual(res["reason"], "customs")

    def test_customs_cleared_french_and_english_excluded(self):
        for title in [
            "Dédouanement import terminé",
            "Colis dédouané",
            "Libéré par la douane",
            "Customs cleared",
            "Released from customs",
            "Import customs clearance completed",
        ]:
            p = self._parcel(events=[
                {"date": _iso(self.now - timedelta(hours=4)), "titre": title, "detail": "", "lieu": "Roissy CDG"},
            ])
            self.assertIsNone(blocking.detect_blocking(p, now=self.now), f"Should not trigger for: {title}")

    def test_customs_then_normal_event_not_customs(self):
        p = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=5)), "titre": "En transit vers le centre de tri", "detail": "", "lieu": "Lyon"},
            {"date": _iso(self.now - timedelta(hours=30)), "titre": "Retenu en douane", "detail": "", "lieu": "Roissy CDG"},
        ])
        self.assertIsNone(blocking.detect_blocking(p, now=self.now))

    def test_customs_entry_date_tracks_start_of_stay(self):
        entry = self.now - timedelta(hours=50)
        p = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=5)), "titre": "Contrôle douanier en cours", "detail": "", "lieu": "Roissy CDG"},
            {"date": _iso(entry), "titre": "Retenu en douane", "detail": "", "lieu": "Roissy CDG"},
            {"date": _iso(self.now - timedelta(hours=80)), "titre": "Arrivé en France", "detail": "", "lieu": "Roissy CDG"},
        ])
        res = blocking.detect_blocking(p, now=self.now)
        self.assertIsNotNone(res)
        self.assertEqual(res["reason"], "customs")
        self.assertEqual(res["stuck_days"], 2)
        self.assertEqual(res["episode_key"], "douane")

    def test_stagnation_just_under_and_over_72h(self):
        p_under = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=71, minutes=59)), "titre": "En transit", "detail": "", "lieu": "Lyon"},
        ])
        self.assertIsNone(blocking.detect_blocking(p_under, now=self.now))

        p_over = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=72, minutes=1)), "titre": "En transit", "detail": "", "lieu": "Lyon"},
        ])
        res = blocking.detect_blocking(p_over, now=self.now)
        self.assertIsNotNone(res)
        self.assertEqual(res["reason"], "stagnation")
        self.assertEqual(res["stuck_days"], 3)

    def test_exclusions_delivered_archived_ordered_pickup_demo(self):
        old_ev = [{"date": _iso(self.now - timedelta(hours=100)), "titre": "En transit", "detail": "", "lieu": "Paris"}]
        self.assertIsNone(blocking.detect_blocking(self._parcel(status="delivered", events=old_ev), now=self.now))
        self.assertIsNone(blocking.detect_blocking(self._parcel(archive=True, events=old_ev), now=self.now))
        self.assertIsNone(blocking.detect_blocking(self._parcel(status="ordered", events=old_ev), now=self.now))
        self.assertIsNone(blocking.detect_blocking(self._parcel(pin="482910", events=old_ev), now=self.now))
        self.assertIsNone(blocking.detect_blocking(self._parcel(status="out_for_delivery", relais="Relais Pickup", events=old_ev), now=self.now))
        self.assertIsNone(blocking.detect_blocking(self._parcel(demo=True, events=old_ev), now=self.now, exclude_demo=True))
        # Demo parcel IS detected for UI when exclude_demo=False
        self.assertIsNotNone(blocking.detect_blocking(self._parcel(demo=True, events=old_ev), now=self.now, exclude_demo=False))

    def test_no_events_or_invalid_date_excluded(self):
        self.assertIsNone(blocking.detect_blocking(self._parcel(events=[]), now=self.now))
        p_invalid = self._parcel(events=[
            {"date": "0001-01-01T00:00:00Z", "titre": "En transit", "detail": "", "lieu": "Paris"},
            {"date": "not-a-date", "titre": "En transit", "detail": "", "lieu": "Paris"},
        ])
        self.assertIsNone(blocking.detect_blocking(p_invalid, now=self.now))

    def test_sync_failure_disables_stagnation(self):
        p = self._parcel(events=[
            {"date": _iso(self.now - timedelta(hours=100)), "titre": "En transit", "detail": "", "lieu": "Paris"},
        ])
        self.assertIsNone(blocking.detect_blocking(p, now=self.now, allow_stagnation=False))

    def test_notification_formatting_has_no_pin(self):
        title, body = blocking.format_blocking_notification("Clavier mécanique", {"reason": "customs", "stuck_days": 2})
        self.assertEqual(title, "Colis en douane")
        self.assertIn("Clavier mécanique", body)
        self.assertNotIn("bloqué", body.lower())
        title2, body2 = blocking.format_blocking_notification("Baskets", {"reason": "stagnation", "stuck_days": 4})
        self.assertEqual(title2, "Colis sans mouvement")
        self.assertIn("4 jours", body2)


class TestWatcherBlockingDeduplication(unittest.TestCase):
    def test_watcher_no_duplicate_and_rearm_on_new_event(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg_path = os.path.join(tmp, "cfg.json")
            state_path = os.path.join(tmp, "state.json")
            with open(cfg_path, "w", encoding="utf-8") as f:
                json.dump({
                    "enabled": True,
                    "ntfy_url": "https://ntfy.example/test",
                    "webhook_url": "",
                    "check_gmail": False,
                    "check_parcels": True,
                }, f)

            now = datetime.now(timezone.utc)
            old_ts = _iso(now - timedelta(hours=80))
            newer_ts = _iso(now - timedelta(hours=2))
            old_ts_2 = _iso(now - timedelta(hours=75))

            parcel_record = {
                "numeroSuivi": "LP123456789CN",
                "nom": "Clavier test",
                "transporteurId": "cainiao",
                "statut": "in_transit",
                "archive": False,
                "estDemo": False,
                "codeRetrait": "",
                "etapes": [],
            }

            dispatched = []

            def fake_dispatch(cfg, event, title, message, priority, tags, meta):
                dispatched.append((event, title, message))
                return True

            events_by_run = [
                # Run 1: stagnated 80h -> 1 alert
                [{"date": old_ts, "title": "En transit", "description": "", "location": "Roissy", "status": "in_transit"}],
                # Run 2: same event -> 0 alert (dedup)
                [{"date": old_ts, "title": "En transit", "description": "", "location": "Roissy", "status": "in_transit"}],
                # Run 3: new fresh event -> 0 alert, re-arms
                [{"date": newer_ts, "title": "Arrivé au centre", "description": "", "location": "Lyon", "status": "in_transit"}],
                # Run 4: new stagnated event (different ts) -> 1 alert (re-armed!)
                [{"date": old_ts_2, "title": "Arrivé au centre", "description": "", "location": "Lyon", "status": "in_transit"}],
            ]
            run_idx = {"i": 0}

            def fake_track(num, cid, force=True):
                evs = events_by_run[run_idx["i"]]
                run_idx["i"] += 1
                return {
                    "live": True,
                    "status": "in_transit",
                    "carrier": "cainiao",
                    "carrier_name": "Cainiao",
                    "current_location": evs[0]["location"],
                    "progress": 0.5,
                    "events": evs,
                }

            with patch.object(watcher, "CONFIG_PATH", cfg_path),                  patch.object(watcher, "STATE_PATH", state_path),                  patch.object(watcher, "get_sync_state", return_value={"parcels": [parcel_record]}),                  patch.object(watcher, "_dispatch_alert", side_effect=fake_dispatch),                  patch("sync_store.merge_parcels", return_value=None):
                r1 = watcher.run_watch(force=True, track_fn=fake_track)
                r2 = watcher.run_watch(force=True, track_fn=fake_track)
                r3 = watcher.run_watch(force=True, track_fn=fake_track)
                r4 = watcher.run_watch(force=True, track_fn=fake_track)

            self.assertEqual(r1["alerts_sent"], 1)
            self.assertEqual(r2["alerts_sent"], 0)
            self.assertEqual(r3["alerts_sent"], 0)
            self.assertEqual(r4["alerts_sent"], 1)
            self.assertEqual(len(dispatched), 2)
            self.assertEqual(dispatched[0][0], "stagnation_72h")
            self.assertEqual(dispatched[1][0], "stagnation_72h")

    def test_watcher_skips_episode_already_notified_by_app_and_persists_server_notification(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg_path = os.path.join(tmp, "cfg.json")
            state_path = os.path.join(tmp, "state.json")
            with open(cfg_path, "w", encoding="utf-8") as f:
                json.dump({
                    "enabled": True,
                    "ntfy_url": "https://ntfy.example/test",
                    "webhook_url": "",
                    "check_gmail": False,
                    "check_parcels": True,
                }, f)

            now = datetime.now(timezone.utc)
            ev_dt = now - timedelta(hours=80)
            ev_iso = _iso(ev_dt)
            expected_key = f"stagnation|{int(ev_dt.timestamp())}"

            parcel_already_notified = {
                "numeroSuivi": "LP999000111CN",
                "nom": "Clavier déjà notifié",
                "transporteurId": "cainiao",
                "statut": "in_transit",
                "archive": False,
                "estDemo": False,
                "codeRetrait": "",
                "episodeBlocageNotifie": expected_key,
                "etapes": [],
            }

            dispatched = []
            merged_calls = []

            def fake_dispatch(cfg, event, title, message, priority, tags, meta):
                dispatched.append(event)
                return True

            def fake_merge(parcels, tombstones):
                merged_calls.extend(parcels)

            def fake_track(num, cid, force=True):
                return {
                    "live": True,
                    "status": "in_transit",
                    "carrier": "cainiao",
                    "carrier_name": "Cainiao",
                    "current_location": "Roissy",
                    "progress": 0.5,
                    "events": [{"date": ev_iso, "title": "En transit", "description": "", "location": "Roissy", "status": "in_transit"}],
                }

            with patch.object(watcher, "CONFIG_PATH", cfg_path),                  patch.object(watcher, "STATE_PATH", state_path),                  patch.object(watcher, "get_sync_state", return_value={"parcels": [parcel_already_notified]}),                  patch.object(watcher, "_dispatch_alert", side_effect=fake_dispatch),                  patch("sync_store.merge_parcels", side_effect=fake_merge):
                r1 = watcher.run_watch(force=True, track_fn=fake_track)

            self.assertEqual(r1["alerts_sent"], 0)
            self.assertEqual(len(dispatched), 0)

            # Now test a fresh customs parcel: server notifies and persists episodeBlocageNotifie="douane"
            parcel_fresh = dict(parcel_already_notified, numeroSuivi="LP999000222CN", episodeBlocageNotifie=None)

            def fake_track_customs(num, cid, force=True):
                return {
                    "live": True,
                    "status": "in_transit",
                    "carrier": "cainiao",
                    "carrier_name": "Cainiao",
                    "current_location": "Roissy CDG",
                    "progress": 0.6,
                    "events": [{"date": _iso(now - timedelta(hours=3)), "title": "Retenu en douane", "description": "", "location": "Roissy CDG", "status": "in_transit"}],
                }

            with patch.object(watcher, "CONFIG_PATH", cfg_path),                  patch.object(watcher, "STATE_PATH", state_path),                  patch.object(watcher, "get_sync_state", return_value={"parcels": [parcel_fresh]}),                  patch.object(watcher, "_dispatch_alert", side_effect=fake_dispatch),                  patch("sync_store.merge_parcels", side_effect=fake_merge):
                r2 = watcher.run_watch(force=True, track_fn=fake_track_customs)

            self.assertEqual(r2["alerts_sent"], 1)
            self.assertTrue(any(p.get("episodeBlocageNotifie") == "douane" for p in merged_calls))


if __name__ == "__main__":
    unittest.main()
