from datetime import datetime, timedelta, timezone
import io
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from urllib.error import HTTPError
from unittest.mock import patch

from server.tools import import_screening, run_screening_imports


class ScreeningRequestTests(unittest.TestCase):
    def test_publish_sends_importer_user_agent_alongside_authentication(self):
        payload = b'{"source":"fcc","candidates":[]}'
        with patch.object(import_screening, "build_opener") as build_opener:
            opener = build_opener.return_value
            opener.open.return_value = io.BytesIO(b'{"accepted":0}')
            result = import_screening.download(
                "https://example.test/_screening/index.php",
                data=payload,
                headers={"X-Screening-Key": "test-token", "Content-Type": "application/json"},
            )

        request = opener.open.call_args.args[0]
        headers = {key.lower(): value for key, value in request.header_items()}
        self.assertEqual(result, '{"accepted":0}')
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.data, payload)
        self.assertEqual(headers.get("user-agent"), "BlockTheJunk-Importer/1.0")
        self.assertEqual(headers.get("x-screening-key"), "test-token")
        self.assertEqual(headers.get("content-type"), "application/json")


class RetryTests(unittest.TestCase):
    def error(self, code):
        return HTTPError("https://example.test", code, "x", {}, None)

    def test_retries_server_errors_but_never_a_rate_limit(self):
        with patch.object(import_screening.time, "sleep"):
            with patch.object(import_screening, "download", side_effect=[self.error(500), "ok"]) as get:
                self.assertEqual(import_screening.download_retrying("u"), "ok")
                self.assertEqual(get.call_count, 2)
            for code, calls in ((429, 1), (404, 1), (500, import_screening.RETRIES)):
                with patch.object(import_screening, "download", side_effect=self.error(code)) as get:
                    with self.assertRaises(HTTPError):
                        import_screening.download_retrying("u")
                    self.assertEqual(get.call_count, calls)

    def test_full_ftc_keeps_singletons_and_rejects_overflow(self):
        end = datetime(2026, 11, 30, tzinfo=timezone.utc)
        start = end - timedelta(days=30)
        row = ("8435550100", 1, "2026-11-27")
        second = ("+18435550101", 1, "2026-11-28")
        expired = ("8435550102", 1, "2026-10-10")
        with patch.object(import_screening, "FTC_MAX_NUMBERS", 2):
            candidates = import_screening.collect([row, row, second, expired], start, end, "ftc")
            self.assertEqual([(r[0], r[1]) for r in candidates], [("+18435550100", 2), ("+18435550101", 1)])
        with patch.object(import_screening, "FTC_MAX_NUMBERS", 1):
            with self.assertRaisesRegex(ValueError, "FTC snapshot exceeds"):
                import_screening.collect([row, second], start, end, "ftc")

    def test_ftc_file_rejects_incomplete_csv(self):
        with TemporaryDirectory() as directory:
            file = Path(directory) / "ftc.csv"
            file.write_text("Company_Phone_Number,Violation_Date,Created_Date\n8435550100,2026-11-27\n")
            with self.assertRaisesRegex(ValueError, "Malformed FTC CSV row"):
                list(import_screening.ftc_rows(file))
            file.write_text("Company_Phone_Number,Violation_Date,Created_Date\n8435550100,,2026-11-27\n")
            self.assertEqual(list(import_screening.ftc_rows(file)), [("8435550100", 1, "2026-11-27")])


class CompiledFeedTests(unittest.TestCase):
    def test_agencies_join_and_expire_independently(self):
        now = 1_800_000_000
        shared = "+18435550180"
        fcc_only = "+18435550181"
        ftc_only = "+18435550182"
        single = "+18435550183"
        snapshots = {
            "fcc": {"collected_at": now, "candidates": [
                {"number": shared, "reports": 1, "last_seen": now},
                {"number": fcc_only, "reports": 2, "last_seen": now},
            ]},
            "ftc": {"collected_at": now - 1, "candidates": [
                (shared, 1, now - run_screening_imports.WINDOW + 7),
                (ftc_only, 2, now - 1),
                (single, 1, now - 1),
            ]},
        }
        feed = run_screening_imports.build_feed(snapshots, now)
        self.assertEqual(feed["rows"][0], [shared, 1, 1, now + 172800, now + 7])
        self.assertEqual([row[0] for row in feed["rows"]], [shared, fcc_only, ftc_only])
        # Each source's snapshot end is published so the origin can cap its feed at
        # the earliest source's freshness window, matching the Worker fallback.
        self.assertEqual(feed["fcc_until"], now + 172800)
        self.assertEqual(feed["ftc_until"], now - 1 + 172800)
        self.assertEqual([row[0] for row in run_screening_imports.build_feed(snapshots, now + 7)["rows"]],
                         [fcc_only, ftc_only])

    def test_stale_source_is_omitted_from_the_feed_end_fields(self):
        now = 1_800_000_000
        snapshots = {
            "fcc": {"collected_at": now, "candidates": [
                {"number": "+18435550180", "reports": 2, "last_seen": now},
            ]},
            "ftc": {"collected_at": now - run_screening_imports.MAX_SNAPSHOT_AGE - 10, "candidates": [
                ("+18435550181", 2, now - 10),
            ]},
        }
        feed = run_screening_imports.build_feed(snapshots, now)
        self.assertEqual(feed.get("ftc_until"), None)
        self.assertEqual(feed.get("fcc_until"), now + 172800)
        self.assertEqual([row[0] for row in feed["rows"]], ["+18435550180"])

    def test_scheduler_keeps_last_good_source_and_requires_both_at_bootstrap(self):
        def good(source, end):
            collected = int(end.timestamp())
            if source == "fcc":
                candidates = [{"number": "+18435550180", "reports": 2, "last_seen": collected}]
            else:
                candidates = [("+18435550181", 2, collected)]
            return {"source": source, "collected_at": collected, "candidates": candidates}

        def failing(source, end):
            if source == "ftc":
                raise OSError("unavailable")
            return good(source, end)

        with TemporaryDirectory() as folder:
            state = Path(folder)
            published = []
            def publish(feed):
                published.append(feed)
                return {"accepted": len(feed["rows"])}

            with self.assertRaisesRegex(ValueError, "requires both"):
                run_screening_imports.run_sources(state, publish, failing)
            self.assertEqual(published, [])
            self.assertFalse(run_screening_imports.run_sources(state, publish, good))
            self.assertTrue(run_screening_imports.run_sources(state, publish, failing))
            self.assertEqual([len(result["rows"]) for result in published], [2, 2])
