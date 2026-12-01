from datetime import datetime, timezone
import io
import json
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

    def test_ftc_paging_stops_at_the_cap_and_on_a_repeated_page(self):
        def page(start):
            return json.dumps({"data": [{"id": str(n), "attributes": {"company-phone-number": "8435550100",
                                         "created-date": "2026-11-27 10:00:00"}} for n in range(start, start + 50)]})
        end = datetime(2026, 11, 30, tzinfo=timezone.utc)
        with patch.object(import_screening.time, "sleep"):
            with patch.object(import_screening, "download", side_effect=[page(0), page(50), page(100)]) as get:
                self.assertEqual(len(list(import_screening.ftc_api_rows(end, end, "k", 2))), 100)
                self.assertEqual(get.call_count, 2)
            with patch.object(import_screening, "download", return_value=page(0)):
                with self.assertRaises(ValueError):
                    list(import_screening.ftc_api_rows(end, end, "k", 5))

    def test_a_rate_limit_keeps_pages_already_read_but_not_a_tiny_sample(self):
        end = datetime(2026, 11, 30, tzinfo=timezone.utc)

        def pages(good):
            full = [json.dumps({"data": [{"id": f"{n}-{i}", "attributes": {"company-phone-number": "8435550100"}}
                                         for i in range(50)]}) for n in range(good)]
            return full + [self.error(429)]

        with patch.object(import_screening.time, "sleep"):
            with patch.object(import_screening, "download", side_effect=pages(import_screening.FTC_MIN_PAGES)) as get:
                rows = list(import_screening.ftc_api_rows(end, end, "k"))
                self.assertEqual(len(rows), 50 * import_screening.FTC_MIN_PAGES)
                self.assertEqual(get.call_count, import_screening.FTC_MIN_PAGES + 1)
            with patch.object(import_screening, "download", side_effect=pages(import_screening.FTC_MIN_PAGES - 1)):
                with self.assertRaises(HTTPError):
                    list(import_screening.ftc_api_rows(end, end, "k"))
