"""Offline service contract tests, including real loopback HTTP and a local test double."""
import http.client
import json
import os
import threading
import unittest
from unittest.mock import patch

import bridge
import examples


class BridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dictionary = bridge.Dictionary()

    def test_anchor_and_privacy(self):
        req = {"mode":"sense", "term":"bank", "sentence":"🌲 bank or bank?", "start":11}
        messages, options = bridge.prompt(req, self.dictionary)
        self.assertEqual(["bank.shore", "bank.finance"], [key for key, _ in options])
        self.assertEqual(json.loads(messages[1]["content"])["sentence"], "🌲 bank or 【bank】?")
        for mistake in ({"start":1},{"term":"other"},{"start":-1},{"sentence":"a"*501},{"fullText":"private"},
                        {"start":True},{"mode":"save"}):
            with self.assertRaises(ValueError):
                bridge.prompt({**req, **mistake}, self.dictionary)
        self.assertEqual(bridge.prompt(examples.request(8), self.dictionary)[1], [])

    def test_word_and_phrase_lookup(self):
        for name, expected in [("lantern","dict.1.lantern.lantern.0"), ("took off","form.took off.take-off.flight"),
                               ("was","dict.1.was.be.0"), ("does","dict.1.does.do.0")]:
            self.assertEqual(self.dictionary.choices(name)[0][0],expected)
        self.assertFalse(self.dictionary.choices("qzxvplorn"))

    def test_uncertain_and_malformed(self):
        choices = self.dictionary.choices("bank")
        value = {"choice":-1,"reason":"语境不足","gloss":"错误","translation":"错误"}
        reply = bridge.validate(json.dumps(value), "sense", choices)
        self.assertEqual(reply, {"status":"uncertain","reason":"语境不足"})
        for invalid in [-2, 3, True, None, "1"]:
            with self.assertRaises(ValueError):
                bridge.validate(json.dumps({**value, "choice":invalid}),"sense",choices)
        with self.assertRaises(ValueError):
            bridge.validate('{"translation":"English only"}',"translate",[])
        self.assertNotIn("choice",bridge.validate(json.dumps({**value, "choice":0}),"sense",choices))

    def test_http_and_offline_fallback(self):
        class Fixed:
            name = "test"
            def __call__(self, messages):
                return '{"choice":1,"gloss":"河岸","reason":"有河流","translation":"苍鹭在河边。"}'
        service = bridge.Bridge(Fixed())
        with bridge.server(service,0) as httpd:
            worker = threading.Thread(target=httpd.serve_forever,daemon=True)
            worker.start()
            try:
                def send(body, **headers):
                    conn = http.client.HTTPConnection("127.0.0.1",httpd.server_port,timeout=3)
                    return bridge.post(conn,bridge.ENDPOINT,body,headers)
                data = examples.request(1)
                self.assertEqual(send(data)["choice"],"bank.shore")
                with self.assertRaisesRegex(RuntimeError,"403"):
                    send(data,Origin="https://unrelated.example")
                with self.assertRaisesRegex(RuntimeError,"422"):
                    send({**data,"fullText":"unrequested"})
                with patch.object(Fixed,'__call__',side_effect=TimeoutError):
                    with self.assertRaisesRegex(RuntimeError,"503"):
                        send(data)
            finally:
                httpd.shutdown()
                worker.join()

    def test_paid_adapter_blocked_before_transport(self):
        from online_session import Limit
        cap = Limit(1)
        cap.reserve([])
        with self.assertRaises(RuntimeError):
            cap.reserve([])
        with self.assertRaises(ValueError):
            Limit(11)
        def reject(_):
            raise ValueError("budget")
        with patch.dict(os.environ,{"DEEPSEEK_API_KEY":"unit-test-only"}), patch.object(bridge, "post") as transport:
            adapter = bridge.DeepSeek(reject, None)
            with self.assertRaisesRegex(ValueError,"budget"):
                adapter([])
            with self.assertRaises(ValueError):
                adapter(["x"*3000])
            transport.assert_not_called()


if __name__ == "__main__":
    unittest.main()
