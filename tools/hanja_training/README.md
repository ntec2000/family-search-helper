# 한자 모델 더 가르치기

앱의 한자 모델(PP-OCRv6 small)을 공개 글꼴로 만든 그림으로 더 가르치고, 원래 가중치와 섞는다.
실제 족보 사진은 가르치는 데 쓰지 않는다.

1. `lines.py` : 글꼴로 족보 인쇄를 흉내 낸 열 그림과 정답을 만든다. 글꼴 폴더는 `HANJA_FONTS`.
2. `train.py` : 그 그림으로 가르친다(CTC, CPU로 1초에 한 묶음).
3. `export.py` : 원래 가중치와 섞어 ONNX로 내보낸다.
4. `../build_hanja_ocr_model.py` : 앱용 파일로 바꾼다. `../check_ocr_models.py`로 확인한다.

## 글꼴 (모두 SIL Open Font License, Google Fonts 저장소)

Shippori Mincho, Zen Antique, Yuji Boku, Yuji Mai, Klee One, Kaisei Tokumin, LXGW WenKai TC,
Hahmlet, Nanum Myeongjo, Gowun Batang, Cactus Classical Serif, Chocolate Classical Sans.
Yuji Syuku와 BIZ UDMincho는 가르치지 않고 확인용으로만 쓴다. 글꼴 파일은 저장소에 넣지 않는다.

## 지금 앱에 든 모델

- 1,000단계를 가르친 가중치와, 거기서 이어서 500단계·3,000단계를 더 가르친 가중치, 세 벌을 평균 내고 원래 가중치 70%에 30%를 섞었다.
- 가르친 모델만 쓰면 선명한 실제 쪽에서 나아지지 않거나 나빠진다.

## 측정할 때 주의할 점

- 섞는 비율은 샘플 쪽의 판독을 보고 골랐다. 그 쪽들의 수치는 처음 보는 족보의 성능이 아니다.
- `lines.py`의 상투어 목록에는 天性, 孝友, 篤志, 訓鍊院처럼 시험 쪽에도 나오는 흔한 말이 들어 있다.
