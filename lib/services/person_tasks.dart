import '../models/person.dart';
import 'review_queue.dart';

/// v3.3 — 할 일 목록과 중복 후보 찾기 (기기 안에서만 계산).
///
/// 원칙(족보 번역 규칙과 동일):
/// - 확실하지 않은 것은 단정하지 않는다. 중복 후보는 "후보"로만 보여 주고
///   자동으로 병합하거나 지우지 않는다. 병합 여부는 사람이 원본을 보고 정한다.
/// - 없는 정보를 추측으로 채우지 않는다. 비어 있는 항목은 할 일로만 알린다.

enum PersonTaskKind {
  reviewFlag, // 확인 필요 사유가 남아 있음
  missingName, // 이름이 비어 있음
  missingHangul, // 한자는 있으나 한글 음이 비어 있음
  missingSega, // 세(世) 표기가 없음
  missingBirth, // 출생 기록이 없음
  missingSource, // 출처(원문·사진)가 없음
}

class PersonTask {
  final PersonTaskKind kind;
  final String personId;
  final String personLabel;
  final String title;
  final String detail;

  /// 작을수록 먼저 볼 일.
  final int priority;

  const PersonTask({
    required this.kind,
    required this.personId,
    required this.personLabel,
    required this.title,
    required this.detail,
    required this.priority,
  });
}

class DuplicateCandidate {
  final Person a;
  final Person b;

  /// 왜 같은 인물일 수 있는지, 사람이 확인할 근거 목록.
  final List<String> reasons;

  /// 근거가 많을수록 큰 값. 정렬용일 뿐, 동일 인물이라는 단정이 아니다.
  final int score;

  const DuplicateCandidate({
    required this.a,
    required this.b,
    required this.reasons,
    required this.score,
  });
}

String personLabel(Person p) {
  final hangul = p.nameHangul.trim();
  final hanja = p.nameHanja.trim();
  if (hangul.isNotEmpty && hanja.isNotEmpty) return '$hangul ($hanja)';
  if (hangul.isNotEmpty) return hangul;
  if (hanja.isNotEmpty) return hanja;
  return p.displayName.trim().isEmpty ? '이름 미상' : p.displayName;
}

bool _blank(String? s) => s == null || s.trim().isEmpty;

const _coveredBelow = {
  'missing_name', 'unnamed_female', 'generated_label', 'no_generation',
  'no_source', 'edited',
};

/// 인물 목록에서 할 일을 뽑아 우선순위 순으로 돌려준다.
List<PersonTask> buildPersonTasks(List<Person> persons) {
  final tasks = <PersonTask>[];
  for (final p in persons) {
    final label = personLabel(p);
    for (final flag in p.reviewFlags) {
      tasks.add(PersonTask(
        kind: PersonTaskKind.reviewFlag,
        personId: p.id,
        personLabel: label,
        title: '확인 필요: $flag',
        detail: '원본 족보와 대조해 확인하세요. 확실해지기 전에는 비워 둡니다.',
        priority: 0,
      ));
    }
    // 원문에서 다시 찾은 확인 사유. 사람이 검수를 끝낸 인물에는 띄우지 않고,
    // 아래에서 따로 다루는 빈 항목은 겹쳐 넣지 않는다.
    if (p.reviewStatus != Person.reviewReviewed) {
      for (final flag in ReviewQueue.flagsFor(p, persons)) {
        if (_coveredBelow.contains(flag.kind)) continue;
        tasks.add(PersonTask(
          kind: PersonTaskKind.reviewFlag,
          personId: p.id,
          personLabel: label,
          title: '확인 필요',
          detail: flag.message,
          priority: 0,
        ));
      }
    }
    // 이름을 적지 않은 딸은 족보의 정상 표기다. 이름을 채우라고 요구하지 않는다.
    if (p.nameHanja.trim().isEmpty && p.nameHangul.trim().isEmpty) {
      if (p.gender == 'F' || (p.generatedName ?? '').trim().isNotEmpty) {
        // 할 일로 만들지 않는다.
      } else {
      tasks.add(PersonTask(
        kind: PersonTaskKind.missingName,
        personId: p.id,
        personLabel: label,
        title: '이름이 비어 있음',
        detail: '원본에서 이름을 확인해 입력하세요.',
        priority: 1,
      ));
      }
    } else if (p.nameHanja.trim().isNotEmpty && p.nameHangul.trim().isEmpty) {
      tasks.add(PersonTask(
        kind: PersonTaskKind.missingHangul,
        personId: p.id,
        personLabel: label,
        title: '한글 음이 비어 있음',
        detail: '사전에 없는 한자일 수 있습니다. 음을 지어내지 말고 확인 후 입력하세요.',
        priority: 1,
      ));
    }
    if (p.sega == null) {
      tasks.add(PersonTask(
        kind: PersonTaskKind.missingSega,
        personId: p.id,
        personLabel: label,
        title: '세(世) 표기 없음',
        detail: '명시된 ○○世 표기가 있을 때만 입력하세요. 추정으로 채우지 않습니다.',
        priority: 2,
      ));
    }
    if (_blank(p.birthDateLunar) && _blank(p.birthDateSolar)) {
      tasks.add(PersonTask(
        kind: PersonTaskKind.missingBirth,
        personId: p.id,
        personLabel: label,
        title: '출생 기록 없음',
        detail: '족보에 생(生) 표기가 있는지 확인하세요.',
        priority: 3,
      ));
    }
    if (_blank(p.rawText) && _blank(p.sourceImagePath)) {
      tasks.add(PersonTask(
        kind: PersonTaskKind.missingSource,
        personId: p.id,
        personLabel: label,
        title: '출처 기록 없음',
        detail: '어느 족보·사진에서 읽었는지 메모나 원문을 남기면 나중에 대조하기 쉽습니다.',
        priority: 4,
      ));
    }
  }
  tasks.sort((x, y) {
    final byPriority = x.priority.compareTo(y.priority);
    if (byPriority != 0) return byPriority;
    return x.personLabel.compareTo(y.personLabel);
  });
  return tasks;
}

