import '../models/person.dart';
import 'jokbo_reading.dart';

/// 사람이 확인해야 할 근거. 점수나 확률을 만들지 않고, 실제로 관찰된
/// 조건(이름 누락, 판독 경로 간 불일치, 수정 이력, 관계 미연결 등)만 표시한다.
class ReviewFlag {
  final String kind;
  final String message;
  const ReviewFlag(this.kind, this.message);
  @override
  String toString() => message;
}

class ReviewSummary {
  final int total;
  final int reviewed;
  final int uncertain;
  final int needsAttention;
  const ReviewSummary({required this.total, required this.reviewed,
      required this.uncertain, required this.needsAttention});

  /// 화면 표시용. 분모를 항상 함께 보여 준다.
  String get label => '검수 완료 $reviewed/$total명 · 불명확 $uncertain/$total명'
      ' · 확인 필요 $needsAttention/$total명';
}

class ReviewQueue {
  static const _comparisonMarker = '\n[OCR 비교 결과 · 전체/세로 열]\n';
  static final _adoption = RegExp(r'出系|出后|出後|系子|繼子|继子|養子|养子|入系|爲後|為後');
  static final _continuation = RegExp(r'見上|見下|未單|下續|續載|見後|見次|下見|續見|續於|接下|移錄');
  static final _noHeir = RegExp(r'[無无]\s*[后後嗣子]|絶\s*嗣');
  static final _remarried = RegExp(r'(?:繼|継|再|後|續|三)\s*配');
  static final _space = RegExp(r'\s+');

  /// 한 인물에 대한 검수 근거 목록. [rawText]는 OCR 화면 전체 원문이다.
  /// 비교 판독 구획이 없으면 불일치를 판정하지 않는다.
  static List<ReviewFlag> flagsFor(Person person, List<Person> batch,
      {String rawText = ''}) {
    final flags = <ReviewFlag>[];
    final name = person.nameHanja.replaceAll(_space, '');
    final hangul = person.nameHangul.trim();
    final hasName = name.isNotEmpty || hangul.isNotEmpty;
    if (person.reviewStatus == Person.reviewUncertain) {
      flags.add(const ReviewFlag('uncertain', '사람이 불명확으로 표시함'));
    }
    if (!hasName) {
      if (person.gender == 'F') {
        flags.add(const ReviewFlag('unnamed_female',
            '개인 이름 없음 — 원문에 이름이 없는지 확인 (임의 작명 금지)'));
      } else if ((person.generatedName ?? '').trim().isNotEmpty) {
        flags.add(const ReviewFlag('generated_label',
            '생성 표시명만 있음 — 원문 개인 이름 아님'));
      } else {
        flags.add(const ReviewFlag('missing_name', '이름 판독 없음'));
      }
    }
    if (person.nameEditedFromOcr) {
      flags.add(ReviewFlag('edited',
          'OCR 판독 「${person.ocrNameHanja!.trim()}」에서 수정됨 — 원본과 대조'));
    }
    if (name.isNotEmpty) {
      final parts = rawText.split(_comparisonMarker);
      if (parts.length > 1) {
        final others = parts.skip(1).map((p) => p.replaceAll(_space, ''));
        final ocrName = (person.ocrNameHanja ?? name).replaceAll(_space, '');
        if (!others.any((text) => text.contains(ocrName))) {
          flags.add(const ReviewFlag('path_disagreement',
              '다른 판독 경로(전체/세로 열) 결과에 같은 이름이 없음'));
        }
      }
    }
    if (person.sega == null) {
      flags.add(const ReviewFlag('no_generation', '세대(世) 미확인'));
    }
    final source = '${person.rawText ?? ''} ${person.note ?? ''}';
    if (_adoption.hasMatch(source)) {
      flags.add(const ReviewFlag('adoption',
          '양자·출계 표기 — 생부·양부 관계를 사람이 확인'));
    }
    if (_continuation.hasMatch(source)) {
      flags.add(const ReviewFlag('continuation',
          '다른 페이지 이어짐 표기 — 이어지는 기록 확인'));
    }
    if (_noHeir.hasMatch(source)) {
      flags.add(const ReviewFlag('no_heir',
          '무후(無后) 표기 — 자녀 없음으로 단정하지 말고 원문 확인'));
    }
    if (_remarried.hasMatch(source)) {
      flags.add(const ReviewFlag('remarriage',
          '재혼 배우자 표기(繼配·再配 등) — 배우자별 기록을 원문으로 구분'));
    }
    if (RegExp(r'[□■]').hasMatch(source)) {
      flags.add(const ReviewFlag('unread_glyph', '읽지 못한 글자(□) 있음 — 원본 사진 확인'));
    }
    // 두 글자 이름의 같은 글자 반복과 네 글자 이상 사위 이름은 OCR이 글자를
    // 겹쳐 읽었거나 두 사람을 합친 경우가 많다. 지우지 않고 확인만 요청한다.
    final spouse = (person.spouseHanja ?? '').replaceAll(_space, '');
    if (RegExp(r'(.)\1').hasMatch(name)) {
      flags.add(const ReviewFlag('repeated_glyph', '이름에 같은 글자가 이어짐 — 중복 판독인지 확인'));
    }
    if (person.gender == 'F' && spouse.length >= 4 &&
        !RegExp(r'^(?:南宮|諸葛|皇甫|鮮于|司空|西門|東方)').hasMatch(spouse)) {
      flags.add(const ReviewFlag('merged_name', '남편 이름이 네 글자 이상 — 두 사람이 합쳐졌는지 확인'));
    }
    final facing = RegExp(r'.\s*坐\s*.\s*向')
        .firstMatch('${person.burialPlace ?? ''} ${person.burialOrientation ?? ''}')?.group(0);
    if (facing != null && JokboReading.orientation(facing) == null) {
      flags.add(ReviewFlag('orientation',
          '좌향 「${facing.replaceAll(_space, '')}」이 마주 보는 방향이 아님 — 두 글자 판독 확인'));
    }
    // A stem followed by a branch of the other parity (甲丑) is not a real
    // sexagenary year: one of the two glyphs was very likely misread.
    for (final date in [person.birthDateLunar, person.deathDateLunar,
        person.spouseBirth, person.spouseDeath]) {
      final text = (date ?? '').replaceAll(_space, '');
      if (text.length >= 2 && '甲乙丙丁戊己庚辛壬癸'.contains(text[0]) &&
          '子丑寅卯辰巳午未申酉戌亥'.contains(text[1]) &&
          JokboReading.ganzhiYear(text) == null) {
        flags.add(ReviewFlag('invalid_ganzhi',
            '있을 수 없는 간지 ${text.substring(0, 2)} — 두 글자 중 하나의 판독 확인'));
        break;
      }
    }
    if ((person.rawText ?? '').trim().isEmpty) {
      flags.add(const ReviewFlag('no_source', '원문 근거 없음 — 직접 입력 내용 확인'));
    }
    final generations = batch.map((p) => p.sega).whereType<int>();
    if (person.sega != null && generations.isNotEmpty &&
        person.sega! > generations.reduce((a, b) => a < b ? a : b) &&
        person.fatherId == null && person.motherId == null) {
      flags.add(const ReviewFlag('no_parent', '윗세대가 있는데 부모 미연결'));
    }
    return flags;
  }

