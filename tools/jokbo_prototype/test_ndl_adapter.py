import json
import threading
import unittest
from http.client import HTTPConnection
from parser_engine import HTTPServer, Handler, ORIGIN
from ndl_adapter import parse_ndl_document


def line(text, box):
    x0, y0, x1, y1 = box
    return {'text': text, 'boundingBox': [[x0,y0],[x0,y1],[x1,y0],[x1,y1]],
            'confidence': .9}


class NdlAdapterTests(unittest.TestCase):
    def test_margin_label_never_propagates_to_a_different_person(self):
        doc = {'imginfo': {'img_width': 200, 'img_height': 300}, 'contents': [[
            line('二十世', [180, 10, 195, 100]), line('子甲', [120, 50, 140, 100]),
            line('二十一世', [180, 150, 195, 250]), line('子乙', [120, 150, 140, 200])]]}
        result = parse_ndl_document(doc)
        self.assertEqual([p['name_hanja'] for p in result['candidates']], ['甲','乙'])
        self.assertEqual([p['generation'] for p in result['candidates']], ['', ''])
        self.assertEqual(result['candidates'][0]['source_box'], [120,50,140,100])
        self.assertEqual(result['raw'], '二十世\n子甲\n二十一世\n子乙')
        self.assertTrue(all(not p['verified'] for p in result['candidates']))

    def test_invalid_box_is_not_turned_into_candidate(self):
        doc = {'imginfo': {'img_width': 30, 'img_height': 30},
               'contents': [[line('子甲', [1,1,40,10])]]}
        result = parse_ndl_document(doc)
        self.assertEqual(result['candidates'], [])
        self.assertEqual(result['raw'], '子甲')

    def test_invalid_input_is_rejected(self):
        for doc in ({}, {'imginfo': {'img_width': 1, 'img_height': 1}, 'contents': []}):
            with self.assertRaises(ValueError):
                parse_ndl_document(doc)

    def test_selected_region_proposes_vertical_order_without_changing_raw(self):
        doc = {'imginfo': {'img_width': 200, 'img_height': 300}, 'contents': [[
            line('乙', [20, 80, 40, 100]), line('丁', [100, 80, 120, 100]),
            line('甲', [20, 40, 40, 60]), line('丙', [100, 40, 120, 60]),
            line('界', [10, 0, 30, 50])]]}
        result = parse_ndl_document(doc, region=[0, 20, 150, 120])
        proposal = result['reading_order_proposal']
        self.assertEqual([x['text'] for x in proposal['lines']], ['丙', '丁', '甲', '乙'])
        self.assertEqual(proposal['crossing_lines'], [4])
        self.assertEqual(result['raw'], '乙\n丁\n甲\n丙\n界')
        self.assertFalse(proposal['verified'])

    def test_region_outside_image_is_rejected(self):
        doc = {'imginfo': {'img_width': 30, 'img_height': 30}, 'contents': [[]]}
        for region in ([0, 0, 31, 30], [0, 0, True, 4], [3, 0, 3, 9]):
            with self.subTest(region=region), self.assertRaises(ValueError):
                parse_ndl_document(doc, region=region)

    def test_local_endpoint_preserves_position_and_does_not_inherit_generation(self):
        doc = {'imginfo': {'img_width': 200, 'img_height': 300}, 'contents': [[
            line('二十世', [180, 10, 195, 100]), line('子甲', [120, 50, 140, 100])]]}
        server = HTTPServer(('127.0.0.1', 0), Handler)
        thread = threading.Thread(target=server.handle_request)
        thread.start()
        try:
            client = HTTPConnection('127.0.0.1', server.server_port, timeout=3)
            client.request('POST', '/parse-ndl', json.dumps({'document':doc}).encode(),
                           {'Host':'127.0.0.1:8765', 'Origin':ORIGIN})
            response = client.getresponse()
            self.assertEqual(response.status, 200)
            result = json.loads(response.read())
            self.assertEqual(result['candidates'][0]['source_box'], [120,50,140,100])
            self.assertEqual(result['candidates'][0]['generation'], '')
            client.close()
        finally:
            thread.join(timeout=4)
            server.server_close()


if __name__ == '__main__':
    unittest.main()
