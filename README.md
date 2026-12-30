# 가족역사 기록 도우미 (Family History Record Helper)

> 족보 이미지·PDF에서 기록을 추출하고, 원문 대조와 가족관계 검토를 거쳐 가족역사 기록으로 정리하는 Flutter 앱. Android와 웹이 같은 화면·파서·기록 모델을 사용합니다.
> The Church of Jesus Christ of Latter-day Saints 가족역사사업(Family History Work) 지원.

**개발자**: Peter Choi
**참조**: [FamilySearch Korea](https://www.familysearch.org/ko/korea/)
**패키지**: `com.peterchoi.familysearchhelper`

## 앱과 웹의 공통 제품

정식 앱의 진입점은 `lib/main.dart`입니다. Android는 `flutter build apk --debug`, 웹은 `flutter build web --release`로 빌드합니다. 두 실행 환경의 로컬 저장소는 각각 독립적이며, 기기 간 자동 동기화는 별도 구현이 필요합니다.

`tools/jokbo_prototype`은 별도 OCR 검증 도구입니다. 해당 폴더의 Python 실행본은 정식 앱의 배포본이 아닙니다. 외부 족보 프로그램은 기능 연구 자료로 참고하며 제품 이름과 화면은 가족역사 기록 도우미를 기준으로 개발합니다.

## PC 통합 웹 실행

GitHub Actions의 `family-history-integrated-web` 아티팩트를 내려받아 압축을 푼 뒤 `start_integrated_web.cmd`를 실행합니다. Python 3.12 이상이 필요합니다. 첫 실행 시 RapidOCR 3.10.0과 모델을 내려받고, 정식 Flutter 웹 앱을 http://127.0.0.1:8765/ 에서 엽니다.

정식 웹 앱의 OCR 요청은 같은 PC의 RapidOCR 서버로 전달됩니다. 별도로 호스팅한 웹에서는 기존 브라우저 Tesseract를 사용합니다. Android는 ML Kit를 사용합니다. Android와 웹 모두 한문 열은 먼저 앱에 든 PP-OCRv6 소형 모델로, 한글이 섞인 열은 여기에 한글 모델(PP-OCRv5 Korean)을 더해 읽고, 확실하지 않은 열만 기존 엔진으로 읽습니다. 이미지 확인 화면의 **한 글자 영역 재판독**은 선택 영역만 읽고 후보 복사 기능을 제공합니다. 모바일과 PC에서 같은 인물 검수·관계 검토 화면을 사용하며 저장소의 기기 간 동기화는 별도입니다.

## 핵심 원칙

✅ **완전 독립 실행** — 설치된 전화기에서 모든 기능이 자체 구동 (외부 서버 의존 0)
✅ **무료/오픈소스만 사용** — Flutter + ML Kit + Unihan + lunar (전부 무료)
✅ **온디바이스 처리** — OCR·사전·만세력·DB 모두 전화기 내부에서 처리
✅ **프라이버시 우선** — 데이터 외부 송신 없음

## 주요 기능

| # | 기능 | 설명 | 외부 연결 |
|---|---|---|---|
| 1 | 📷 족보 촬영/업로드 | 카메라 또는 갤러리 | ❌ |
| 2 | 🔍 한자 OCR | PP-OCRv6 + ML Kit Chinese (온디바이스) | ❌ |
| 3 | 📖 한자→한글 음 | Unihan 8,528자 내장 | ❌ |
| 4 | 📅 만세력 변환 | 양↔음력, 干支→연도 | ❌ |
| 5 | 👤 인물 카드 | FamilySearch 호환 항목 | ❌ |
| 6 | 🌳 가계도 (家系圖) | 연결한 부모·자녀 관계로 여러 세대 표시, 세대 수 선택 | ❌ |
| 7 | ✏️ OCR 후보 수정 | 한자 다중 후보 선택 | ❌ |
| 8 | 💾 SQLite 로컬 저장 | 영구 보존 | ❌ |
| 9 | 📤 GEDCOM 5.5.1 내보내기 | FamilySearch 등 호환 | ❌ |
| 9-1 | 📋 이름 목록 CSV | 추출 이름·생졸·배우자 표 내보내기 | ❌ |
| 9-2 | ✅ 할 일·중복 후보 | 확인 필요·정보 부족 모아보기, 중복 후보 근거 제시(자동 병합 없음) | ❌ |
| 9-3 | 🗂 전체 백업·복원 | 인물 기록과 원본 사진·PDF를 zip 하나로 저장·복원, 삭제·복원 되돌리기 | ❌ |
| 10 | ☁️ FamilySearch.org 직접 동기화 | OAuth 로그인 (선택) | ✅ 로그인 필요 |

## FamilySearch 연동 방식

본 앱은 **두 가지 방식 모두 지원**합니다:

### 방식 A — 로그인 불필요 (기본 권장)
1. 앱에서 GEDCOM(.ged) 파일 내보내기
2. https://www.familysearch.org → "트리" → "GEDCOM 가져오기"
3. 끝

### 방식 B — 직접 동기화 (선택)
1. https://www.familysearch.org/developers 에서 무료 개발자 등록
2. Client ID 발급받아 `lib/services/familysearch_service.dart` 의 `clientId` 에 입력
3. 앱 내 "FamilySearch 연동" 메뉴에서 OAuth 로그인
4. 인물 카드를 FamilySearch.org 의 가족나무에 직접 등록

> ⚠️ FamilySearch API 는 OAuth 2.0 인증이 필수입니다. LDS 회원 계정으로만 사용 가능합니다.

## 파서 인식 규칙 (실제 샘플 검증 완료)

```
子○○ / 女○○        → 성별 + 이름(한자)
字○○                → 자(字)
號○○                → 호(號)
配○○郡 ○○氏 父 ○○○ → 배우자
墓○○郡 ○○面 ○○山   → 묘 위치
○坐○向              → 좌향
干支○月○日 生        → 출생 (음력 干支)
干支○月○日 卒        → 사망 (음력 干支)
```

## 빌드

자세한 내용은 [`BUILD.md`](BUILD.md) 참조.

```bash
flutter pub get
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

**APK 만 전화기에 설치하면 모든 기능 작동.**

## 개인정보 / 가족역사사업 준수

- 모든 데이터는 **기기 내부에만 저장**, 외부 송신 없음
- FamilySearch 직접 동기화 시에만 사용자 토큰을 OAuth 표준으로 사용
- 가족역사사업 관련 [FamilySearch 정책](https://www.familysearch.org/legal/) 준수

## 라이센스

비상업적 가족역사사업 지원 프로젝트.
- Unihan: © Unicode, Inc. (Unicode License)
- ML Kit / Flutter: Apache 2.0 / BSD
- PP-OCRv6·PP-OCRv5 Korean 모델(PaddleOCR) / ONNX Runtime: Apache 2.0 / MIT
- 이체자 짝(OpenCC JPVariants에서 고름): Apache 2.0
- lunar: MIT

- 족보 번역 규칙 적용 기록: `docs/jokbo-translation-rules.md` (v3.2)
