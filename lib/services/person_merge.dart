import '../models/person.dart';

/// v3.5 — 중복 후보를 사람이 확인한 뒤 합치는 순수 계산 서비스.
///
/// 원칙(족보 번역 규칙과 동일):
/// - 자동으로 합치지 않는다. 이 서비스는 화면에서 사람이 "합치기"를
///   확인한 뒤에만 호출된다.
/// - 두 기록의 값이 서로 다르면 어느 쪽이 맞는지 추측하지 않는다.
///   남길 기록(keep)의 값을 유지하고, 다른 쪽 값은 메모와 확인 필요
///   사유에 그대로 남겨 원본 대조를 하게 한다.
/// - 원문(rawText)과 메모는 버리지 않고 이어 붙인다.
/// - 다른 인물이 지워질 기록(remove)을 가리키던 관계는 남길 기록으로
///   옮긴다. 자기 자신을 가리키는 관계는 만들지 않는다.

class MergeResult {
  /// 합쳐진 인물(keep의 id 유지).
  final Person merged;

  /// 관계가 옮겨져 함께 저장해야 하는 다른 인물들.
  final List<Person> updatedOthers;

  /// 값이 서로 달라 사람이 확인해야 하는 항목 설명 목록.
  final List<String> conflicts;

  const MergeResult({
    required this.merged,
    required this.updatedOthers,
    required this.conflicts,
  });
}

bool _blank(String? s) => s == null || s.trim().isEmpty;

Person _clone(Person p) => Person.fromMap(Map<String, dynamic>.from(p.toMap()));

