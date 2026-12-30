from __future__ import annotations

import sys
import threading
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import security


class SecurityLockRegressionTests(unittest.TestCase):
    def test_set_api_keys_does_not_deadlock_when_fernet_is_loaded(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            done = threading.Event()
            result = {}

            def save_keys():
                try:
                    result["status"] = security.set_api_keys(
                        laposte_key="laposte-test-key",
                        track17_key="track17-test-key",
                    )
                except BaseException as exc:
                    result["error"] = exc
                finally:
                    done.set()

            with patch.object(security, "KEY_PATH", str(root / "secret.key")), \
                 patch.object(security, "API_KEYS_PATH", str(root / "api_keys.enc")), \
                 patch.dict("os.environ", {"LAPOSTE_API_KEY": "", "TRACK17_API_KEY": ""}):
                worker = threading.Thread(target=save_keys, daemon=True)
                worker.start()
                self.assertTrue(
                    done.wait(timeout=2),
                    "set_api_keys() deadlocked while _get_fernet() reacquired _sec_lock",
                )
                self.assertNotIn("error", result)
                self.assertEqual(
                    result["status"],
                    {"laposte_configured": True, "track17_configured": True},
                )
                self.assertEqual(security.get_laposte_key(), "laposte-test-key")
                self.assertEqual(security.get_track17_key(), "track17-test-key")


if __name__ == "__main__":
    unittest.main()
