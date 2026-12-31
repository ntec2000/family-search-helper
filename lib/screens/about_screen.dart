import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../theme/traditional_theme.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  void _copy(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('복사됨: $text'), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('앱 정보')),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
        children: [
          // ─── 헤더 ──────────────────────────
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: HanjiColors.hanjiLight,
              border: Border.all(color: HanjiColors.muk, width: 0.8),
            ),
            child: const Column(
              children: [
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('家族歷史記錄 助手',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: HanjiColors.muk,
                            letterSpacing: 6))),
                SizedBox(height: 8),
                Text('가족역사기록 도우미',
                    style: TextStyle(fontSize: 18, color: HanjiColors.mukSoft)),
                Text('Family Search Helper',
                    style: TextStyle(fontSize: 12, color: HanjiColors.mukSoft, letterSpacing: 2)),
                SizedBox(height: 16),
                Text('v3.8.0',
                    style: TextStyle(fontSize: 14, color: HanjiColors.ju, letterSpacing: 2)),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // ─── 개발자 정보 ──────────────────────
          const _Section(title: '개발자 정보'),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.person, color: HanjiColors.muk),
                  title: Text('Peter S. Choi'),
                  subtitle: Text('Lead Developer · 개발총괄'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.email_outlined, color: HanjiColors.ju),
                  title: const Text('버그 신고 / 기능 문의'),
                  subtitle: const Text('ntec21c@gmail.com'),
                  trailing: const Icon(Icons.copy, size: 18),
                  onTap: () => _copy(context, 'ntec21c@gmail.com'),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.church_outlined, color: HanjiColors.cheong),
                  title: Text('The Church of Jesus Christ of Latter-day Saints'),
                  subtitle: Text('가족역사사업(Family History Work) 지원 앱'),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // ─── 개발 배경 ──────────────────────
          const _Section(title: '개발 배경'),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '본 앱은 한국의 족보(族譜) 한자 기록을 해석하여, '
                    'The Church of Jesus Christ of Latter-day Saints '
                    '회원의 가족역사사업에 필요한 인물 정보를 '
                    '쉽게 추출하고 정리하기 위해 개발되었습니다.',
                    style: TextStyle(height: 1.7, fontSize: 14),
                  ),
                  SizedBox(height: 12),
                  Text(
                    '족보 한자(이름·자·호·본관·생몰일·결혼·매장·자녀·사위·사돈)를 '
                    '카메라로 촬영하면 온디바이스 OCR과 내장 한자 사전(8,528자) '
                    '및 만세력(萬歲曆)을 이용해 자동으로 한글 음으로 변환하고, '
                    'FamilySearch.org 표준(GEDCOM 5.5.1 / GEDCOM-X)에 맞춰 '
                    '저장 또는 직접 동기화할 수 있도록 구현하였습니다.',
                    style: TextStyle(height: 1.7, fontSize: 14),
                  ),
                  SizedBox(height: 12),
                  Text(
                    '모든 처리는 전화기 내부에서 이루어지며, '
                    '인터넷 연결과 외부 서버가 없어도 동작합니다. '
                    'FamilySearch 직접 동기화 시에만 사용자 동의 하에 '
                    'OAuth 2.0 표준으로 통신합니다.',
                    style: TextStyle(height: 1.7, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // ─── 기술 스택 ──────────────────────
          const _Section(title: '기술 스택 (전부 무료/오픈소스)'),
          const Card(
            child: Column(
              children: [
                _KV('프레임워크', 'Flutter 3.41 · Dart 3.11'),
                _KV('OCR', 'Google ML Kit Text Recognition v2 16.0.1 (Chinese, 온디바이스 · 16KB 페이지 정렬) + PP-OCRv6 소형 한자 모델·PP-OCRv5 한글 모델(ONNX Runtime, 온디바이스)'),
                _KV('한자→한글 사전', '내장 9,000자+ · 한글 음(여러 음 포함)·뜻(訓) 수록'),
                _KV('만세력', 'lunar Dart 패키지 (KASI 데이터, 1700-2100)'),
                _KV('로컬 DB', 'SQLite (sqflite)'),
                _KV('내보내기', 'GEDCOM 5.5.1 / GEDCOM-X (FamilySearch 호환)'),
                _KV('테마', '전통 한지·먹 · Noto Serif KR'),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // ─── 개발 히스토리 / 버그 수정 ───────────────────
          const _Section(title: '개발 히스토리 / 버그 수정 기록'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.download_outlined),
                  title: const Text('앱 다운로드 · GitHub Releases'),
                  subtitle: const Text('게시된 버전의 Assets에서 APK를 받으세요.\n새 버전은 빌드·배포 후 제공됩니다.'),
                  trailing: const Icon(Icons.copy),
                  onTap: () => _copy(context, 'https://github.com/ntec2000/family-search-helper/releases'),
                ),
                ListTile(
                  leading: const Icon(Icons.code),
                  title: const Text('GitHub 저장소 · 링크 복사'),
                  subtitle: const Text('ntec2000/family-search-helper'),
                  trailing: const Icon(Icons.copy),
                  onTap: () => _copy(context, 'https://github.com/ntec2000/family-search-helper'),
                ),
                ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: const Text('앱 다운로드·저장소 링크 공유'),
                  // 좁은 화면과 큰 글꼴에서도 제목이 trailing 영역을 침범하지 않는다.
                  titleTextStyle: const TextStyle(fontSize: 15, color: HanjiColors.muk),
                  onTap: () => Share.share(
                    '가족역사기록 도우미\n다운로드: https://github.com/ntec2000/family-search-helper/releases\n저장소: https://github.com/ntec2000/family-search-helper',
                  ),
                ),
              ],
            ),
          ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: Column(
                children: [
                  _Hist(
                    ver: 'v3.8.0',
                    date: '2027-01-01 · 원본 위치와 후보 글자',
                    items: [
                      '인물마다 원본 사진 속 자리와 다른 후보 글자를 보여 주고, 눌러서 고르거나 □로 남길 수 있음',
                      '벌려 적은 이름과 위아래로 나뉜 글자의 끝 글자가 빠지던 문제, 여백의 세대 표시 판독 개선',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.7.1',
                    date: '2026-12-30 · 기울고 휜 사진 판독',
                    items: [
                      '기울거나 휘고 그늘진 책장 사진을 괘선을 따라 곧게 펴서 읽음. 원본 사진은 그대로 보존',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.7.0',
                    date: '2026-12-30 · 백업과 여러 세대 가계도',
                    items: [
                      '인물 기록과 원본 족보 사진·PDF를 파일 하나로 백업하고 복원',
                      '모든 기록 삭제와 복원을 직전 상태로 되돌리기. 보관한 자료를 완전히 지우는 기능 포함',
                      '검토 화면에서 연결한 부모·자녀 관계로 여러 세대 가계도를 그리고, 위아래 세대 수와 중심 인물 선택',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.6.0',
                    date: '2026-12-29 · 두 개발본 통합',
                    items: [
                      '한글과 한자가 섞인 세로 줄을 두 모델로 함께 읽고, 이씨(李氏)처럼 두 번 적은 기록을 인물 정보로 옮김',
                      '기기 안에서 도는 한자 인식 모델(PP-OCRv6)을 추가해 한문 열과 표제 이름 판독 개선. 확실하지 않은 이름 글자는 □로 남기고 확인 필요로 표시',
                      '3.5.0의 할 일·중복 합치기·이름 목록 CSV와 개발본의 표제 재판독·검수 기록·인물별 서술을 한 앱으로 통합',
                      '원문의 이체자(尙·豊·峯)를 다른 글자로 바꾸지 않도록 정규화 규칙 수정',
                      '딸 이름 뒤에 夫로 남편을 적은 형식, 서기 연도를 적은 근래 형식, 증조부 이름 끝의 聘을 구분',
                      '기일(연도 미상)·합폄 앞 좌향 풀이, 본관 중복 표기와 若의 음(약) 수정',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.6',
                    date: '2026-11-07 · 재판독 우선순위 보완',
                    items: [
                      '책 제목·권말·세대 표제를 이름 재판독 대상에서 제외',
                      '누락·잘린 이름·의심 표제를 우선하고 뒤쪽 세대에 재판독 기회를 배분',
                      '페이지당 추가 판독 10회 제한을 유지하며 한 구획의 소진을 최대 3회로 제한',
                      '사용자 기기 로그 형태를 재현하는 회귀 검사 추가. 실제 판독 정확도는 별도 확인 필요',
                      '원문·기존 이름·가족관계와 전체 앱 핀치줌 기능 보존',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.5',
                    date: '2026-11-07 · 전체 앱 핀치줌',
                    items: [
                      '앱 공통 화면에 두 손가락 확대·축소를 적용해 버튼·입력칸·대화상자까지 1~4배 확대',
                      '확대 중 배율 초기화 버튼으로 전체 화면을 100%로 복원',
                      '원본 이미지의 기존 핀치줌과 일반 화면의 한 손가락 스크롤·탭 유지',
                      '화면 확대는 표시만 변경하며 OCR 원문·인물 기록·가족관계를 수정하지 않음',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.4',
                    date: '2026-11-06 · 이름 영역 비교 판독',
                    items: [
                      '큰 이름 글자의 세로 배열을 회전 없이 가로로 재배치해 별도 OCR 후보 생성',
                      '작은 한글 독음은 상대 글자 크기로 분리하고 애매한 영역은 기존 판독으로 유지',
                      '누락·긴 이름·사위 성씨 의심 표제 등을 선택해 안드로이드에서 최대 10회 추가 판독',
                      '기존 이름과 다른 결과는 검토 후보로만 보존하며 이름·관계·생몰일을 자동 덮어쓰지 않음',
                      '외부 AI API 호출 없이 기기 내에서 처리. 전체 샘플의 실제 기기 정확도 검증은 별도',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.3',
                    date: '2026-11-06 · 안드로이드 검수용',
                    items: [
                      '앱 정보의 긴 버전·날짜 제목을 줄바꿈해 좁은 화면과 큰 글꼴에서 가로 넘침 방지',
                      '세대 구획 하나의 OCR이 실패해도 이미 읽은 결과를 보존하고 다음 구획 인식 계속',
                      '같은 세로열에서 줄바꿈된 인명 글자를 조합하고 날짜·자·배우자 표지와 구분',
                      '배우자·처가 인물과 누구의 부인 같은 생성 표시명을 별도 후보로 검토·저장·검색',
                      '실제 이름과 생성 표시명 분리, 원본·OCR 원문·기존 인물 데이터 보존',
                      '딸 순번은 확인된 아버지별로 표시하며 출계·간지 연도·가족관계는 자동 확정하지 않음',
                      '자동 검사 이력은 GitHub Actions에서 확인. 실제 기기의 족보 전체 판독 정확도 검증은 별도',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.2',
                    date: '2026-10-24 · 개발 변경 / 배포 검증 대기',
                    items: [
                      'GitHub 분석에서 확인한 내보내기 화면 중복 코드·정규식 오류와 결과 화면 글자 크기 오류 수정, 분석 경고 정리',
                      '원본·전처리 이미지 OCR 비교와 한쪽 실패 시 대체 결과 사용. 검출 한자 수는 정확도를 보장하지 않으므로 원문 확인 필요',
                      '간지·날짜 공백 처리 보완, 촬영 원본 경로 보존, 인물 아닌 후보 제외 메뉴 안내 개선',
                      '검토 인물 일괄 저장을 트랜잭션으로 처리해 부분 저장 방지',
                      '다운로드·GitHub 저장소 링크 복사와 공유 추가',
                      'GitHub 정적 분석·자동 테스트 61개 통과 확인(08b00f8). APK 빌드·배포 및 실제 기기 족보 인식 검증 대기',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.5.0',
                    date: '2026-12-28',
                    items: [
                      '✨ 중복 후보 실제 합치기 — 할 일·중복 후보 화면에서 원본을 확인한 뒤 남길 기록을 골라 합칩니다. 자동 합치기·자동 삭제는 없습니다',
                      '🛠 값이 서로 다르면 추측하지 않고 메모와 확인 필요로 남기고, 관계는 남길 기록으로 옮깁니다. 직전 합치기 되돌리기 버튼 추가',
                      '🛠 앱 정보·설정 화면 버전 표시를 실제 버전 v3.5.0으로 수정',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.4.0',
                    date: '2026-12-28',
                    items: [
                      '🛠 족보 샘플 오류 수정 — 성(姓)이 "이 邊"처럼 어긋나게 붙던 문제, 이름 첫 음절을 성으로 떼던 문제(賢東→현동) 해결',
                      '🛠 字·날짜·차례 표기가 본명으로 저장되던 문제 수정, 배우자 본관·성씨 분리(交河盧氏), 처가 이름 경계 정리',
                      '✨ OCR 향상 — 작은 사진 확대 기준 상향, 샤프닝 약화, PNG 전달, 이체자 정규화 추가',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.3.0',
                    date: '2026-12-28',
                    items: [
                      '✨ 할 일·중복 후보 화면 — 확인 필요, 이름·세대·출생·출처가 비어 있는 인물을 모아 보여 줍니다',
                      '✨ 중복 후보는 이름과 세대·출생·배우자·아버지 중 하나 이상이 함께 같을 때만 근거와 함께 제시합니다',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.2.0',
                    date: '2026-12-28',
                    items: [
                      '📖 족보 번역 규칙 적용 — 원문 한자 보존, 불확실하면 해석을 비우고 확인 필요 표시, 추측 금지',
                      '✨ 날짜·좌향 해석 강화와 OCR 읽기 순서·이미지 전처리 개선',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.1.0',
                    date: '2026-12-27',
                    items: [
                      '✨ OCR 정규화 — 간체자·신자체 241자를 번체자로 복원하고 간지·날짜 혼동 보정',
                      '✨ 이름 목록 CSV 내보내기와 날짜 파싱 버그 수정',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.1',
                    date: '2026-06-04',
                    items: [
                      '🧹 인식 결과 화면·내보내기에서 아들의 형제 순서 라벨(첫째아들 등)을 제거하고 이름만 표시 — 순서 정보는 메모(특이사항)에만 보존',
                      '📛 표기 형식 정리 — 아들: \'한자 (이름: 성+한글이름)\' (예: 昃 → 이측), 딸: 이름이 없으므로 \'첫째딸/둘째딸 (이름: ○씨)\'로 식별',
                      '🔎 [성씨 입력] 다이얼로그를 화면 거의 전폭으로 넓혀 한자 후보가 잘리지 않고 모두 보이도록 개선',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v3.0.0',
                    date: '2026-06-04',
                    items: [
                      '📖 족보 이름 인식 규칙 전면 정밀화 — 본인 이름은 가문(아버지) 성 + 이름으로 조합(예: 昃 → 이측), 字(자)는 관례명으로 메모에 기록',
                      '🔢 차례(형제 순서) 규칙 정확 적용 — 장남은 숫자 생략(첫째아들), 二·三·四 등 차례 한자가 있으면 해당 순서로 표기',
                      '👧 딸 순서는 같은 아버지의 연속한 女 묶음 안에서 첫째딸·둘째딸…로 부여(아들이 등장하면 새 묶음으로 초기화)',
                      '💍 配(아내)·父(장인)·祖·曾祖·外祖 처가 계열 표기 정밀화 — 사위 이름 미상 시 \'○씨의 남편(이름 미상)\'으로 표기',
                      '📤 내보내기에 관계(첫째아들/둘째딸 등, 父 기준) 항목 추가 — 화면·텍스트 모두 형제 순서 표시',
                      '224면 샘플 검토 기록 — 과거의 전수 통과 문구를 정정하며 실제 기기 전체 판독 검증은 별도',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.9.0',
                    date: '2026-06-04',
                    items: [
                      '🛠 [성씨 입력] 한자 선택 화면이 잘려 보이던 문제 해결 — 다이얼로그를 넓히고 한자 후보 영역을 스크롤 가능하게 하여 모든 한자가 화면에 보이도록 개선',
                      '🛠 [성씨 입력] 후보를 성씨로 실제 쓰이는 한자만 표시하도록 필터링(한자에 한글음 병기)',
                      '🛠 족보 이미지 인식 후 첫째아들·둘째아들 등 형제 순서(관계)가 표시되지 않던 문제 해결 — 차례 표기가 없어도 형제 순서대로 자동 부여',
                      '⚡ \'이미지 준비 중\' 지연 단축 — 느린 확대 보정을 제거하고 가벼운 전처리로 전환하여 인식 준비 시간을 크게 단축',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.8.0',
                    date: '2026-06-04',
                    items: [
                      '🛠 [성씨 입력]에서 한글 성을 적으면 입력하는 즉시 한자 후보가 표시되도록 개선 — [입력] 버튼과 무관하게 후보가 나타나 \'반응 없음\' 문제 해결',
                      '🛠 [족보작성] 이미지 입력 시 카메라가 자동 구동되어 화면이 멈추던 문제 해결 — [카메라로 촬영]·[갤러리에서 선택] 두 메뉴를 명확히 보여주고 선택할 때만 동작',
                      '🛠 한자 인식 중 화면이 멈추던(앱 응답 없음) 문제 해결 — 무거운 이미지 전처리를 백그라운드로 분리하여 UI가 멈추지 않음',
                      '🛠 시작 단계의 어떤 초기화 오류에도 빈 화면으로 멈추지 않도록 안정화 — 전체 먹통 현상 방지',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.7.0',
                    date: '2026-06-04',
                    items: [
                      '🛠 앱을 종료한 뒤 다시 시작하면 항상 처음(빈) 작업 상태로 시작하도록 변경 — 이전 세션의 인물 데이터가 남지 않음',
                      '✨ 초기 화면에서 [갤러리/촬영]을 노출하지 않고 [족보작성] 버튼 하나로 통일 — 누르면 ①성씨(한글) 입력 → [입력] → ②한자 선택 화면 → ③한글 성·한자 성을 기본 성씨로 삼아 이미지 입력 화면으로 이동',
                      '✨ 이미지 입력 화면에서 사진 촬영 또는 갤러리 업로드 후 인식하면, 이름 추출 규칙대로 인물 이름을 나열 (이름이 아닌 항목은 🗑 삭제 가능)',
                      '✨ 미리 입력한 성씨를 가문(본관) 성씨로 강제 적용 — 자녀는 \'성+이름\', 딸은 \'○씨\'로 정확히 표기',
                      '✨ 한자 도구 예시를 [예)후기성도]로 표시 — 단어 입력 시 음절별 예상 한자를 한 글자씩(한글음·뜻 포함) 표시',
                      '✨ 한자 인식 정확도 향상 — 카메라 해상도 상향, 작은 글자 고해상도 업스케일, 대비 강화·회색조 전처리로 흐린 목판·먹 인쇄 인식률 개선',
                      '✨ 족보 이름 추출 효율 개선 — 아들 표기 男 추가 인식, 차례(첫째·둘째…)·관직·처가 계열 규칙을 정확히 적용',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.6.0',
                    date: '2026-06-04',
                    items: [
                      '🛠 [앱 종료]가 백그라운드에 남던 문제 완전 해결 — 네이티브에서 태스크까지 제거하고 프로세스를 즉시 종료',
                      '🛠 [초기화면으로 새로고침]이 등록된 인물 데이터를 모두 비우고 처음 입력받는 상태로 되돌리도록 변경 (확인 후 전체 클리어)',
                      '✨ 한자 도구의 [이름 찾기]와 [한자음 검색]을 [통합 검색] 하나로 통합 — 한글(이름·단어)을 넣으면 음절별 한자음을 모두 표시 (예: 후기성도 → 후/기/성/도)',
                      '✨ 필기 인식 개선 — 획을 더 가늘게(부드러운 곡선 보간) 표시하고, 고해상도 캡처로 인식 정확도 향상',
                      '✨ 인식 결과 화면에 아버지와의 가족관계(첫째아들·둘째아들·첫째딸·둘째딸 등)를 태그로 표시',
                      '✨ 결과 화면에서 성을 알 수 없는 인물의 성씨를 직접 입력 — 한글 성 입력 → [입력] → 한자 후보 선택 → 한글+한자 성을 족보 기본 성으로 삼아 자녀 이름을 \'성+이름\'으로 표시',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.5.0',
                    date: '2026-06-04',
                    items: [
                      '✨ 이름·신상정보 추출을 최우선으로 — 字(자)는 본명이 아닌 \'관례 때 받은 이름\'으로 메모에 별도 표기',
                      '✨ 아들/딸 차례 자동 인식 — 二子·三子·四子 등 한자 숫자로 순서를 \'둘째 아들\'처럼 메모에 기록 (장남은 숫자 없이 처음 등장)',
                      '✨ 配(아내) 처가 직계 정리 — 父=장인·祖=처조·曾祖=처증조에 아내 성씨를 붙이고 관직(判官)·품계(通政)는 제거, 同知는 이름(변동지)으로 유지',
                      '✨ 外祖(아내 외조부)는 본관(앞 지역) 제거 후 자체 성씨로 표기 (文化柳承春 → 류승춘, 濟州高 → 고씨)',
                      '✨ 만세력 변환 결과를 영문 키가 아닌 한글(세차·월건·일진·띄 등)로 표시',
                      '✨ [앱 공유] 기능 추가 — 앱 소개·배포처를 공유 시트로 전달',
                      '🛠 [새로고침]이 열려 있던 화면을 모두 닫고 초기(디폴트) 화면으로 복귀하도록 수정',
                      '🛠 [앱 종료]가 화면만 사라지고 백그라운드에 남던 문제 수정 — 프로세스를 완전히 종료',
                      '🛠 한자 필기 인식 획 굵기를 가늘게 조정하여 정밀 입력 개선',
                      '🛠 앱 정보 타이틀(家族歷史記錄 助手)이 한 줄에 표시되도록 수정',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.4.0',
                    date: '2026-06-03',
                    items: [
                      '✨ 인식 후 사람 이름이 아닌 항목(오인식·관직명 등)을 🗑 버튼으로 삭제 — 인물만 남겨 정리',
                      '✨ 女(딸) 인식 정교화 — 사위 이름과 본관(○○人) 분리 추출, 사위 이름이 없고 본관만 있으면 \'이름 미상\'으로 처리, 딸 본인은 가문 성(○씨)',
                      '✨ 出系(출계·양자) 자동 인식 — \'出系 ○○后\'를 특이사항으로 기록 (예: 承勳·炳旭)',
                      '✨ 이름 뒤에 키워드가 붙은 오인식 자동 보정(예: 承勳出 → 承勳), 干支 내부 子 오분리 방지',
                      '✨ 처가(配) 계열 父/祖/曾祖/外祖 추출 안정화(관직명·본관 포함), 忌(연도 미상)·墓(좌향·합폄) 인식 보강',
                      '✨ 한글 표기와 한자음 불일치 시 특이사항 메모(확인요망) — 예: 聖甲(성갑)을 \'성중\'으로 오기한 경우',
                      '✨ 내보내기·인물 목록에 특이사항(出系 등) 표시',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.3.0',
                    date: '2026-06-03',
                    items: [
                      '✨ 配(배우자) 블록의 父/祖/曾祖/外祖를 처가(아내 쪽) 계열로 정확히 귀속 — 장인·처조·처증조·처외조로 분리 표기',
                      '✨ 女(딸) 항목은 사위(남편)로 인식하고, 딸 본인은 이름이 없으므로 아버지(가문) 성을 따라 \'○씨\'로 표기 · 사위 본관은 ○○人에서 추출',
                      '✨ 성씨 미인식 시 한글 성 입력 → [입력] → 한자 후보 칸에서 직접 선택 → 선택한 한글+한자로 성씨 확정 후 전체 자녀에 적용',
                      '✨ 모든 이미지 화면(촬영 확인·결과)에 핀치 줌 적용 — 첨부·촬영한 족보 이미지를 확대하여 읽기 가능',
                      '✨ 干支生/干支卒(예: 壬辰生) 단순 표기 및 忌(기일, 연도 미상)·墓(매장지) 인식 보강',
                      '✨ 내보내기 텍스트를 FamilySearch 입력용 형식으로 정리 — 성/이름/로마자/字/출생/배우자·장인 등 처가 계열/사위/딸=○씨 포함',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.2.0',
                    date: '2026-06-03',
                    items: [
                      '✨ 가계도 전면 개선 — 아버지(중심) 기준으로 자녀를 아래에 선으로 연결, 장인 옆에 장모, 딸 아래 사위·사돈·사돈부인 표시',
                      '✨ 아들 이름은 성|이름 두 칸 + 로마자 두 칸으로 구분 표시, 딸(이름 없음)은 \'○씨\' 한 칸 + 로마자 한 칸 표시 (밑줄 구분은 칸 넓이만큼)',
                      '✨ 자식 이름만 있으면 아버지 성을 상속하여 표기, 족보에 성씨가 없으면 인식 시 수동 입력하여 전체 인물에 동일 적용',
                      '✨ 자녀는 출생연도순(첫째·둘째…) 정렬, 아들/딸 구분 표시',
                      '✨ 세대(世) 기반 출생연도 추정 — 한 세대 약 30년 기준, 추정 어려우면 \'대략 ○○○○\' 표시, 불가하면 공란',
                      '✨ 출생·사망지 미상 시 기본 \'대한민국\' 표기, 한글·로마자 병기',
                      '✨ 인물카드에 성(姓) 분리·장모·사돈부인·世·派·근거 진술(FamilySearch Reason) 항목 추가, 성/로마자 자동 변환 버튼',
                      '✨ 인식 후 인물 추가·수정 가능 — 인물 추가 입력항목 동일, 로마자 자동 변환',
                      '✨ 가계도 박스를 탭하면 해당 인물카드로 이동 (이름→실제 레코드 자동 매칭)',
                      '✨ 내보내기 텍스트에 모든 인물 정보(성·이름·로마자·世·장모·사돈부인·근거 등) 포함 및 칸 구분선 정리',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.1.0',
                    date: '2026-06-03',
                    items: [
                      '🛠 한글 필기 인식 정확도 개선 — 인식 영역에서 테두리 제외, 고해상도 캡처',
                      '🛠 인식 결과·인물카드·한자음 검색·필기 인식 등 모든 화면 하단 잘림 수정 (스크롤·SafeArea 적용)',
                      '✨ 모든 한자 항목을 한자(한글) 병기로 표시 — 배우자·배우자 부친 등 포함',
                      '✨ 이름 로마자 자동 표기 — 한글 이름을 알파벳(로마자)으로 변환 표시',
                      '✨ 인물카드 항목명 정비 — \'조상 신상정보\' / \'인물정보\' / \'출생 사망정보\' / \'가족정보\'',
                      '✨ 출생·사망일을 음력/양력 구분 없이 날짜 하나로 단순 표시',
                      '✨ 한자음 검색 예시를 \'최, 상, 희\' 로 변경, 인식된 예상 한자에 한글 음(여러 음)·뜻 표시',
                      '✨ [인식 버튼] → [결과 확인] 으로 명칭 변경',
                      '✨ 가계도 개선 — 본인·아버지·배우자·장인·자녀·사위·사돈을 관계 이름이 적힌 박스로 트리(선 연결) 표시',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v2.0.0',
                    date: '2026-06-02',
                    items: [
                      '✨ 카메라/갤러리 이미지에서 필요한 부분만 잘라서(영역 선택) 한자 인식 — 불필요한 여백·다른 단 제외로 정확도 향상',
                      '✨ 손으로 한자를 직접 써서 찾는 [필기 인식] 도구 추가 (네이버 한자 입력 방식 참조, 온디바이스)',
                      '✨ [한자 도구] 메뉴 신설 — 한글 이름→한자 후보, 한자음(한글)으로 한자 검색, 필기 인식 통합',
                      '✨ 이름 검색에 한글 입력 + 검색 버튼 추가 — 예) \'최상희\' 입력 시 음절별 한자·한글음 후보 표시',
                      '✨ 만세력에 간지 한글 입력 지원 — 예) \'갑오년\' 입력 시 추정 연도 표시',
                      '✨ 가계도를 한 화면에 보이도록 확대/축소(핀치 줌) 지원',
                      '✨ 족보 추출 정보 확대 — 출생지·매장지·결혼일/장소·자녀·사위(婿)·사돈(査頓) 정보 추출 및 정렬',
                      '✨ 내보내기 텍스트 서식 개선 — 이름·자(字)·배우자를 한글(한자) 병기로 보기 좋게 정렬 + 미리보기',
                      '🛠 [다시 선택] 오류 수정 — 갤러리에서 가져온 경우 무한 로딩되던 문제 해결',
                      '🛠 [직접 입력] 오류 수정 — 빈 인물 카드를 생성·저장해 바로 편집 가능하도록 수정',
                      '✨ [앱 종료] · [새로고침(초기화면)] 기능 추가',
                      '✨ 앱 로고를 FamilySearch 가계도 아이콘 스타일로 변경',
                      '✨ 전체 UI/디자인을 최신 트렌드(모던 한지·먹 테마, 둥근 모서리 카드)로 리프레시',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.6',
                    date: '2026-02-18',
                    items: [
                      '🛠 [한자 인식 시작]에서 강제 종료되던 진짜 원인 해결 — 한자(중국어) 인식 모델이 APK 에 들어있지 않았음. ML Kit Flutter 플러그인은 한자 모듈을 compileOnly(=컴파일만, APK 미포함)로만 선언하므로, 인식을 실행하는 순간 없는 네이티브 코드를 호출해 강제 종료(Dart try/catch 로 잡히지 않는 네이티브 크래시)가 발생했음',
                      '🛠 com.google.mlkit:text-recognition-chinese:16.0.1 (번들 모델)을 앱 빌드에 implementation 으로 직접 추가 — 한자 OCR 모델·네이티브 라이브러리를 APK 에 포함하여 완전 오프라인·온디바이스로 동작 (Google Play 서비스 모델 다운로드 불필요)',
                      '✅ 빌드된 APK 안에 한자 인식 모델 자산이 실제로 포함됐는지 직접 확인 + 네이티브 라이브러리 16KB 정렬 재확인 후 배포',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.5',
                    date: '2026-02-05',
                    items: [
                      '🛠 [한자 인식 시작]에서 강제 종료되던 네이티브 크래시 해결 — 근본 원인은 Android 15 / 16KB 메모리 페이지 단말에서 구버전 ML Kit 네이티브 라이브러리(.so)의 정렬 불일치(dlopen 실패)였음',
                      '🛠 ML Kit Text Recognition 플러그인을 16.0.1(16KB 페이지 정렬 빌드)로 업그레이드 — libmlkit_google_ocr_pipeline.so LOAD 정렬 0x4000(16KB) 확인',
                      '🛠 빌드 도구 현대화: Flutter 3.41 · AGP 8.7 · Gradle 8.11 · compileSdk/targetSdk 35 · NDK 27 — APK 내 모든 .so 16KB 정렬·비압축 저장(zipalign -P 16 통과)',
                      '✅ 실제 릴리즈 APK 빌드 시뮬레이션 완료 후 검증 배포 — 정적 분석 무오류 + 단위 테스트 6건 통과 + 네이티브 라이브러리 16KB 정렬 직접 확인',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.4',
                    date: '2026-01-20',
                    items: [
                      '🛠 사진 업로드 흐름 재설계 — 가져온 사진은 \'먼저 미리보기\'만 하고, [한자 인식 시작]을 누를 때만 인식 실행 (불러오기 단계 강제 종료 원천 차단)',
                      '🛠 네이티브 라이브러리 비압축 패키징(useLegacyPackaging) 적용 — ML Kit 로딩 시 네이티브 크래시 방지',
                      '🛠 AndroidManifest 에 extractNativeLibs=true, largeHeap 적용으로 메모리/네이티브 안정성 강화',
                      '🛠 인식 실패 시에도 [직접 입력] 경로 제공 — 막다른 길 없이 계속 작업 가능',
                      '✅ 빌드 전 정적 분석(flutter analyze) 무오류 + 단위 테스트 6건 전체 통과 검증 후 배포',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.3',
                    date: '2026-01-08',
                    items: [
                      '🛠 특정 사진 업로드 시 강제 종료(네이티브 크래시) 해결',
                      '🛠 OCR 전 이미지를 표준 JPEG 로 재인코딩(디코더 크래시 방지)',
                      '🛠 EXIF 회전 자동 보정 + 안전한 크기로 정규화',
                      '🛠 앱 전역 오류 핸들러 추가 — 예기치 못한 오류에도 앱 유지',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.2',
                    date: '2025-12-22',
                    items: [
                      '🔧 갤러리에서 큰 사진 업로드 시 강제 종료(크래시) 수정',
                      '🔧 업로드 이미지 자동 축소(최대 2400px)로 메모리 부족 방지',
                      '🔧 OCR/분석 전 구간 예외 처리 — 오류 시 안내 후 복귀',
                      '🔧 미리보기 이미지 메모리 캐시 제한(cacheWidth)',
                      '🔧 ML Kit 텍스트 인식 의존성 보정 (ica → ocr)',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.1',
                    date: '2025-12-05',
                    items: [
                      '✨ 작동 모드 선택 기능 추가 — 추출 전용 ↔ FamilySearch 연동',
                      '✨ 설정 화면에 FamilySearch 연동 On/Off 토글 추가 (기본 꺼짐)',
                      '✨ FamilySearch Client ID 를 앱 설정에서 직접 입력·저장 (SQLite)',
                      '🔧 연동을 끄면 완전한 추출 전용 모드로 동작 (로그인 불필요)',
                      '🔧 내보내기 화면이 연동 설정 상태를 반영하도록 정리',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: 'v1.0.0',
                    date: '2025-11-15',
                    items: [
                      '✨ 첫 릴리즈',
                      '✨ 카메라/갤러리 입력 + ML Kit 한자 OCR (온디바이스)',
                      '✨ 족보 표준 표기 파서 (子/女/字/號/配/墓/生/卒)',
                      '✨ Unihan 기반 한자→한글 음 사전 8,528자 내장',
                      '✨ 만세력 변환 + 干支(간지) → 연도 추정',
                      '✨ 인물 카드 (FamilySearch 호환 항목)',
                      '✨ 가계도(家系圖) 세대별 시각화',
                      '✨ OCR 후보 한자 수정 위젯 (己/已/巳, 戊/戌 등 혼동 한자 대안)',
                      '✨ SQLite 로컬 영속화',
                      '✨ GEDCOM 5.5.1 내보내기 / 텍스트 공유',
                      '✨ FamilySearch.org OAuth 2.0 직접 동기화 (선택)',
                      '✨ 전통 한지·먹 테마 + Noto Serif KR',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: '빌드 트러블슈팅 기록 (참고)',
                    date: '2025-11-10',
                    items: [
                      '🔧 Java 21 / Gradle 호환 이슈 (major version 65) → Gradle 8.5 + JDK 17 으로 해결',
                      '🔧 단일 ABI(arm64-v8a) 빌드로 APK 크기·디스크 절감',
                      '🔧 Unihan kHangul 누락 한자 보강(尚 등 80자 추가)',
                      '🔧 세로쓰기 OCR 블록 정렬: 우→좌, 상→하 순서로 재배치',
                      '🔧 干支 60갑자 주기 → 출생연도와의 정합성 검증 추가',
                      '🔧 image_cropper 의존성 검토 및 빌드 경량화',
                    ],
                  ),
                  Divider(),
                  _Hist(
                    ver: '향후 계획 (Roadmap)',
                    date: '예정',
                    items: [
                      '🔮 필사본/초서 OCR 정확도 개선 (별도 학습 모델 검토)',
                      '🔮 가계도 PDF 인쇄 및 공유',
                      '🔮 묘비 사진 전용 OCR 모드',
                      '🔮 음력↔양력 일괄 변환 (전체 인물)',
                      '🔮 FamilySearch 양방향 동기화 (가져오기 + 내보내기)',
                      '🔮 다국어 UI (영어/일본어/중국어)',
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // ─── 참조 ───────────────────
          const _Section(title: '참조 자료'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.link, color: HanjiColors.cheong),
                  title: const Text('FamilySearch Korea'),
                  subtitle: const Text('https://www.familysearch.org/ko/korea/'),
                  trailing: const Icon(Icons.copy, size: 18),
                  onTap: () => _copy(context, 'https://www.familysearch.org/ko/korea/'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.link, color: HanjiColors.cheong),
                  title: const Text('FamilySearch Developer Portal'),
                  subtitle: const Text('https://www.familysearch.org/developers'),
                  trailing: const Icon(Icons.copy, size: 18),
                  onTap: () => _copy(context, 'https://www.familysearch.org/developers'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.link, color: HanjiColors.cheong),
                  title: const Text('Unicode Unihan Database'),
                  subtitle: const Text('https://www.unicode.org/charts/unihan.html'),
                  trailing: const Icon(Icons.copy, size: 18),
                  onTap: () => _copy(context, 'https://www.unicode.org/charts/unihan.html'),
                ),
              ],
            ),
          ),

          const SizedBox(height: 32),

          // ─── 라이센스 ───────────────────
          const _Section(title: '라이센스'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '본 앱은 가족역사사업 지원 목적의 비상업적 프로젝트입니다.\n\n'
              '• Unihan Database: © Unicode, Inc. (Unicode License)\n'
              '• Google ML Kit: Apache License 2.0\n'
              '• PaddleOCR PP-OCRv6·PP-OCRv5 Korean 모델: Apache License 2.0\n'
              '• OpenCC 이체자 표: Apache License 2.0\n'
              '• ONNX Runtime: MIT License\n'
              '• Flutter / Dart: BSD 3-Clause\n'
              '• lunar (만세력): MIT\n'
              '• Noto Serif KR: SIL Open Font License\n\n'
              '© 2026 Peter S. Choi. All rights reserved.',
              style: TextStyle(height: 1.7, fontSize: 12, color: HanjiColors.mukSoft),
            ),
          ),
          const SizedBox(height: 24),
        ],
      )),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  const _Section({required this.title});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 12),
      child: Row(children: [
        Container(width: 4, height: 18, color: HanjiColors.ju),
        const SizedBox(width: 8),
        Expanded(child: Text(title,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: HanjiColors.muk,
                letterSpacing: 1))),
      ]),
    );
  }
}

class _KV extends StatelessWidget {
  final String k, v;
  const _KV(this.k, this.v);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 110,
            child: Text(k,
                style: const TextStyle(
                    color: HanjiColors.ju, fontWeight: FontWeight.bold, fontSize: 13))),
        Expanded(child: Text(v, style: const TextStyle(fontSize: 13, height: 1.5))),
      ]),
    );
  }
}

class _Hist extends StatelessWidget {
  final String ver, date;
  final List<String> items;
  const _Hist({required this.ver, required this.date, required this.items});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, runSpacing: 4, children: [
            Text(ver,
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: HanjiColors.muk,
                    fontSize: 15)),
            Text('· $date',
                style: const TextStyle(color: HanjiColors.mukSoft, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          ...items.map((s) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(s, style: const TextStyle(fontSize: 13, height: 1.4)),
              )),
        ],
      ),
    );
  }
}
