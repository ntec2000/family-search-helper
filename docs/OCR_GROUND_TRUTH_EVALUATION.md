# 실제 족보 OCR 정답 대조 절차

이 문서는 실제 이미지의 인식 정확도를 임의로 추정하지 않고, 사람이 확인한 전사(정답)와 OCR 결과를 비교하기 위한 안내입니다.

## 준비

- 원본 이미지/PDF는 변경하지 않고 별도 보관합니다.
- OCR 결과를 JSON 파일로 준비합니다. 예: `local_ocr_results.json`
- **실제로 확인한** 인물과 필드만 `referencePersons`에 기록합니다. 예시는 형식 설명이며 실제 족보의 정답이라고 주장하지 않습니다.
- 사적인 족보 자료는 공개 GitHub 저장소에 커밋하지 마세요.

## JSON 입력 예시 (형식 설명용 가상 데이터)

```json
{
  "results": [
    {
      "columns": [
        {"text": "子甲 字仲明 甲子生", "heading": true},
        {"text": "配某氏 乙丑生", "heading": false}
      ]
    }
  ],
  "referencePersons": [
    {
      "nameHanja": "甲",
      "ja": "仲明",
      "birthDateLunar": "甲子",
      "spouseBirth": "乙丑"
    }
  ]
}
```

`results` 배열의 각 항목은 `text` 문자열 하나 또는 `columns` 배열을 사용합니다. `columns` 항목에는 `text` 문자열이 필수이고 `heading` 불리언은 선택 사항입니다. `heading`이 일부 열에만 지정된 경우 미지정 열은 `false`로 처리됩니다.

`referencePersons`는 선택 사항입니다. 현재 평가 코드는 `nameHanja`를 기준으로 파싱된 인물과 연결합니다. 정답 자료나 파싱 결과에서 동일한 한자 이름이 여러 명 발견되거나 해당 이름이 없으면 자동 연결하지 않고 `unresolvedNames`에 남깁니다. 정답에 입력하지 않은 필드는 점수 계산에서 제외됩니다.

비교 가능한 필드: `nameHanja`, `ja`, `ho`, `spouseHanja`, `spouseFather`, `birthDateLunar`, `deathDateLunar`, `spouseBirth`, `spouseDeath`.

**주의:** 인물 연결 자체가 `nameHanja`에 의존하므로 이름 일치 점수는 독립적인 인물 식별 정확도를 의미하지 않습니다. 동일 이름의 서로 다른 인물, 판독 불가능한 이름, 잘못 연결된 인물은 반드시 수작업으로 검토해야 합니다.

## 실행

### Tesseract 전처리 비교 (선택)

`tools/compare_tesseract.py`는 로컬 Tesseract, Pillow 및 지정한 세로쓰기 모델을 이용해 원본, 2배 확대, 선택적인 수동 가로 구획의 문자열 검출을 비교한다. JSON 이름 목록과 선택적 `[위, 아래]` 픽셀 좌표 목록은 개인 데이터이므로 로컬에만 둔다. 예:

```bash
python3 tools/compare_tesseract.py /path/to/image.jpg \
  --tessdata web/ocr-models --names /path/to/reference-names.json \
  --bands /path/to/manual-bands.json
```

`--bands`는 생략하거나 여러 번 지정해 서로 다른 수동 구획을 비교할 수 있다. 각 방식에서만 발견된 문자열과 어느 방식에서든 발견된 문자열도 보여 준다. 발견 수는 같은 OCR 줄의 정확한 문자열 출현 수이며 인물·관계 인식률이 아니다. 후보를 합쳐 자동으로 인물이나 관계를 생성하지 않는다. 수동 구획은 자동 구획 성능을 증명하지 않는다. 원본·정답과 비교 결과를 공개 저장소에 올리지 않는다. 실제 앱은 플랫폼별 엔진 및 다른 처리 경로를 쓰므로 이 결과를 앱의 성능으로 표시하지 않는다.

흑백 대비의 영향을 추가로 비교하려면 위 명령에 `--threshold 170`을 덧붙입니다. 0부터 255까지 지정할 수 있으며, 기존 원본·확대·수동 구획 결과와 별도로 흑백 후보가 출력됩니다. 임계값에 따라 다른 이름을 놓칠 수 있으므로 단일 결과나 여러 후보의 합집합을 앱 인식률로 해석하지 않습니다. 이 옵션은 실험 도구에만 적용되며 앱의 자동 인식 설정을 바꾸지 않습니다.

Flutter/Dart 개발 환경에서 저장소 루트로 이동해 실행합니다.

```bash
flutter test test/actual_ocr_evaluation_test.dart --dart-define=OCR_RESULTS=local_ocr_results.json
```

파일 경로는 테스트 프로세스의 작업 디렉터리를 기준으로 해석됩니다. 실제 OCR 결과가 없을 때는 `OCR_RESULTS`를 지정하지 않고 기본 테스트만 실행할 수 있으나, 이 경우 실제 OCR 정확도는 측정하지 않습니다.

## 결과 확인

입력 파일 옆에 `local_ocr_results.json.evaluation.json` 보고서가 생성됩니다. 같은 이름의 보고서가 이미 있으면 덮어쓰지 않고 오류로 중단합니다. 재평가할 때는 기존 보고서를 보관한 뒤 입력 파일을 다른 이름으로 복사해 실행하세요.

