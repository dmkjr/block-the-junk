from datetime import datetime, timedelta, timezone
import io
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from urllib.error import HTTPError
from unittest.mock import patch

from server.tools import import_screening


class ScreeningRequestTests(unittest.TestCase):
    def test_publish_sends_importer_user_agent_alongside_authentication(self):
        payload = b'{"source":"fcc","candidates":[]}'
        with patch.object(import_screening, "build_opener") as build_opener:
            opener = build_opener.return_value
            opener.open.return_value = io.BytesIO(b'{"accepted":0}')
            result = import_screening.download(
                import_screening.IMPORT_URL,
                data=payload,
                headers={"Authorization": "Bearer test-token", "Content-Type": "application/json"},
            )

        request = opener.open.call_args.args[0]
        headers = {key.lower(): value for key, value in request.header_items()}
        self.assertEqual(result, '{"accepted":0}')
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.data, payload)
        self.assertEqual(headers.get("user-agent"), "BlockTheJunk-Importer/1.0")
        self.assertEqual(headers.get("authorization"), "Bearer test-token")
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
