"""Prepare source-linked OCR review candidates without inventing certainty.

Coordinates are supplied by the caller in the coordinate space of source_id.
Agreement does not imply correctness; scores are not calibrated probabilities.
"""


def build_review_queue(records):
    if not isinstance(records, list):
        raise ValueError('records must be a list')
    output = []
    for record in records:
        if not isinstance(record, dict):
            raise ValueError('record must be an object')
        source = record.get('source_id')
        box = record.get('box')
        readings = record.get('readings')
        if not isinstance(source, str) or not source.strip():
            raise ValueError('source_id is required')
        if (not isinstance(box, list) or len(box) != 4 or
                any(type(v) is not int or v < 0 for v in box) or
                box[2] <= box[0] or box[3] <= box[1]):
            raise ValueError('box must be [left, top, right, bottom]')
        if not isinstance(readings, list):
            raise ValueError('readings must be a list')
        engines, alternatives = set(), []
        readable = 0
        for reading in readings:
            if not isinstance(reading, dict):
                raise ValueError('reading must be an object')
            engine, text = reading.get('engine'), reading.get('text')
            if (not isinstance(engine, str) or not engine.strip() or engine in engines or
                    not isinstance(text, str)):
                raise ValueError('each reading needs a unique engine and text')
            engines.add(engine)
            if text.strip():
                readable += 1
                if text not in alternatives:
                    alternatives.append(text)
        reason = ('no_reading' if not alternatives else
                  'engine_disagreement' if len(alternatives) > 1 else
                  'single_reading' if readable < 2 else 'agreement_unverified')
        output.append({'source_id': source, 'box': list(box),
                       'readings': [dict(r) for r in readings],
                       'alternatives': alternatives, 'reason': reason,
                       'needs_review': True})
    priority = {'no_reading': 0, 'engine_disagreement': 1,
                'single_reading': 2, 'agreement_unverified': 3}
    return sorted(output, key=lambda item: priority[item['reason']])
