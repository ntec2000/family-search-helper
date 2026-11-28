"""Read locally generated NDL OCR JSON without inferring cross-line kinship."""


def parse_ndl_document(document, surname='', region=None):
    try:
        from .parser_engine import parse_candidates
    except ImportError:
        from parser_engine import parse_candidates
    if not isinstance(document, dict):
        raise ValueError('NDL output must be an object')
    info, contents = document.get('imginfo'), document.get('contents')
    if not isinstance(info, dict) or not isinstance(contents, list) or len(contents) != 1 or not isinstance(contents[0], list):
        raise ValueError('NDL output must contain one page')
    width, height = info.get('img_width'), info.get('img_height')
    if type(width) is not int or type(height) is not int or width < 1 or height < 1:
        raise ValueError('NDL image dimensions are required')
    lines, candidates = [], []
    for index, entry in enumerate(contents[0]):
        if not isinstance(entry, dict) or not isinstance(entry.get('text'), str):
            raise ValueError('NDL line text must be a string')
        text = entry['text']
        points = entry.get('boundingBox')
        box = None
        if (isinstance(points, list) and len(points) == 4 and
                all(isinstance(p, list) and len(p) == 2 and
                    all(type(v) is int for v in p) for p in points)):
            xs, ys = zip(*points)
            x0, y0, x1, y1 = min(xs), min(ys), max(xs), max(ys)
            if 0 <= x0 < x1 <= width and 0 <= y0 < y1 <= height:
                box = [x0, y0, x1, y1]
        lines.append({'text': text, 'box': box})
        if box is not None:
            # Parse each OCR line independently: page-wide ordering does not
            # establish which margin generation label belongs to a person.
            for person in parse_candidates(text, surname):
                person.update(source_line=index, source_box=box[:], source_text=text)
                candidates.append(person)
    result = {'raw': '\n'.join(line['text'] for line in lines), 'lines': lines,
            'candidates': candidates, 'image_size': [width, height],
            'coordinate_space': 'exif_transposed_source', 'engine': 'ndl_kotenocr_lite'}
    if region is not None:
        try:
            from .reading_order import propose_order
        except ImportError:
            from reading_order import propose_order
        result['reading_order_proposal'] = propose_order(lines, region, [width, height])
    return result
