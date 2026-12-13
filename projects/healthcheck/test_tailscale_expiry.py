#!/usr/bin/env python3
"""Tests check_tailscale_expiry.py on made-up statuses; nothing real is read.
  projects/healthcheck/test_tailscale_expiry.py
"""
import json
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

CHECK = Path(__file__).with_name("check_tailscale_expiry.py")


def run(days=None, state="Running", os_name="linux", **extra):
    node = {"HostName": "ha", "OS": os_name, **extra}
    if days is not None:
        node["KeyExpiry"] = (datetime.now(timezone.utc) + timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")
    status = {"BackendState": state, "Self": {"HostName": "xero", "OS": "linux"}, "Peer": {"k": node}}
    with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
        json.dump(status, f)
        f.flush()
        return subprocess.run([sys.executable, CHECK, f.name], capture_output=True, text=True, check=True).stdout


class Expiry(unittest.TestCase):
    def test_quiet(self):
        self.assertEqual(run(days=15), "")
        self.assertEqual(run(), "")  # key expiry switched off
        self.assertEqual(run(days=1, os_name="iOS"), "")

    def test_three_headlines(self):
        heads = [run(days=d).splitlines()[0] for d in (13, 2, -1)]
        self.assertIn("for ha expires soon", heads[0])
        self.assertIn("for ha expires very soon", heads[1])
        self.assertIn("for ha EXPIRED", heads[2])

    def test_day_count_is_only_in_the_detail(self):
        head, detail = run(days=10.2).splitlines()[:2]
        self.assertNotIn("days left", head)
        self.assertEqual(detail, "  10 days left")

    def test_xero_logged_out(self):
        self.assertTrue(run(state="NeedsLogin").startswith("🔑 xero logged out of Tailscale\n"))

    def test_starting_is_not_an_alert(self):
        self.assertEqual(run(state="Starting", days=100), "")


if __name__ == "__main__":
    unittest.main()