String _norm(String? s) => (s ?? '').replaceAll(RegExp(r'\s+'), '').trim();

/// 같은 인물일 수 있는 쌍을 근거와 함께 찾는다. 자동 병합은 하지 않는다.
///
/// 이름만 같다고 후보로 올리지 않는다(동명이인이 흔하다). 이름이 같고
/// 세대·출생·배우자·아버지 중 하나 이상이 함께 같을 때만 후보로 올린다.
List<DuplicateCandidate> findDuplicateCandidates(List<Person> persons) {
  final result = <DuplicateCandidate>[];
  for (var i = 0; i < persons.length; i++) {
    for (var j = i + 1; j < persons.length; j++) {
      final a = persons[i];
      final b = persons[j];
      if (a.id == b.id) continue;

      final reasons = <String>[];
      var score = 0;

      final hanjaA = _norm(a.nameHanja);
      final hanjaB = _norm(b.nameHanja);
      final hangulA = _norm(a.nameHangul);
      final hangulB = _norm(b.nameHangul);
      final sameHanja = hanjaA.isNotEmpty && hanjaA == hanjaB;
      final sameHangul = hangulA.isNotEmpty && hangulA == hangulB;
      if (!sameHanja && !sameHangul) continue;
      if (sameHanja) {
        reasons.add('한자 이름 같음: $hanjaA');
        score += 2;
      }
      if (sameHangul) {
        reasons.add('한글 이름 같음: $hangulA');
        score += 1;
      }

      var sharedFact = false;
      if (a.sega != null && a.sega == b.sega) {
        reasons.add('같은 세(世): ${a.sega}세');
        score += 2;
        sharedFact = true;
      }
      final birthA = _norm(a.birthDateLunar).isNotEmpty
          ? _norm(a.birthDateLunar)
          : _norm(a.birthDateSolar);
      final birthB = _norm(b.birthDateLunar).isNotEmpty
          ? _norm(b.birthDateLunar)
          : _norm(b.birthDateSolar);
      if (birthA.isNotEmpty && birthA == birthB) {
        reasons.add('출생 표기 같음: $birthA');
        score += 3;
        sharedFact = true;
      }
      final spouseA = _norm(a.spouseHanja);
      final spouseB = _norm(b.spouseHanja);
      if (spouseA.isNotEmpty && spouseA == spouseB) {
        reasons.add('배우자 한자 같음: $spouseA');
        score += 3;
        sharedFact = true;
      }
      if (!_blank(a.fatherId) && a.fatherId == b.fatherId) {
        reasons.add('아버지 기록이 같음');
        score += 2;
        sharedFact = true;
      }
      // 이름만 같은 경우는 동명이인일 수 있어 후보로 올리지 않는다.
      if (!sharedFact) continue;

      result.add(DuplicateCandidate(a: a, b: b, reasons: reasons, score: score));
    }
  }
  result.sort((x, y) => y.score.compareTo(x.score));
  return result;
}
