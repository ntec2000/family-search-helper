"""Propose vertical reading order within an explicitly selected source region."""

def propose_order(lines, region, image_size):
    width, height = image_size
    if (not isinstance(region, list) or len(region) != 4 or
            any(type(n) is not int for n in region)):
        raise ValueError('영역 좌표는 정수 네 개여야 합니다.')
    x0, y0, x1, y1 = region
    if not (0 <= x0 < x1 <= width and 0 <= y0 < y1 <= height):
        raise ValueError('선택 영역이 원본 이미지 범위를 벗어났습니다.')
    selected, crossing, missing = [], [], []
    for index, line in enumerate(lines):
        box = line['box']
        if box is None:
            missing.append(index)
            continue
        left, top, right, bottom = box
        if x0 <= left and right <= x1 and y0 <= top and bottom <= y1:
            selected.append((index, line))
        elif left < x1 and x0 < right and top < y1 and y0 < bottom:
            crossing.append(index)

    # Shared horizontal intersection avoids joining columns transitively via
    # one broad or drifting box. Never join text or infer genealogy records.
    columns = []
    for index, line in sorted(selected, key=lambda item: (-(item[1]['box'][0] + item[1]['box'][2]), item[1]['box'][1], item[0])):
        left, _, right, _ = line['box']
        matching = [c for c in columns if max(left, c['left']) < min(right, c['right'])]
        if len(matching) == 1:
            column = matching[0]
            column['left'] = max(left, column['left'])
            column['right'] = min(right, column['right'])
            column['items'].append((index, line))
        else:
            columns.append({'left': left, 'right': right, 'items': [(index, line)]})
    columns.sort(key=lambda c: -(c['left'] + c['right']))
    ordered = []
    for column in columns:
        for index, line in sorted(column['items'], key=lambda item: (item[1]['box'][1], item[0])):
            ordered.append({'source_line': index, 'text': line['text'], 'box': line['box'][:]})
    return {'region': region[:], 'lines': ordered, 'crossing_lines': crossing,
            'missing_box_lines': missing, 'verified': False}
