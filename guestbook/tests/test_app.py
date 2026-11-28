import importlib
import os
import unittest
from unittest.mock import patch

import app as guestbook
from redis.exceptions import ConnectionError


class GuestbookTests(unittest.TestCase):
    def setUp(self):
        guestbook._memory_entries.clear()
        guestbook._memory_visits = 0
        self.client = guestbook.app.test_client()

    def test_health_and_readiness_in_memory_mode(self):
        self.assertEqual(self.client.get("/healthz").status_code, 200)
        self.assertEqual(self.client.get("/readyz").get_json(), {"status": "ready"})

    def test_submit_and_read_entry(self):
        response = self.client.post("/add", data={"name": "CI", "message": "hello"})
        self.assertEqual(response.status_code, 302)
        entries = self.client.get("/api/entries").get_json()
        self.assertEqual(entries["count"], 1)
        self.assertEqual(entries["entries"][0]["name"], "CI")
        self.assertEqual(entries["entries"][0]["message"], "hello")

    def test_readiness_recovers_when_redis_becomes_available(self):
        try:
            with patch.dict(os.environ, {"REDIS_HOST": "redis"}), patch("redis.Redis") as factory:
                factory.return_value.ping.side_effect = [ConnectionError("starting"), True]
                client = importlib.reload(guestbook).app.test_client()
                self.assertEqual(client.get("/healthz").status_code, 200)
                self.assertEqual(client.get("/readyz").status_code, 503)
                self.assertEqual(client.get("/readyz").status_code, 200)
        finally:
            importlib.reload(guestbook)
