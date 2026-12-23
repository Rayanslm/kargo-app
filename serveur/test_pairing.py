import os
import sys
import tempfile
import unittest

tmp = tempfile.TemporaryDirectory()
os.environ["KARGO_SECRET_KEY"] = os.path.join(tmp.name, "secret.key")
os.environ["KARGO_AUTH_STORE"] = os.path.join(tmp.name, "auth.enc")
os.environ["KARGO_API_KEYS_STORE"] = os.path.join(tmp.name, "api_keys.enc")
os.environ["KARGO_DEVICES_STORE"] = os.path.join(tmp.name, "devices.enc")

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import security


class TestTVPairingAndReadOnlyRole(unittest.TestCase):
    def setUp(self):
        self.admin_token = "admin-super-secret-token-123456"
        code, _ = security.configure_auth("enable", token=self.admin_token, auth_header=f"Bearer {self.admin_token}")
        self.assertEqual(code, 200)
        security._pair_sessions.clear()
        security._pair_rate_window.clear()

    def test_full_pairing_single_use_and_readonly_role(self):
        c, start = security.start_device_pairing("Apple TV Salon")
        self.assertEqual(c, 200)
        self.assertEqual(len(start["code"]), 6)
        self.assertTrue(start["code"].isdigit())
        self.assertTrue(len(start["device_secret"]) >= 32)

        # Wrong secret refused
        c, _ = security.poll_device_pairing(start["id"], "wrong-secret")
        self.assertEqual(c, 403)

        # Pending before approval
        c, poll = security.poll_device_pairing(start["id"], start["device_secret"])
        self.assertEqual(c, 200)
        self.assertEqual(poll["status"], "pending")
        self.assertNotIn("token", poll)

        # Unauthenticated approve refused
        c, _ = security.approve_device_pairing(None, code=start["code"])
        self.assertEqual(c, 403)

        # Admin approves by code
        c, app = security.approve_device_pairing(f"Bearer {self.admin_token}", code=start["code"])
        self.assertEqual(c, 200)
        self.assertTrue(app["approved"])
        dev_id = app["device"]["id"]

        # First poll returns readonly token
        c, poll = security.poll_device_pairing(start["id"], start["device_secret"])
        self.assertEqual(c, 200)
        self.assertEqual(poll["status"], "approved")
        ro_token = poll["token"]
        self.assertTrue(ro_token.startswith("kargo_ro_"))
        self.assertEqual(poll["role"], "readonly")

        # Second poll cannot retrieve token again
        c, poll2 = security.poll_device_pairing(start["id"], start["device_secret"])
        self.assertEqual(c, 200)
        self.assertEqual(poll2["status"], "expired")
        self.assertNotIn("token", poll2)

        # Role checks
        self.assertEqual(security.verify_bearer_role(f"Bearer {self.admin_token}"), "admin")
        self.assertEqual(security.verify_bearer_role(f"Bearer {ro_token}"), "readonly")

        # Readonly token CANNOT approve another pairing or revoke devices
        c, start2 = security.start_device_pairing("TV 2")
        self.assertEqual(c, 200)
        c, _ = security.approve_device_pairing(f"Bearer {ro_token}", code=start2["code"])
        self.assertEqual(c, 403)
        c, _ = security.revoke_device(dev_id, f"Bearer {ro_token}")
        self.assertEqual(c, 403)

        # Admin revokes device -> token becomes invalid
        c, rev = security.revoke_device(dev_id, f"Bearer {self.admin_token}")
        self.assertEqual(c, 200)
        self.assertTrue(rev["revoked"])
        self.assertIsNone(security.verify_bearer_role(f"Bearer {ro_token}"))

    def test_code_attempt_rate_limiting(self):
        c, start = security.start_device_pairing("Apple TV")
        self.assertEqual(c, 200)
        for _ in range(4):
            c, _ = security.approve_device_pairing(f"Bearer {self.admin_token}", pair_id=start["id"], code="000000")
            self.assertEqual(c, 400)
        # 5th failed attempt cancels session with 429
        c, _ = security.approve_device_pairing(f"Bearer {self.admin_token}", pair_id=start["id"], code="000000")
        self.assertEqual(c, 429)


if __name__ == "__main__":
    unittest.main()
