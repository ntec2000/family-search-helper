"""PP-OCRv6 small 한자 인식 모델을 lines.py의 그림으로 더 가르친다.

    python train.py 모델폴더 나올파일.pt [--steps 3000] [--lr 8e-5] [--start 이어갈파일.pt]

모델폴더는 Hugging Face PaddlePaddle/PP-OCRv6_small_rec의 safetensors 판(Apache-2.0)이다.
GPU 없이 CPU 네 개로 한 단계에 1초쯤 걸린다.
"""
import argparse
import copy
import math
import time

import numpy as np
import torch
import torch.multiprocessing as mp
import torch.nn.functional as F
from transformers import AutoModelForTextRecognition

from lines import IDX, KOR, TRAIN, across, line, sounds, strip, tensor

BATCH = 24


def logits(model, x, fast=False):
    with torch.autocast("cpu", torch.bfloat16, enabled=fast):
        h = model.head.encoder(model.model(x).last_hidden_state).last_hidden_state
    return model.head.head(h.float())


def pad(images):
    width = (max(x.shape[2] for x in images) + 7) // 8 * 8
    out = torch.zeros(len(images), 3, 48, width)
    for i, x in enumerate(images):
        out[i, :, :, : x.shape[2]] = torch.from_numpy(x.astype("f4") / 127.5 - 1)
    return out


def examples(queue, seed):
    torch.set_num_threads(1)
    r = np.random.default_rng(seed)
    while True:
        if r.random() < 0.3:
            batch = []
            while len(batch) < BATCH:
                u = r.random()
                if u < 0.45:
                    im, t = strip(r, TRAIN)
                    batch.append((tensor(im, False), t))
                elif u < 0.65:
                    batch.append((tensor(sounds(r)), ""))
                else:
                    im, t = across(r, KOR if r.random() < 0.6 else TRAIN)
                    batch.append((tensor(im, False), t))
            queue.put(batch)
            continue
        many = [(tensor(im), t) for im, t in (line(r, TRAIN) for _ in range(BATCH * 6))]
        many = [x for x in many if 2 * len(x[1]) <= x[0].shape[2] // 8 <= 70]
        many.sort(key=lambda x: x[0].shape[2])
        groups = [many[i : i + BATCH] for i in range(0, len(many) - BATCH + 1, BATCH)]
        for i in r.permutation(len(groups)):
            queue.put(groups[i])


def ctc_loss(z, images, texts):
    # 글자표가 18,709자라 이번 묶음에 나온 글자의 확률만 골라 계산한다. 값은 같다.
    used = sorted({IDX[c] for t in texts for c in t})
    column = {v: j + 1 for j, v in enumerate(used)}
    logp = z[..., [0] + used] - torch.logsumexp(z, -1, keepdim=True)
    target = torch.tensor([column[IDX[c]] for t in texts for c in t], dtype=torch.long)
    lengths = torch.tensor([len(t) for t in texts])
    widths = torch.tensor([math.ceil(a.shape[2] / 8) for a in images]).clamp(max=logp.shape[1])
    return F.ctc_loss(logp.transpose(0, 1), target, widths, lengths, zero_infinity=True)


def main():
    args = argparse.ArgumentParser()
    args.add_argument("model")
    args.add_argument("out")
    args.add_argument("--steps", type=int, default=3000)
    args.add_argument("--lr", type=float, default=8e-5)
    args.add_argument("--start")
    args = args.parse_args()
    mp.set_start_method("fork")
    queue = mp.Queue(40)
    mp.Process(target=examples, args=(queue, 100), daemon=True).start()
    torch.set_num_threads(3)
    model = AutoModelForTextRecognition.from_pretrained(args.model)
    if args.start:
        model.load_state_dict(torch.load(args.start, map_location="cpu"))
    model.eval()  # 배치 정규화 통계는 원래 값을 쓴다.
    average = copy.deepcopy(model)
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    began, total = time.time(), 0.0
    for step in range(1, args.steps + 1):
        cosine = 0.5 * (1 + math.cos(math.pi * step / args.steps))
        for group in optimizer.param_groups:
            group["lr"] = args.lr * min(1, step / 200) * (0.03 + 0.97 * cosine)
        images, texts = zip(*queue.get())
        loss = ctc_loss(logits(model, pad(images), True), images, texts)
        optimizer.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        optimizer.step()
        with torch.no_grad():
            torch._foreach_lerp_(list(average.parameters()), list(model.parameters()),
                                 1 - min(0.998, step / (step + 20)))
        total += loss.item()
        if step % 50 == 0:
            print(step, round(time.time() - began), f"{total / 50:.4f}", flush=True)
            total = 0.0
        if step % 500 == 0 or step == args.steps:
            torch.save(average.state_dict(), args.out)


if __name__ == "__main__":
    main()
