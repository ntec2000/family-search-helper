import json
import threading
import unittest
from http.client import HTTPConnection
from parser_engine import HTTPServer, Handler, ORIGIN, parse_candidates, parse_review_handoff


class ParserTests(unittest.TestCase):
    def test_detached_ordinal_and_spaced_date_are_not_names(self):
        for value in ('子 四', '男 丁 酉 年 卒'):
            with self.subTest(value=value):
                self.assertEqual(parse_candidates(value), [])

    def test_spouse_details_preserved_without_mixing_birth_dates(self):
        person = parse_candidates('子格 壬辰生 配趙氏 癸巳生 父永復')[0]
        self.assertEqual(person['birth_death'], '壬辰生')
        self.assertIn('配趙氏 癸巳生 父永復', person['details'])
    def test_correction_is_a_candidate_and_preserves_original(self):
        result = parse_review_handoff('20世 子 성중\n字성중', '', '21', {'성중': '성갑'})
        self.assertEqual(result['raw'], '20世 子 성중\n字성중')
        self.assertEqual(result['candidates'][0]['name_korean'], '성중')
        self.assertEqual(result['correction_candidates'], [
            {'person_index': 0, 'field': 'name_korean', 'original': '성중',
             'suggestion': '성갑', 'needs_review': True}])
        self.assertEqual(result['next_page'], '21')
        self.assertEqual(result['status'], 'review_required')

    def test_handoff_does_not_make_people_from_notes_or_infer_relationships(self):
        result = parse_review_handoff('21世\n字君實\n配趙氏\n子格', '', '22')
        self.assertEqual(len(result['candidates']), 1)
        self.assertEqual(result['candidates'][0]['name_hanja'], '格')
        self.assertFalse(result['candidates'][0]['verified'])
        self.assertNotIn('parent', result['candidates'][0])
        self.assertEqual(json.loads(json.dumps(result, ensure_ascii=False)), result)

    def test_no_default_corrections_and_invalid_correction_rejected(self):
        self.assertEqual(parse_review_handoff('子 성중', '', '2')['correction_candidates'], [])
        for corrections in ({'': '갑'}, {'성중': ''}, {'성중': 3}, ['bad']):
            with self.subTest(corrections=corrections), self.assertRaises(ValueError):
                parse_review_handoff('子 성중', '', '2', corrections)

    def test_handoff_requires_explicit_next_page(self):
        with self.assertRaises(ValueError):
            parse_review_handoff('子格', '', '')
    def test_person_markers_and_generation(self):
        people = parse_candidates("二十一世\n子格字君平 壬辰年生\n女權龜壽\n二十二世 子承烈", "이")
        self.assertEqual([p["generation"] for p in people], ["21", "21", "22"])
        self.assertEqual(people[0]["name_hanja"], "格")
        self.assertEqual(people[0]["birth_death"], "壬辰年生")
        self.assertEqual(people[1]["name_korean"], "이씨")
        self.assertEqual(people[1]["name_hanja"], "")
        self.assertIn("權龜壽", people[1]["details"])
        self.assertTrue(all(p["verified"] is False for p in people))

    def test_unknown_name_is_not_filled_with_sample(self):
        self.assertEqual(parse_candidates("흐린 글자\n子\n女"), [])

    def test_grave_and_spouse_notes_are_not_persons(self):
        self.assertEqual(parse_candidates("子坐午向\n子孫記錄\n女配某氏"), [])
        person = parse_candidates("21世 諱 格 壬辰生 配 趙氏 丁酉卒")[0]
        self.assertEqual(person["birth_death"], "壬辰生")

    def test_given_names_and_spaced_generation(self):
        people = parse_candidates("21 世 諱 格\n男 核\n휘(諱) 昃")
        self.assertEqual([p["name_hanja"] for p in people], ["格", "核", "昃"])

    def test_separate_ordinal_does_not_become_a_person_name(self):
        people = parse_candidates("子 二 承勳\n女 三 權龜壽\n子 四 字君實", "이")
        self.assertEqual(len(people), 2)
        self.assertEqual(people[0]["name_hanja"], "承勳")
        self.assertIn("二", people[0]["details"])
        self.assertEqual(people[1]["name_hanja"], "")
        self.assertIn("三 權龜壽", people[1]["details"])

    def test_invalid_surname(self):
        with self.assertRaises(ValueError):
            parse_candidates("子格", "잘못된성씨")
        self.assertEqual(parse_candidates("女權龜壽", "이씨")[0]["name_korean"], "이씨")

    def test_ambiguous_generation_and_ordinal_are_not_assigned_as_facts(self):
        people = parse_candidates('十九世 二十世 二十一世\n子格\n子四子三 炳烈\n二十二世\n子顯五')
        self.assertEqual([p['name_hanja'] for p in people], ['格', '顯五'])
        self.assertEqual([p['generation'] for p in people], ['', '22'])

    def test_text_import_endpoint_uses_same_parser(self):
        server = HTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.handle_request)
        thread.start()
        try:
            client = HTTPConnection("127.0.0.1", server.server_port, timeout=3)
            client.request("POST", "/parse", json.dumps({"raw": "子格", "surname": "이"}).encode(),
                           {"Host": "127.0.0.1:8765", "Origin": ORIGIN})
            response = client.getresponse()
            self.assertEqual(response.status, 200)
            self.assertEqual(json.loads(response.read())["candidates"][0]["name_hanja"], "格")
            client.close()
        finally:
            thread.join(timeout=4)
            server.server_close()

    def test_text_endpoint_returns_review_handoff_when_requested(self):
        server = HTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.handle_request)
        thread.start()
        try:
            client = HTTPConnection("127.0.0.1", server.server_port, timeout=3)
            payload = {"raw": "子 성중", "next_page": "22", "corrections": {"성중": "성갑"}}
            client.request("POST", "/parse", json.dumps(payload, ensure_ascii=False).encode('utf-8'),
                           {"Host": "127.0.0.1:8765", "Origin": ORIGIN})
            response = client.getresponse()
            self.assertEqual(response.status, 200)
            result = json.loads(response.read())
            self.assertEqual(result['raw'], payload['raw'])
            self.assertEqual(result['next_page'], '22')
            self.assertEqual(result['correction_candidates'][0]['suggestion'], '성갑')
            self.assertEqual(result['candidates'][0]['name_korean'], '성중')
            client.close()
        finally:
            thread.join(timeout=4)
            server.server_close()


if __name__ == "__main__":
    unittest.main()