  static ReviewSummary summarize(List<Person> persons, {String rawText = ''}) {
    var reviewed = 0, uncertain = 0, attention = 0;
    for (final person in persons) {
      if (person.reviewStatus == Person.reviewReviewed) reviewed++;
      if (person.reviewStatus == Person.reviewUncertain) uncertain++;
      if (person.reviewStatus != Person.reviewReviewed &&
          flagsFor(person, persons, rawText: rawText).isNotEmpty) {
        attention++;
      }
    }
    return ReviewSummary(total: persons.length, reviewed: reviewed,
        uncertain: uncertain, needsAttention: attention);
  }

  /// 확인 필요 인물을 앞에 두되 같은 그룹 안에서는 원래 순서를 유지한다.
  static List<Person> attentionFirst(List<Person> persons, {String rawText = ''}) {
    final needs = <Person>[], rest = <Person>[];
    for (final person in persons) {
      (person.reviewStatus != Person.reviewReviewed &&
              flagsFor(person, persons, rawText: rawText).isNotEmpty
          ? needs : rest).add(person);
    }
    return [...needs, ...rest];
  }

  /// 상태 변경. 'reviewed' 또는 'uncertain'일 때 시각을 기록한다.
  static void mark(Person person, String status, {DateTime? at}) {
    if (!Person.reviewStatuses.contains(status)) {
      throw ArgumentError('알 수 없는 검수 상태: $status');
    }
    person.reviewStatus = status;
    person.reviewedAt = status == Person.reviewUnreviewed ? null : (at ?? DateTime.now());
  }

  /// OCR에서 만든 후보에만 원래 판독을 기록한다. 이미 있으면 바꾸지 않는다.
  static void recordOcrReading(Person person) {
    if (person.ocrNameHanja != null || person.id.startsWith('manual_')) return;
    final name = person.nameHanja.trim();
    if (name.isNotEmpty) person.ocrNameHanja = name;
  }
}