- `rawReferenceNameCoverage`: 각 OCR 열 내부에 정답 이름 문자열이 있는 비율입니다. 전체 OCR 글자 정확도가 아닙니다.
- `parsedReferenceNameCoverage`: 서로 다른 기준 이름 중 별도 인물로 파싱된 이름의 비율입니다. 같은 이름이 여러 번 등장해도 하나의 문자열로 계산하므로 인물 수 기준 인식률은 아닙니다.
- `embeddedSpouseNames`: 딸 등의 기록에 포함된 배우자 이름입니다. 별도 인물로 파싱되지 않았다면 인물 이름 인식 성공에 포함하지 않습니다.
- `referenceFieldEvaluation.fieldScores`: 제공한 정답 필드별 비교 수, 일치 수, 불일치 수입니다.
- `referenceFieldEvaluation.fieldMismatches`: 인물별 불일치 세부 내용입니다. `nameHanja`, `field`, `expected`, `actual`을 기록하며, **일치한 항목은 포함하지 않습니다.**
- `referenceFieldEvaluation.missingReferenceNames`: 정답 인물 목록에는 있지만 파싱 결과에서 발견되지 않은 이름입니다.
- `referenceFieldEvaluation.extraParsedNames`: 파싱 결과에만 나타난 이름 후보입니다. 잘못 읽힌 이름과 누락 이름을 임의로 짝짓지 않습니다.
- `referenceFieldEvaluation.unresolvedNames`: 이름이 없거나, 정답 자료 또는 파싱 결과에서 이름이 중복되어 자동 대조할 수 없는 인물입니다. 이름 앞뒤 공백은 비교 전에 제거합니다.
- `persons`, `regionsAssembled`: 수작업 검토를 위한 분석 결과입니다.

기준 이름은 입력한 `referencePersons`에서만 가져옵니다. 기준 이름이 없으면 이름 포함 비율은 `null`이며, 특정 페이지의 이름을 자동으로 대입하지 않습니다. 이 수치를 전체 족보 인식률로 해석하지 마세요. 본인·배우자의 출생·사망 필드가 바뀌거나 다른 인물의 기록이 섞였는지도 원문과 대조해야 합니다.

## 검증 원칙

1. 원본 및 기존 저장 데이터는 수정하지 않습니다.
2. OCR 출력과 정답 전사를 분리해서 관리합니다.
3. 이름·자·호·배우자·생몰 기록은 각 필드별로 확인합니다.
4. 인물 경계가 불확실하면 자동 확정하지 않고 검토 대상으로 남깁니다.
5. 실제 OCR 이미지/전사 자료가 없는 상태에서 정확도 수치를 발표하지 않습니다.

## 문자 CER·이름 일치 측정 (2026-12-10 추가)

`tool/ocr_cer.dart`는 사람이 확인한 정답 전사와 OCR 결과를 문자 단위로 정렬해 치환(S)·삭제(D, 누락)·삽입(I, 추가)을 따로 세고 `CER = (S+D+I)/N`을 분자/분모로 출력합니다. 공백은 비교하지 않고, `--han-only`는 한자(확장·호환 포함)만 비교합니다. 이체자·호환 한자를 같은 글자로 바꾸지 않습니다. `referenceNames`/`recognizedNames`를 넣으면 이름 정확 일치 수와 누락·추가 후보 수도 출력합니다.

```bash
dart run tool/ocr_cer.dart /path/to/private/pairs.json --han-only
```

- 개선 전후 비교는 **같은 이미지·같은 정답·같은 구획**으로 만든 두 파일을 각각 실행해 비교합니다.
- 정답 파일과 결과는 개인 자료이므로 저장소에 올리지 않습니다.
- 학습·조정에 쓴 페이지와 평가 페이지를 분리하고, 여러 가문·판본에서 따로 기록합니다. 한 페이지 결과를 전체 앱 정확도로 표기하지 않습니다.
- 2026-12-10 현재 이 도구로 실제 족보 정답을 측정한 기록은 없습니다(정답 자료 미확보).

### 가문별 오류와 개선 전후 비교

각 항목에 선택 문자열 `group`을 넣으면 가문·판본별 오류 합계가 `groups`에 표시됩니다. `substitutions`는 정답 글자와 판독 글자의 치환 쌍과 횟수를 내림차순으로 표시합니다. 동률인 여러 편집 경로가 가능하므로 한 가지 결정적인 정렬 결과이며 원본 이미지 확인이 필요합니다. 삽입·누락은 전체 오류에 포함되지만 치환 쌍 목록에는 들어가지 않습니다. 한 번에 비교할 텍스트가 너무 길면 페이지를 짧은 구획으로 나누세요.

```bash
dart run tool/ocr_cer.dart before.json after.json --han-only
```

두 파일의 항목은 중복되지 않는 문자열 `id`로 연결합니다. 항목 집합, 원문 정답 또는 `group`이 다르면 비교를 중단합니다. `changes`의 `deltaErrors`는 이후 오류 수에서 이전 오류 수를 뺀 값입니다. 음수는 해당 항목에서 오류가 줄었다는 뜻이며 전체 족보 성능을 보장하지 않습니다. 두 파일이 같은 이미지와 구획에서 생성됐는지는 사용자가 확인해야 합니다. 실제 정답과 출력은 개인정보가 될 수 있으므로 로컬에만 보관하세요.
