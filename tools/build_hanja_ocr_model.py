"""앱에 넣는 한자 인식 모델(assets/ocr)을 다시 만든다.

입력: PyPI rapidocr 3.10.1 wheel 안의 PP-OCRv6_rec_small.onnx (PaddleOCR, Apache-2.0)
출력: 반정밀도로 줄이고 상위 후보 3개만 내보내는 모델 + 글자표

    pip download --no-deps rapidocr==3.10.1
    python tools/build_hanja_ocr_model.py PP-OCRv6_rec_small.onnx assets/ocr
"""
import pathlib
import sys

import onnx
from onnx import TensorProto, helper, numpy_helper
from onnxconverter_common import float16
import numpy as np

TOP = 3


def build(source, target):
    model = onnx.load(source)
    characters = next(p.value for p in model.metadata_props if p.key == 'character')
    model = float16.convert_float_to_float16(model, keep_io_types=True)
    graph = model.graph
    del graph.value_info[:]  # 변환 전 형식이 남아 출력 형식과 어긋난다.
    probabilities = graph.output[0].name
    graph.initializer.append(numpy_helper.from_array(np.array([TOP], np.int64), 'top_count'))
    graph.node.extend([
        helper.make_node('TopK', [probabilities, 'top_count'], ['scores', 'top_index'], axis=-1),
        # 웹과 기기에서 같은 형식으로 받도록 번호도 실수로 내보낸다(2^24 미만이라 정확하다).
        helper.make_node('Cast', ['top_index'], ['indices'], to=TensorProto.FLOAT),
    ])
    del graph.output[:]
    graph.output.extend([
        helper.make_tensor_value_info(name, TensorProto.FLOAT, [1, None, TOP])
        for name in ('scores', 'indices')
    ])
    del model.metadata_props[:]
    onnx.checker.check_model(model)
    target = pathlib.Path(target)
    onnx.save(model, target / 'ppocrv6_small_top3.onnx')
    (target / 'ppocrv6_characters.txt').write_text(
        '\n'.join(characters.splitlines()), encoding='utf-8')


if __name__ == '__main__':
    build(sys.argv[1], sys.argv[2])
