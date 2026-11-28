import json
import threading
import unittest
from http.client import HTTPConnection
from parser_engine import HTTPServer, Handler, ORIGIN
from review_queue import build_review_queue


class ReviewQueueTests(unittest.TestCase):
    def test_disagreement_and_missing_are_not_silently_resolved(self):
        records = [{'source_id': 'p1', 'box': [1, 2, 10, 12],
                    'readings': [{'engine': 'a', 'text': '甲'}, {'engine': 'b', 'text': '乙'}]},
                   {'source_id': 'p1', 'box': [15, 2, 24, 12], 'readings': []}]
        queue = build_review_queue(records)
        self.assertEqual(len(queue), 2)
        self.assertEqual([item['reason'] for item in queue], ['no_reading', 'engine_disagreement'])
        self.assertEqual(queue[1]['alternatives'], ['甲', '乙'])
        self.assertTrue(all(item['needs_review'] for item in queue))
        self.assertEqual(records[0]['readings'][0]['text'], '甲')

    def test_agreement_is_not_proof_of_accuracy(self):
        records = [{'source_id': 'p1', 'box': [1, 2, 10, 12],
                    'readings': [{'engine': 'a', 'text': '甲'}, {'engine': 'b', 'text': '甲'}]}]
        item = build_review_queue(records)[0]
        self.assertEqual(item['reason'], 'agreement_unverified')
        self.assertTrue(item['needs_review'])

    def test_single_reading_and_unverified_scores_require_review(self):
        item = build_review_queue([{'source_id': 'p2', 'box': [0, 0, 4, 5],
            'readings': [{'engine': 'a', 'text': '甲', 'confidence': .99}]}])[0]
        self.assertEqual(item['reason'], 'single_reading')
        self.assertTrue(item['needs_review'])

    def test_empty_second_reading_is_not_engine_agreement(self):
        item = build_review_queue([{'source_id': 'p', 'box': [0, 0, 4, 5],
            'readings': [{'engine': 'a', 'text': '甲'}, {'engine': 'b', 'text': ''}]}])[0]
        self.assertEqual(item['reason'], 'single_reading')

    def test_reject_invalid_geometry_and_duplicate_engine(self):
        for record in [
            {'source_id': 'p', 'box': [0, 0, 0, 1], 'readings': []},
            {'source_id': '', 'box': [0, 0, 1, 1], 'readings': []},
            {'source_id': 'p', 'box': [0, 0, 1, 1], 'readings': [
                {'engine': 'a', 'text': '甲'}, {'engine': 'a', 'text': '乙'}]},
        ]:
            with self.subTest(record=record), self.assertRaises(ValueError):
                build_review_queue([record])

    def test_local_server_returns_source_linked_review_queue(self):
        server = HTTPServer(('127.0.0.1', 0), Handler)
        thread = threading.Thread(target=server.handle_request)
        thread.start()
        try:
            client = HTTPConnection('127.0.0.1', server.server_port, timeout=3)
            data = {'records': [{'source_id': 'p1', 'box': [1, 2, 10, 12],
                                 'readings': [{'engine': 'a', 'text': '甲'}]}]}
            client.request('POST', '/review-queue', json.dumps(data).encode(),
                           {'Host': '127.0.0.1:8765', 'Origin': ORIGIN})
            response = client.getresponse()
            self.assertEqual(response.status, 200)
            queue = json.loads(response.read())['queue']
            self.assertEqual(queue[0]['source_id'], 'p1')
            self.assertTrue(queue[0]['needs_review'])
            client.close()
        finally:
            thread.join(timeout=4)
            server.server_close()

    def test_server_rejects_invalid_record_and_other_origin(self):
        for origin, payload, expected in [
            (ORIGIN, {'records': [{'source_id': 'p', 'box': [0, 0, 0, 1], 'readings': []}]}, 400),
            ('http://example.com', {'records': []}, 403),
        ]:
            with self.subTest(origin=origin):
                server = HTTPServer(('127.0.0.1', 0), Handler)
                thread = threading.Thread(target=server.handle_request)
                thread.start()
                try:
                    client = HTTPConnection('127.0.0.1', server.server_port, timeout=3)
                    client.request('POST', '/review-queue', json.dumps(payload).encode(),
                                   {'Host': '127.0.0.1:8765', 'Origin': origin})
                    response = client.getresponse()
                    self.assertEqual(response.status, expected)
                    response.read()
                    client.close()
                finally:
                    thread.join(timeout=4)
                    server.server_close()


if __name__ == '__main__':
    unittest.main()
