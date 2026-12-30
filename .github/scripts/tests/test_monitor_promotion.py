import io
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

import httplib2
from googleapiclient.errors import HttpError

from release_registry import cli, google_play


class FakeClock:
    def __init__(self):
        self.now = 0.0

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


def http_error(status, message):
    content = f'{{"error": {{"message": "{message}"}}}}'.encode()
    return HttpError(httplib2.Response({"status": status}), content)


QUOTA_ERROR = http_error(403, "Listing releases quota exceeded.")


class MonitorPromotionTest(unittest.TestCase):
    def monitor(self, *states, **kwargs):
        """Run the monitor against a state sequence; the last one repeats."""
        remaining = list(states)

        def next_state(*_):
            lifecycle = remaining.pop(0) if len(remaining) > 1 else remaining[0]
            if isinstance(lifecycle, HttpError):
                raise lifecycle
            return {"release_name": "Build 51", "lifecycle_state": lifecycle}

        clock = FakeClock()
        options = {"timeout_seconds": 3600, "poll_interval_seconds": 60}
        options.update(kwargs)
        with (
            mock.patch.object(google_play, "get_release_state", next_state),
            mock.patch.object(google_play, "time", clock),
            redirect_stderr(io.StringIO()) as log,
        ):
            result = google_play.monitor_promotion(
                None, "com.dev.vote", "alpha", 51, **options
            )
        return result, clock.now, log.getvalue()

    def test_waits_through_initial_not_sent_for_review(self):
        result, _, log = self.monitor(
            google_play.NOT_SENT_FOR_REVIEW,
            google_play.IN_REVIEW,
            google_play.PUBLISHED,
        )
        self.assertEqual(result["result"], "published")
        self.assertIn(google_play.NOT_SENT_FOR_REVIEW, log)
        self.assertEqual(len(log.splitlines()), 4)

    def test_persistent_not_sent_for_review_needs_manual_action(self):
        result, elapsed, _ = self.monitor(google_play.NOT_SENT_FOR_REVIEW)
        self.assertEqual(result["result"], "manual_action_required")
        self.assertEqual(elapsed, 600)

    def test_draft_needs_manual_action_immediately(self):
        result, elapsed, _ = self.monitor(google_play.DRAFT)
        self.assertEqual(result["result"], "manual_action_required")
        self.assertEqual(elapsed, 0)

    def test_rejection(self):
        result, _, _ = self.monitor(
            google_play.IN_REVIEW, google_play.NOT_APPROVED
        )
        self.assertEqual(result["result"], "rejected")

    def test_timeout_while_in_review(self):
        result, elapsed, _ = self.monitor(google_play.IN_REVIEW)
        self.assertEqual(result["result"], "timeout")
        self.assertEqual(elapsed, 3600)

    def test_confirmation_does_not_wait_for_the_poll_interval(self):
        result, elapsed, _ = self.monitor(
            google_play.PUBLISHED, poll_interval_seconds=600
        )
        self.assertEqual(result["result"], "published")
        self.assertEqual(elapsed, 60)

    def test_retries_after_quota_errors(self):
        result, elapsed, log = self.monitor(
            QUOTA_ERROR,
            http_error(429, "Too many requests"),
            google_play.PUBLISHED,
        )
        self.assertEqual(result["result"], "published")
        self.assertEqual(elapsed, 180)
        self.assertIn("quota exceeded, will retry", log)

    def test_quota_error_during_confirmation_waits_before_retrying(self):
        result, elapsed, _ = self.monitor(
            google_play.PUBLISHED, QUOTA_ERROR, google_play.PUBLISHED
        )
        self.assertEqual(result["result"], "published")
        self.assertEqual(elapsed, 180)

    def test_times_out_if_the_quota_stays_exhausted(self):
        result, elapsed, _ = self.monitor(QUOTA_ERROR)
        self.assertEqual(result["result"], "timeout")
        self.assertEqual(result["lifecycle_state"], "UNKNOWN")
        self.assertEqual(elapsed, 3600)

    def test_other_errors_are_not_retried(self):
        with self.assertRaises(HttpError):
            self.monitor(http_error(403, "The caller does not have permission"))


class MonitorExitCodeTest(unittest.TestCase):
    def run_cli(self, outcome):
        argv = [
            "cli", "monitor-promotion", "--track", "alpha",
            "--version-code", "51",
        ]
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(google_play, "create_service"),
            mock.patch.object(
                google_play,
                "monitor_promotion",
                return_value={"result": outcome},
            ),
            redirect_stdout(io.StringIO()),
        ):
            cli.main()

    def test_published_succeeds(self):
        self.run_cli("published")

    def test_every_other_result_fails(self):
        for outcome in ("rejected", "manual_action_required", "timeout"):
            with self.subTest(outcome), self.assertRaises(SystemExit) as raised:
                self.run_cli(outcome)
            self.assertEqual(raised.exception.code, 1)


if __name__ == "__main__":
    unittest.main()
