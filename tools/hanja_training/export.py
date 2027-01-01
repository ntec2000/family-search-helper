"""원래 가중치와 더 가르친 가중치를 섞어 ONNX로 내보낸다.

    python export.py 모델폴더 가르친파일.pt 섞는비율 나올파일.onnx
    python ../build_hanja_ocr_model.py 나올파일.onnx ../../assets/ocr

만든 그림만으로 가르친 모델을 그대로 쓰면 선명한 실제 쪽에서 오히려 나빠진다. 원래 모델과
섞으면 흐린 쪽의 이득은 남고 그 손해는 줄어든다. 비율은 실제 쪽의 판독으로 정한다.
"""
import pathlib
import sys

import numpy as np
import onnx
import onnxruntime as ort
import onnxsim
import torch
from transformers import AutoModelForTextRecognition

from train import logits

folder, trained, ratio, target = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]
model = AutoModelForTextRecognition.from_pretrained(folder)
first, second = model.state_dict(), torch.load(trained, map_location="cpu")
model.load_state_dict({
    name: value + (second[name] - value) * ratio if value.is_floating_point() else value
    for name, value in first.items()
})


class Probabilities(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.model = model

    def forward(self, x):
        return logits(self.model, x).softmax(-1)


network = Probabilities().eval()
torch.onnx.export(network, (torch.randn(1, 3, 48, 320),), target, input_names=["x"],
                  output_names=["p"], dynamic_axes={"x": {3: "w"}, "p": {1: "t"}},
                  opset_version=14, dynamo=False)
simple, ok = onnxsim.simplify(onnx.load(target))
assert ok
del simple.metadata_props[:]
characters = pathlib.Path(__file__).resolve().parent.parent.parent / "assets/ocr/ppocrv6_characters.txt"
simple.metadata_props.add(key="character", value=characters.read_text(encoding="utf-8"))
onnx.save(simple, target)
session = ort.InferenceSession(target)
for width in (160, 328, 1000):
    x = torch.randn(1, 3, 48, width)
    with torch.no_grad():
        expected = network(x).numpy()
    assert np.allclose(session.run(None, {"x": x.numpy()})[0], expected, atol=1e-4), width
print("ok", target)