/// [keep] 기록을 남기고 [remove] 기록을 합친다.
///
/// [all]은 현재 저장된 전체 인물 목록으로, remove를 가리키는 관계를
/// keep으로 옮기는 데 쓴다. 입력 인물들은 바꾸지 않는다.
MergeResult mergePersons({
  required Person keep,
  required Person remove,
  required List<Person> all,
}) {
  final merged = _clone(keep);
  final conflicts = <String>[];

  String? pick(String label, String? keepValue, String? removeValue) {
    if (_blank(keepValue)) return _blank(removeValue) ? keepValue : removeValue;
    if (_blank(removeValue) || keepValue!.trim() == removeValue!.trim()) {
      return keepValue;
    }
    conflicts.add('$label: "${keepValue.trim()}" ↔ "${removeValue.trim()}"');
    return keepValue;
  }

  String pickRequired(String label, String keepValue, String removeValue) =>
      pick(label, keepValue, removeValue) ?? '';

  merged.nameHanja =
      pickRequired('이름 한자', keep.nameHanja, remove.nameHanja);
  merged.nameHangul =
      pickRequired('이름 한글', keep.nameHangul, remove.nameHangul);
  merged.nameRoman =
      pickRequired('이름 로마자', keep.nameRoman, remove.nameRoman);
  merged.surnameHanja = pick('성 한자', keep.surnameHanja, remove.surnameHanja);
  merged.surnameHangul =
      pick('성 한글', keep.surnameHangul, remove.surnameHangul);
  merged.ja = pick('자(字)', keep.ja, remove.ja);
  merged.ho = pick('호(號)', keep.ho, remove.ho);
  merged.siho = pick('시호(諡號)', keep.siho, remove.siho);
  merged.bongwan = pick('본관', keep.bongwan, remove.bongwan);
  merged.pa = pick('파(派)', keep.pa, remove.pa);
  if (merged.sega == null) {
    merged.sega = remove.sega;
  } else if (remove.sega != null && remove.sega != merged.sega) {
    conflicts.add('세(世): ${merged.sega}세 ↔ ${remove.sega}세');
  }
  if (merged.gender == 'U' && remove.gender != 'U') {
    merged.gender = remove.gender;
  } else if (merged.gender != 'U' &&
      remove.gender != 'U' &&
      merged.gender != remove.gender) {
    conflicts.add('성별: ${merged.gender} ↔ ${remove.gender}');
  }

  merged.birthDateLunar =
      pick('출생 음력 표기', keep.birthDateLunar, remove.birthDateLunar);
  merged.birthDateSolar =
      pick('출생 양력 표기', keep.birthDateSolar, remove.birthDateSolar);
  merged.birthPlace = pick('출생지', keep.birthPlace, remove.birthPlace);
  merged.marriageDate = pick('결혼일', keep.marriageDate, remove.marriageDate);
  merged.marriagePlace =
      pick('결혼 장소', keep.marriagePlace, remove.marriagePlace);
  merged.spouseHanja = pick('배우자 한자', keep.spouseHanja, remove.spouseHanja);
  merged.spouseHangul =
      pick('배우자 한글', keep.spouseHangul, remove.spouseHangul);
  merged.spouseFather = pick('장인', keep.spouseFather, remove.spouseFather);
  merged.spouseMother = pick('장모', keep.spouseMother, remove.spouseMother);
  merged.spouseBongwan =
      pick('배우자 본관', keep.spouseBongwan, remove.spouseBongwan);
  merged.spouseGrandfather =
      pick('처조', keep.spouseGrandfather, remove.spouseGrandfather);
  merged.spouseGreatGrandfather = pick(
      '처증조', keep.spouseGreatGrandfather, remove.spouseGreatGrandfather);
  merged.spouseMaternalGrandfather = pick(
      '처외조', keep.spouseMaternalGrandfather, remove.spouseMaternalGrandfather);
  merged.spouseBirth =
      pick('배우자 출생', keep.spouseBirth, remove.spouseBirth);
  merged.spouseDeath =
      pick('배우자 사망', keep.spouseDeath, remove.spouseDeath);
  merged.deathDateLunar =
      pick('사망 음력 표기', keep.deathDateLunar, remove.deathDateLunar);
  merged.deathDateSolar =
      pick('사망 양력 표기', keep.deathDateSolar, remove.deathDateSolar);
  merged.deathPlace = pick('사망지', keep.deathPlace, remove.deathPlace);
  merged.burialPlace = pick('묘 위치', keep.burialPlace, remove.burialPlace);
  merged.burialOrientation =
      pick('좌향', keep.burialOrientation, remove.burialOrientation);
  merged.fatherId = pick('아버지 기록', keep.fatherId, remove.fatherId);
  merged.motherId = pick('어머니 기록', keep.motherId, remove.motherId);
  merged.childrenNote = pick('자녀 메모', keep.childrenNote, remove.childrenNote);
  merged.sonsInLawNote =
      pick('사위 메모', keep.sonsInLawNote, remove.sonsInLawNote);
  merged.inLawsNote = pick('사돈 메모', keep.inLawsNote, remove.inLawsNote);
  merged.inLawsSpouseNote =
      pick('사돈부인 메모', keep.inLawsSpouseNote, remove.inLawsSpouseNote);
  merged.reasonStatement =
      pick('근거 진술', keep.reasonStatement, remove.reasonStatement);
  merged.relation = pick('관계', keep.relation, remove.relation);
  merged.sourceImagePath =
      pick('출처 사진', keep.sourceImagePath, remove.sourceImagePath);

  merged.generatedName =
      _blank(keep.generatedName) ? remove.generatedName : keep.generatedName;
  if (_blank(merged.sourceDocumentPath) && !_blank(remove.sourceDocumentPath)) {
    merged.sourceDocumentPath = remove.sourceDocumentPath;
    merged.sourcePageNumber = remove.sourcePageNumber;
  } else if (!_blank(remove.sourceDocumentPath) &&
      (merged.sourceDocumentPath != remove.sourceDocumentPath ||
          merged.sourcePageNumber != remove.sourcePageNumber)) {
    conflicts.add('출처 문서: "${remove.sourceDocumentPath}" '
        '${remove.sourcePageNumber ?? ''}쪽에도 기록 있음');
  }
  merged.ocrNameHanja = pick('OCR 원래 판독', keep.ocrNameHanja, remove.ocrNameHanja);

  List<String> union(List<String> a, List<String> b) {
    final out = <String>[];
    for (final id in [...a, ...b]) {
      if (id == merged.id || id == remove.id) continue;
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  merged.childrenIds = union(keep.childrenIds, remove.childrenIds);
  merged.sonsInLawIds = union(keep.sonsInLawIds, remove.sonsInLawIds);
  merged.inLawsIds = union(keep.inLawsIds, remove.inLawsIds);
  if (merged.fatherId == merged.id || merged.fatherId == remove.id) {
    merged.fatherId = null;
    conflicts.add('아버지 기록이 본인을 가리켜 비워 둠 — 원문 확인');
  }
  if (merged.motherId == merged.id || merged.motherId == remove.id) {
    merged.motherId = null;
    conflicts.add('어머니 기록이 본인을 가리켜 비워 둠 — 원문 확인');
  }

  // 원문과 메모는 버리지 않는다.
  final rawParts = <String>[
    if (!_blank(keep.rawText)) keep.rawText!.trim(),
    if (!_blank(remove.rawText) &&
        remove.rawText!.trim() != (keep.rawText ?? '').trim())
      remove.rawText!.trim(),
  ];
  merged.rawText = rawParts.isEmpty ? null : rawParts.join('\n---\n');

  final noteParts = <String>[
    if (!_blank(keep.note)) keep.note!.trim(),
    if (!_blank(remove.note) &&
        remove.note!.trim() != (keep.note ?? '').trim())
      remove.note!.trim(),
    '중복 기록 합침: ${remove.id} 기록을 이 기록에 합침(사람 확인 후 실행)',
    if (conflicts.isNotEmpty)
      '합치기 충돌(원본 확인): ${conflicts.join(' / ')}',
  ];
  merged.note = noteParts.join(' / ');

  merged.reviewFlags = <String>{
    ...keep.reviewFlags,
    ...remove.reviewFlags,
    if (conflicts.isNotEmpty) '중복 합치기 충돌 확인 필요',
  }.toList();
  // 서로 다른 값이 남으면 앞선 검수 완료 표시는 더 이상 맞지 않는다.
  if (conflicts.isNotEmpty) {
    merged.reviewStatus = Person.reviewUncertain;
    merged.reviewedAt = null;
  }
  merged.createdAt =
      keep.createdAt.isBefore(remove.createdAt) ? keep.createdAt : remove.createdAt;
  merged.updatedAt = DateTime.now();

  // 다른 인물이 remove를 가리키던 관계를 keep으로 옮긴다.
  final updatedOthers = <Person>[];
  for (final other in all) {
    if (other.id == keep.id || other.id == remove.id) continue;
    final copy = _clone(other);
    var changed = false;
    if (copy.fatherId == remove.id) {
      copy.fatherId = keep.id;
      changed = true;
    }
    if (copy.motherId == remove.id) {
      copy.motherId = keep.id;
      changed = true;
    }
    List<String> remap(List<String> ids) {
      final out = <String>[];
      for (final id in ids) {
        final mapped = id == remove.id ? keep.id : id;
        if (mapped == copy.id) continue;
        if (!out.contains(mapped)) out.add(mapped);
      }
      return out;
    }

    final children = remap(copy.childrenIds);
    final sonsInLaw = remap(copy.sonsInLawIds);
    final inLaws = remap(copy.inLawsIds);
    if (children.join(',') != copy.childrenIds.join(',')) changed = true;
    if (sonsInLaw.join(',') != copy.sonsInLawIds.join(',')) changed = true;
    if (inLaws.join(',') != copy.inLawsIds.join(',')) changed = true;
    copy.childrenIds = children;
    copy.sonsInLawIds = sonsInLaw;
    copy.inLawsIds = inLaws;
    if (changed) {
      copy.updatedAt = DateTime.now();
      updatedOthers.add(copy);
    }
  }

  return MergeResult(
    merged: merged,
    updatedOthers: updatedOthers,
    conflicts: conflicts,
  );
}
