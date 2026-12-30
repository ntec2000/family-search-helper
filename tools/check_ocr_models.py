"""앱에 든 인식 모델이 이 컴퓨터의 프로세서에서 열리고 제대로 계산하는지 확인한다.

휴대폰과 같은 ARM64에서 돌려야 뜻이 있다. 사진이나 족보 자료는 쓰지 않는다.

    pip install onnxruntime==1.28.0 numpy
    python tools/check_ocr_models.py
"""
import pathlib
import platform
import sys

import numpy as np
import onnxruntime as ort

ASSETS = pathlib.Path(__file__).resolve().parent.parent / 'assets' / 'ocr'


def outputs(path, x, **options):
    settings = ort.SessionOptions()
    for key, value in options.items():
        setattr(settings, key, value)
    session = ort.InferenceSession(str(path), settings, providers=['CPUExecutionProvider'])
    return session.run(['scores', 'indices'], {session.get_inputs()[0].name: x})


def main():
    print(platform.machine(), ort.__version__)
    x = np.random.default_rng(7).uniform(-1, 1, (1, 3, 48, 320)).astype(np.float32)
    x[:, :, 8:40, 40:44] = -1
    failed = False
    for path in sorted(ASSETS.glob('*.onnx')):
        try:
            scores, indices = outputs(path, x)
            plain, plain_indices = outputs(path, x,
                graph_optimization_level=ort.GraphOptimizationLevel.ORT_DISABLE_ALL)
            assert np.isfinite(scores).all(), '숫자가 아닌 값'
            assert np.allclose(scores, plain, atol=1e-3), '최적화 전후 값이 다름'
            assert (indices[..., 0] == plain_indices[..., 0]).mean() > .95, '판독이 다름'
            print('ok', path.name)
        except Exception as error:
            failed = True
            print('FAIL', path.name, str(error)[:400])
    return failed


if __name__ == '__main__':
    sys.exit(main())
