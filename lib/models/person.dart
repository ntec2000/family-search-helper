import 'dart:convert';

/// 가족역사기록서(FamilySearch Person) 호환 인물 모델
class Person {
  String id;
  // 이름
  String nameHanja;       // 崔海斗
  String nameHangul;      // 최해두
  String nameRoman;       // CHOI HAE-DU
  // Generated label for an unnamed person; never a recorded personal name.
  String? generatedName;
  // v2.2 — 성(姓)/이름 분리 표기 및 성씨 상속
  String? surnameHanja;   // 姓 한자 — 예: 崔
  String? surnameHangul;  // 성 한글 — 예: 최
  String? ja;             // 字 (자)
  String? ho;             // 號 (호)
  String? siho;           // 諡號 (시호)
  String? bongwan;        // 本貫 (본관) — 예: 慶州崔氏
  String? pa;             // 派 (파)
  int? sega;              // 世 (세대)
  String gender;          // 'M' / 'F' / 'U'

  // 출생
  String? birthDateLunar;   // 干支 음력 표기
  String? birthDateSolar;   // 1929-11-07 / "대략 1800" (추정)
  String? birthPlace;       // 경북 경주시 강동면

  // 결혼
  String? marriageDate;
  String? marriagePlace;
  String? spouseHanja;
  String? spouseHangul;
  String? spouseFather;     // 配 ○○○氏 父 ○○○ (장인)
  String? spouseMother;     // v2.2 — 장모(배우자 모친) "○○○의 부인"
  String? spouseBongwan;
  // v2.3 — 처가(妻家) 계열: 配 블록의 祖/曾祖/外祖는 배우자(아내)의 조상이다.
  String? spouseGrandfather;        // 配 祖   — 장인의 아버지
  String? spouseGreatGrandfather;   // 配 曾祖 — 장인의 할아버지(처증조)
  String? spouseMaternalGrandfather;// 配 外祖 — 아내의 외할아버지
  String? spouseBirth;              // 配 干支生 (배우자 출생)
  String? spouseDeath;              // 配 干支卒 (배우자 사망)

  // 사망/매장
  String? deathDateLunar;
  String? deathDateSolar;
  String? deathPlace;
  String? burialPlace;      // 墓 위치
  String? burialOrientation; // 좌향 (예: 子坐午向)

  // 가족 관계 (관계 ID)
  String? fatherId;
  String? motherId;
  List<String> childrenIds;
  List<String> sonsInLawIds;   // 사위
  List<String> inLawsIds;      // 사돈

  // 가족 관계 (추출 텍스트 — 족보 평문에서 추출한 정보) #16
  String? childrenNote;        // 자녀 정보
  String? sonsInLawNote;       // 사위 정보 (婿/壻)
  String? inLawsNote;          // 사돈 정보 (査頓/姻)
  String? inLawsSpouseNote;    // v2.2 — 사돈부인 정보

  // v2.2 — FamilySearch 정합용 근거 진술 (Reason This Information Is Correct)
  String? reasonStatement;

  // v2.4 — 특이사항/메모 (出系·양자·한글 오기 등)
  String? note;

  // v2.6 — 아버지와의 가족관계 (예: 첫째아들, 둘째아들, 첫째딸, 둘째딸)
  String? relation;

  // v3.2 — 확인 필요 사유 목록. 확실하지 않은 해석은 비워 두고
  // 이유를 여기에 남긴다(추측 금지, 원문은 rawText에 보존).
  List<String> reviewFlags;

  // 메타
  String? sourceImagePath;
  String? sourceDocumentPath;
  int? sourcePageNumber;
  String? rawText;

  // 검수 기록 — OCR 판독과 사람이 확정한 값을 구분한다.
  /// 인물 후보를 만든 시점의 OCR·파서 이름 판독. 사람이 수정해도 바꾸지 않는다.
  String? ocrNameHanja;

  /// 원본 사진에서 이 인물의 기록이 있는 자리: 왼쪽, 위, 오른쪽, 아래(0~1).
  List<double>? sourceArea;

  /// 인식 모델이 낸 글자 후보. 항목(name_hanja, spouse_hanja)마다 글자 순서대로
  /// [고른 글자, 밀린 후보…]이며, 사람이 이름을 고쳐도 바꾸지 않는다.
  Map<String, List<List<String>>> ocrCandidates;

  /// 'unreviewed' | 'reviewed' | 'uncertain' (사람이 지정한 검수 상태)
  String reviewStatus;
  DateTime? reviewedAt;
  DateTime createdAt;
  DateTime updatedAt;

