"""Offline transport, UI assertion, and capture evidence regressions."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from android_field_diagnostics import DeviceUnavailableError, FieldEvidence, probe_transport


class FieldEvidenceTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.out = Path(self.temp.name)

    def trace(self):
        return [json.loads(line) for line in
                (self.out / "checkpoints.jsonl").read_text().splitlines()]

    def test_explicit_offline_transport_reports_which_screen_was_lost(self):
        evidence = FieldEvidence(self.out, sleep=lambda _: None,
                                 transport=lambda: ("unavailable", "device offline"))
        error = subprocess.TimeoutExpired(["adb", "uiautomator"], 15)

        def dump():
            raise error

        def capture(_):
            self.fail("Do not wait for a screenshot of a demonstrably lost transport")

        with self.assertRaisesRegex(DeviceUnavailableError, "plan-cad.*device offline") as caught:
            evidence.screen("plan-cad", ("CAD",), dump=dump, capture=capture)
        self.assertIs(caught.exception.__cause__, error)
        self.assertEqual(self.trace()[-1]["status"], "device-unavailable")

    def test_single_offline_observation_reconnects_and_continues_marker_check(self):
        observations = iter([("unavailable", "device offline"), ("device", "device")])
        evidence = FieldEvidence(self.out, sleep=lambda _: None,
                                 transport=lambda: next(observations))
        failures = [subprocess.TimeoutExpired(["adb", "uiautomator"], 15)]

        def dump():
            if failures:
                raise failures.pop()
            return [("CAD · мм", None)], b"<matched/>"

        captured = []
        evidence.screen("plan-cad", ("CAD",), dump=dump, capture=captured.append)
        self.assertEqual(captured, ["plan-cad"])
        self.assertEqual(self.trace()[-1]["status"], "verified")

    def test_screenshot_failure_after_ui_timeout_does_not_replace_assertion(self):
        evidence = FieldEvidence(self.out, sleep=lambda _: None,
                                 transport=lambda: ("device", "device"))
        seen = []

        def dump():
            seen.append("dump")
            return [("other", None)], b"<hierarchy/>"

        def capture(name):
            self.assertEqual(name, "finance-unconfirmed")
            raise subprocess.CalledProcessError(255, ["adb", "screencap"])

        with self.assertRaisesRegex(AssertionError, "Could not verify finance"):
            evidence.screen("finance", ("expected",), dump=dump, capture=capture)
        self.assertEqual(len(seen), 6)
        self.assertEqual((self.out / "finance-latest.xml").read_bytes(), b"<hierarchy/>")
        self.assertEqual([x["status"] for x in self.trace()][-2:],
                         ["capture-failed", "unconfirmed"])

    def test_matched_hierarchy_saved_before_screenshot_failure(self):
        evidence = FieldEvidence(self.out, sleep=lambda _: None)

        def capture(name):
            self.assertEqual((self.out / (name + ".xml")).read_bytes(), b"<matched/>")
            raise subprocess.CalledProcessError(255, ["adb", "screencap"])

        with self.assertRaises(subprocess.CalledProcessError):
            evidence.screen("room", ("CAD", "unused"),
                            dump=lambda: ([("CAD · мм", None)], b"<matched/>"),
                            capture=capture)
        self.assertEqual([x["status"] for x in self.trace()],
                         ["started", "marker-matched", "capture-failed"])

    def test_same_marker_match_and_verified_status_when_capture_succeeds(self):
        evidence = FieldEvidence(self.out, sleep=lambda _: None)
        nodes = [("CAD · мм", "[0,0][100,100]")]
        captured = []
        actual = evidence.screen("room", ("CAD", "unused"),
                                 dump=lambda: (nodes, b"<matched/>"),
                                 capture=captured.append)
        self.assertEqual(actual, nodes)
        self.assertEqual(captured, ["room"])
        self.assertEqual(self.trace()[-1]["status"], "verified")

    def test_transport_probe_does_not_treat_unknown_adb_error_as_offline(self):
        for code, stdout, stderr, expected in [
            (0, "device\n", "", "device"),
            (1, "", "error: device offline", "unavailable"),
            (1, "", "error: device 'emulator-5554' not found", "unavailable"),
            (1, "", "error: protocol fault", "unknown"),
        ]:
            with self.subTest(stderr=stderr), patch(
                "android_field_diagnostics.subprocess.run",
                return_value=subprocess.CompletedProcess([], code, stdout, stderr),
            ):
                self.assertEqual(probe_transport()[0], expected)


if __name__ == "__main__":
    unittest.main()

