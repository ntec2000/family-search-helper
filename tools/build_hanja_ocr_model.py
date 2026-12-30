"""앱에 넣는 한자 인식 모델(assets/ocr)을 다시 만든다.

입력: PyPI rapidocr 3.10.1 wheel 안의 PP-OCRv6_rec_small.onnx (PaddleOCR, Apache-2.0)
      Hugging Face PaddlePaddle/korean_PP-OCRv5_mobile_rec_onnx (Apache-2.0)의
      inference.onnx와 글자표가 든 inference.yml
출력: 가중치만 반정밀도로 저장하고 상위 후보 3개만 내보내는 모델 + 글자표

계산은 반드시 32비트로 한다. 16비트 계산을 지원하는 휴대폰(ARMv8.2 이후)에서는 ONNX
Runtime이 16비트 전용 커널을 고르는데, 이 모델의 MaxPool(11판)은 그 커널이 없어 모델이
아예 열리지 않는다. PC와 웹에서는 드러나지 않으므로 tools/check_ocr_models.py를 ARM에서도
돌려 확인한다.

    pip download --no-deps rapidocr==3.10.1
    python tools/build_hanja_ocr_model.py PP-OCRv6_rec_small.onnx assets/ocr
    python tools/build_hanja_ocr_model.py inference.onnx assets/ocr inference.yml
"""
import pathlib
import sys

import onnx
from onnx import TensorProto, helper, numpy_helper
from onnxconverter_common import float16
import numpy as np

TOP = 3


def compute_in_float32(model):
    """16비트 가중치는 그대로 두고, 쓰는 자리에서 32비트로 바꿔 계산하게 한다."""
    graph = model.graph
    half = TensorProto.FLOAT16
    casts, nodes, stored = [], [], []

    def widen(tensor, name):
        tensor.name = f'{name}_half'
        stored.append(tensor)
        casts.append(helper.make_node('Cast', [tensor.name], [name], to=TensorProto.FLOAT))

    for tensor in list(graph.initializer):
        if tensor.data_type == half:
            graph.initializer.remove(tensor)
            widen(tensor, tensor.name)
    for node in graph.node:
        value = next((a for a in node.attribute if a.name == 'value'), None)
        if node.op_type == 'Constant' and value is not None and value.t.data_type == half:
            widen(value.t, node.output[0])
            continue
        for attribute in node.attribute:
            if node.op_type == 'Cast' and attribute.name == 'to' and attribute.i == half:
                attribute.i = TensorProto.FLOAT
            if attribute.t.data_type == half:
                raise ValueError(f'{node.op_type}에 16비트 값이 남았습니다')
        nodes.append(node)
    nodes = casts + nodes
    del graph.node[:]
    graph.node.extend(nodes)
    graph.initializer.extend(stored)
    del graph.value_info[:]
    return model


def build(source, target, config=None):
    model = onnx.load(source)
    if config:
        import yaml
        from onnx import version_converter
        model = version_converter.convert_version(model, 11)  # 7판은 후보 수를 입력으로 못 받는다.
        text = pathlib.Path(config).read_text(encoding='utf-8')
        name = 'korean'
        characters = [str(c) for c in yaml.safe_load(text)['PostProcess']['character_dict']]
    else:
        name = 'ppocrv6'
        characters = next(p.value for p in model.metadata_props
                          if p.key == 'character').splitlines()
    model = float16.convert_float_to_float16(model, keep_io_types=True)
    model = compute_in_float32(model)
    graph = model.graph
    probabilities = graph.output[0].name
    graph.initializer.append(numpy_helper.from_array(np.array([TOP], np.int64), 'top_count'))
    graph.node.extend([
        helper.make_node('TopK', [probabilities, 'top_count'], ['scores', 'top_index'], axis=-1),
        # 웹과 기기에서 같은 형식으로 받도록 번호도 실수로 내보낸다(2^24 미만이라 정확하다).
        helper.make_node('Cast', ['top_index'], ['indices'], to=TensorProto.FLOAT),
    ])
    del graph.output[:]
    graph.output.extend([
        helper.make_tensor_value_info(output, TensorProto.FLOAT, [1, None, TOP])
        for output in ('scores', 'indices')
    ])
    del model.metadata_props[:]
    model.ir_version = max(model.ir_version, 4)  # 3은 초기값을 입력으로도 요구한다.
    onnx.checker.check_model(model)
    target = pathlib.Path(target)
    onnx.save(model, target / ('korean_top3_f32.onnx' if config else 'ppocrv6_small_top3_f32.onnx'))
    (target / f'{name}_characters.txt').write_text(
        '\n'.join(characters), encoding='utf-8')


if __name__ == '__main__':
    build(*sys.argv[1:4])
