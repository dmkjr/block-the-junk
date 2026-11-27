import io
import unittest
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
