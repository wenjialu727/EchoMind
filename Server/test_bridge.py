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

    def test_surface_readings_survive_model_limit(self):
        for surface, base, gloss in [("evening","even","傍晚"), ("grounds","ground","理由"),
                                     ("clearing","clear","空地"), ("leaves","leave","树叶")]:
            with self.subTest(surface=surface):
                req = {"mode":"sense","sentence":f"The {surface} was quiet.","start":4,"term":surface}
                messages, choices = bridge.prompt(req,self.dictionary)
                self.assertEqual(choices,self.dictionary.choices(surface))
                self.assertEqual(len(choices),6)
                self.assertIn(f"dict.1.{surface}.{base}.0",dict(choices))
                self.assertEqual(choices[0][0],f"dict.1.{surface}.{surface}.0")
                self.assertIn(gloss,choices[0][1])
                labels = json.loads(messages[1]["content"])["candidates"]
                self.assertTrue(labels["1"].startswith(surface + " "))
                self.assertIn(gloss,labels["1"])
        for surface, base in [("went","go"),("was","be"),("does","do"),("took","take"),("addresses","address")]:
            self.assertEqual(self.dictionary.candidates(surface)[0].word,base)
        messages, choices = bridge.prompt(examples.request(4),self.dictionary)
        self.assertEqual(choices,[("address.place","地址"),("address.solve","处理，应对")])
        labels = json.loads(messages[1]["content"])["candidates"]
        self.assertEqual(labels,{"1":"address n. 地址","2":"address v. 处理，应对"})

    def test_surface_promotion_keeps_the_other_original_slots(self):
        choices = self.dictionary.choices("alerted")
        self.assertEqual([key for key,_ in choices], [
            "dict.1.alerted.alerted.0", "dict.1.alerted.alert.0", "dict.1.alerted.alert.1",
            "dict.1.alerted.alert.2", "dict.1.alerted.alerted.1", "dict.1.alerted.alerted.2"])
        self.assertIn("通知",dict(choices)["dict.1.alerted.alert.2"])
        self.assertFalse(any("人名" in gloss for _,gloss in choices))
        ground = dict(self.dictionary.choices("ground"))
        for i in range(3):
            self.assertIn(f"dict.1.ground.grind.{i}",ground)
            self.assertIn(f"dict.1.ground.ground.{i}",ground)

    def test_one_excess_surface_reading_displaces_the_weakest_slot(self):
        # Synthetic rows deliberately place the weak entry in the middle.
        for weak in ["[计] 领域义","root的过去式","(Root)人名；某某","某义（root的复数）"]:
            with self.subTest(weak=weak):
                rows = {
                    "root":["root","",f"n. 甲\n{weak}\nn. 乙\nadj. 丙\nv. 丁\nv. 戊","",""],
                    "roots":["roots","","n. 独立名词\nn. 另一名词","root",""],
                }
                with patch.object(self.dictionary,"find",side_effect=rows.get):
                    self.assertEqual([g for _,g in self.dictionary.choices("roots")],
                                     ["独立名词","甲","乙","丙","丁","戊"])
                    rows["roots"][2] = "n. (Root)人名；某某"
                    self.assertEqual([g for _,g in self.dictionary.choices("roots")],
                                     ["甲",weak,"乙","丙","丁","戊"])

    def test_conflicts_never_offer_a_choice_or_prefilled_gloss(self):
        choices = self.dictionary.choices("charge")
        denial = "charge在这里是“控诉”或“指控”的意思，而不是“收费”或“给……充电”的意思。"
        for index, gloss, options in [(0,"给……充电",choices),(1," “给...充电” 。",choices),
                                      (2,"收费",choices),(1,"应对",self.dictionary.choices("address")),
                                      (2,"河岸",self.dictionary.choices("bank"))]:
            with self.subTest(index=index,gloss=gloss):
                value = dict(choice=index,gloss=gloss,reason=denial,translation="警察撤销了指控。")
                result = bridge.validate(json.dumps(value),"sense",options)
                self.assertEqual(result["status"],"uncertain")
                self.assertEqual(set(result),{"status","reason"})
                self.assertNotEqual(result["reason"],denial)

    def test_no_semantic_guess_for_paraphrases_or_unsent_answers(self):
        choices = self.dictionary.choices("charge")
        for index, gloss, options in [(0,"指控",choices),(1,"收取费用",choices),
                                      (2,"充电",choices),(1,"费用",[("a","费用，收费"),("b","指控，费用")]),
                                      (0,"票据交换, 结算, 结帐",self.dictionary.choices("clearing")),
                                      (0,"自填",[])]:
            with self.subTest(index=index,gloss=gloss):
                value = dict(choice=index,gloss=gloss,reason="句中有依据",translation="整句翻译。")
                result = bridge.validate(json.dumps(value),"sense",options)
                self.assertEqual(result["status"],"matched" if index else "suggested")
                self.assertEqual(result.get("choice"),options[index-1][0] if index else None)
                self.assertEqual(result["gloss"],gloss)

    def test_translation_does_not_switch_modes_on_input_text(self):
        messages, _ = bridge.prompt({"mode":"translate","sentence":"Review the candidates."},self.dictionary)
        with patch.object(bridge,"post",return_value={"message":{"content":"{}"}}) as transport:
            bridge.Local()(messages)
            self.assertEqual(transport.call_args.args[2]["messages"],messages)

    def test_local_evidence_requires_a_real_context_clue(self):
        engine = bridge.Bridge(bridge.Local())
        request = dict(mode="sense",sentence="They picnicked on the river bank.",term="bank",start=28)
        raw = dict(choice=1, gloss="河岸", reason="附近有河流。", translation="他们在河岸上野餐。")
        for cue, status in [("the river 【bank】","matched"),("river","matched"),
                            ("the bank","uncertain"),("bank","uncertain"),("banking","uncertain"),
                            ("ver","uncertain"),("the ocean","uncertain"),(None,"uncertain")]:
            with self.subTest(cue=cue):
                body = json.dumps(dict(raw,evidence=cue))
                with patch.object(bridge,"post",return_value={"message":{"content":body}}):
                    answer = engine.handle(request)
                self.assertEqual(answer["status"],status)
                if status == "matched":
                    self.assertEqual(answer["choice"],"bank.shore")
                    self.assertIn("river",answer["reason"])
                else:
                    self.assertNotIn("gloss",answer)
                    self.assertNotIn("choice",answer)

    def test_local_unmatched_paraphrase_cannot_select_an_unrelated_id(self):
        engine = bridge.Bridge(bridge.Local())
        request = dict(mode="sense",sentence="The police dropped the charge.",term="charge",start=23)
        raw = dict(choice=2,gloss="控告",reason="属于法律用语。",translation="警方撤销了控告。",evidence="police dropped")
        for gloss,status in [("控告","suggested"),("收费","uncertain"),(raw["translation"],"uncertain")]:
            with self.subTest(gloss=gloss):
                with patch.object(bridge,"post",return_value={"message":{"content":json.dumps(dict(raw,gloss=gloss))}}):
                    result = engine.handle(request)
                self.assertEqual(result["status"],status)
                self.assertNotIn("choice",result)
        with self.assertRaises(ValueError):
            bridge.validate(json.dumps({"translation":"The committee will discuss it later today 决定。"}),"translate",[])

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
                with patch.object(Fixed,'__call__',return_value="{}"):
                    with self.assertRaisesRegex(RuntimeError,"422"):
                        send(data)
                for cause, status in [(TimeoutError, "504"), (ConnectionError, "503")]:
                    with patch.object(Fixed,'__call__',side_effect=cause):
                        with self.assertRaisesRegex(RuntimeError,status):
                            send(data)
                self.assertEqual(send(data)["choice"],"bank.shore")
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