  Person({
    required this.id,
    this.nameHanja = '',
    this.nameHangul = '',
    this.nameRoman = '',
    this.generatedName,
    this.surnameHanja,
    this.surnameHangul,
    this.ja,
    this.ho,
    this.siho,
    this.bongwan,
    this.pa,
    this.sega,
    this.gender = 'U',
    this.birthDateLunar,
    this.birthDateSolar,
    this.birthPlace,
    this.marriageDate,
    this.marriagePlace,
    this.spouseHanja,
    this.spouseHangul,
    this.spouseFather,
    this.spouseMother,
    this.spouseBongwan,
    this.spouseGrandfather,
    this.spouseGreatGrandfather,
    this.spouseMaternalGrandfather,
    this.spouseBirth,
    this.spouseDeath,
    this.deathDateLunar,
    this.deathDateSolar,
    this.deathPlace,
    this.burialPlace,
    this.burialOrientation,
    this.fatherId,
    this.motherId,
    List<String>? childrenIds,
    List<String>? sonsInLawIds,
    List<String>? inLawsIds,
    this.childrenNote,
    this.sonsInLawNote,
    this.inLawsNote,
    this.inLawsSpouseNote,
    this.reasonStatement,
    this.note,
    this.relation,
    List<String>? reviewFlags,
    this.sourceImagePath,
    this.sourceDocumentPath,
    this.sourcePageNumber,
    this.rawText,
    this.ocrNameHanja,
    this.sourceArea,
    Map<String, List<List<String>>>? ocrCandidates,
    this.reviewStatus = reviewUnreviewed,
    this.reviewedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : ocrCandidates = ocrCandidates ?? {},
        reviewFlags = reviewFlags ?? [],
        childrenIds = childrenIds ?? [],
        sonsInLawIds = sonsInLawIds ?? [],
        inLawsIds = inLawsIds ?? [],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  static const reviewUnreviewed = 'unreviewed';
  static const reviewReviewed = 'reviewed';
  static const reviewUncertain = 'uncertain';
  static const reviewStatuses = {reviewUnreviewed, reviewReviewed, reviewUncertain};

  /// 사람이 OCR 판독과 다른 이름으로 고쳤는지 여부.
  bool get nameEditedFromOcr {
    final ocr = (ocrNameHanja ?? '').trim();
    return ocr.isNotEmpty && ocr != nameHanja.trim();
  }

  String get displayName {
    final korean = nameHangul.trim();
    final hanja = nameHanja.trim();
    if (korean.isNotEmpty) {
      final surname = (surnameHangul ?? '').trim();
      return surname.isNotEmpty && !korean.startsWith(surname)
          ? '$surname$korean' : korean;
    }
    if (hanja.isNotEmpty) {
      final surname = (surnameHanja ?? '').trim();
      return surname.isNotEmpty && !hanja.startsWith(surname)
          ? '$surname$hanja' : hanja;
    }
    final generated = (generatedName ?? '').trim();
    if (generated.isNotEmpty) return generated;
    final koreanSurname = (surnameHangul ?? '').trim();
    final surname = koreanSurname.isNotEmpty ? koreanSurname : (surnameHanja ?? '').trim();
    if (surname.isNotEmpty && gender == 'F') {
      return surname.endsWith('씨') || surname.endsWith('氏') ? surname : '$surname씨';
    }
    return gender == 'F' ? '성씨 미상' : '이름 미상';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name_hanja': nameHanja,
        'name_hangul': nameHangul,
        'name_roman': nameRoman,
        'generated_name': generatedName,
        'surname_hanja': surnameHanja,
        'surname_hangul': surnameHangul,
        'ja': ja,
        'ho': ho,
        'siho': siho,
        'bongwan': bongwan,
        'pa': pa,
        'sega': sega,
        'gender': gender,
        'birth_date_lunar': birthDateLunar,
        'birth_date_solar': birthDateSolar,
        'birth_place': birthPlace,
        'marriage_date': marriageDate,
        'marriage_place': marriagePlace,
        'spouse_hanja': spouseHanja,
        'spouse_hangul': spouseHangul,
        'spouse_father': spouseFather,
        'spouse_mother': spouseMother,
        'spouse_bongwan': spouseBongwan,
        'spouse_grandfather': spouseGrandfather,
        'spouse_great_grandfather': spouseGreatGrandfather,
        'spouse_maternal_grandfather': spouseMaternalGrandfather,
        'spouse_birth': spouseBirth,
        'spouse_death': spouseDeath,
        'death_date_lunar': deathDateLunar,
        'death_date_solar': deathDateSolar,
        'death_place': deathPlace,
        'burial_place': burialPlace,
        'burial_orientation': burialOrientation,
        'father_id': fatherId,
        'mother_id': motherId,
        'children_ids': jsonEncode(childrenIds),
        'sons_in_law_ids': jsonEncode(sonsInLawIds),
        'in_laws_ids': jsonEncode(inLawsIds),
        'children_note': childrenNote,
        'sons_in_law_note': sonsInLawNote,
        'in_laws_note': inLawsNote,
        'in_laws_spouse_note': inLawsSpouseNote,
        'reason_statement': reasonStatement,
        'note': note,
        'relation': relation,
        'review_flags': jsonEncode(reviewFlags),
        'source_image_path': sourceImagePath,
        'source_document_path': sourceDocumentPath,
        'source_page_number': sourcePageNumber,
        'raw_text': rawText,
        'ocr_name_hanja': ocrNameHanja,
        'source_area': sourceArea == null ? null : jsonEncode(sourceArea),
        'ocr_candidates': ocrCandidates.isEmpty ? null : jsonEncode(ocrCandidates),
        'review_status': reviewStatus,
        'reviewed_at': reviewedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Person.fromMap(Map<String, dynamic> m) => Person(
        id: m['id'] as String,
        nameHanja: m['name_hanja'] ?? '',
        nameHangul: m['name_hangul'] ?? '',
        nameRoman: m['name_roman'] ?? '',
        generatedName: m['generated_name'],
        surnameHanja: m['surname_hanja'],
        surnameHangul: m['surname_hangul'],
        ja: m['ja'],
        ho: m['ho'],
        siho: m['siho'],
        bongwan: m['bongwan'],
        pa: m['pa'],
        sega: m['sega'] as int?,
        gender: m['gender'] ?? 'U',
        birthDateLunar: m['birth_date_lunar'],
        birthDateSolar: m['birth_date_solar'],
        birthPlace: m['birth_place'],
        marriageDate: m['marriage_date'],
        marriagePlace: m['marriage_place'],
        spouseHanja: m['spouse_hanja'],
        spouseHangul: m['spouse_hangul'],
        spouseFather: m['spouse_father'],
        spouseMother: m['spouse_mother'],
        spouseBongwan: m['spouse_bongwan'],
        spouseGrandfather: m['spouse_grandfather'],
        spouseGreatGrandfather: m['spouse_great_grandfather'],
        spouseMaternalGrandfather: m['spouse_maternal_grandfather'],
        spouseBirth: m['spouse_birth'],
        spouseDeath: m['spouse_death'],
        deathDateLunar: m['death_date_lunar'],
        deathDateSolar: m['death_date_solar'],
        deathPlace: m['death_place'],
        burialPlace: m['burial_place'],
        burialOrientation: m['burial_orientation'],
        fatherId: m['father_id'],
        motherId: m['mother_id'],
        childrenIds: m['children_ids'] != null
            ? List<String>.from(jsonDecode(m['children_ids']))
            : [],
        sonsInLawIds: m['sons_in_law_ids'] != null
            ? List<String>.from(jsonDecode(m['sons_in_law_ids']))
            : [],
        inLawsIds: m['in_laws_ids'] != null
            ? List<String>.from(jsonDecode(m['in_laws_ids']))
            : [],
        childrenNote: m['children_note'],
        sonsInLawNote: m['sons_in_law_note'],
        inLawsNote: m['in_laws_note'],
        inLawsSpouseNote: m['in_laws_spouse_note'],
        reasonStatement: m['reason_statement'],
        note: m['note'],
        relation: m['relation'],
        reviewFlags: m['review_flags'] != null
            ? List<String>.from(jsonDecode(m['review_flags']))
            : [],
        sourceImagePath: m['source_image_path'],
        sourceDocumentPath: m['source_document_path'],
        sourcePageNumber: m['source_page_number'],
        rawText: m['raw_text'],
        ocrNameHanja: m['ocr_name_hanja'],
        sourceArea: m['source_area'] == null ? null : [
          for (final value in jsonDecode(m['source_area']) as List) (value as num).toDouble()],
        ocrCandidates: m['ocr_candidates'] == null ? null : {
          for (final MapEntry(:key, :value) in
              (jsonDecode(m['ocr_candidates']) as Map<String, dynamic>).entries)
            key: [for (final glyph in value as List) List<String>.from(glyph as List)],
        },
        reviewStatus: reviewStatuses.contains(m['review_status'])
            ? m['review_status'] as String : reviewUnreviewed,
        reviewedAt: m['reviewed_at'] == null
            ? null : DateTime.tryParse(m['reviewed_at'] as String),
        createdAt: DateTime.parse(m['created_at']),
        updatedAt: DateTime.parse(m['updated_at']),
      );
}
