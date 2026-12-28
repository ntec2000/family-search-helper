import 'package:uuid/uuid.dart';
import '../models/person.dart';
import 'hanja_dict.dart';
import 'lunar_service.dart';
import 'ocr_text_normalizer.dart';
import 'genealogy.dart';
import 'jokbo_rules.dart';

/// 족보 OCR 텍스트 파서.
/// 표준 족보 표기 규칙(v2.5 체계화):
///   子○○ / 女○○            : 인물(성별 + 이름). 子=아들, 女=딸(→사위 표기)
///   子[二三四…]○○           : 둘째/세째/네째 등 차례 표기. 차례 글자는 이름에서
///                              제외하고 "○째 아들/딸" 로 메모에 기록. 차례 숫자가
///                              없으면 보통 첫째(장남/장녀).
///   字○○                    : 자(字) — 관례 때 받은 이름(본명 아님) → 메모에 기록
///   號○○                    : 호
///   干支(○月○日) 生/卒       : 본인 출생/사망 (월·일은 선택)
///   忌 ○月○日                : 기일(사망일, 연도 미상)
///   墓○○                     : 묘 위치
///   配○○郡 ○○氏 …父祖曾祖外祖: 배우자(아내) 정보 — 父/祖/曾祖/外祖는 모두
///                              아내 쪽(처가) 조상이다. 父=장인, 祖=장인의 아버지,
///                              曾祖=장인의 할아버지, 外祖=아내의 외할아버지.
///                              · 父/祖/曾祖(=아내의 친가 직계)는 아내 성씨를 붙여
///                                표기하고, 이름 앞 관직·품계(判官·通政 등)는 제거.
///                              · 外祖(아내의 외가)는 자체 성씨를 가지므로 앞의
///                                본관(지역) 두 글자를 제거하고 그대로 사용.
///   女○○ ○○人               : 딸 → 남편(사위) 이름 + 사위 본관. 딸 본인은 이름이
///                              없으므로 가문 성씨를 따라 "○씨" 로 표기.
class JokboParser {
  static final _uuid = const Uuid();

  static const _gan = '甲乙丙丁戊己庚辛壬癸';
  static const _ji = '子丑寅卯辰巳午未申酉戌亥';

  /// 처가 직계(父·祖·曾祖) 이름 앞에 붙는 관직명·품계 — 이름에서 제거.
  /// 단, 同知 는 본 족보에서 이름(예: 변동지)으로 쓰이므로 제외한다.
  static const _titles = <String>[
    '判官', '通政', '通訓', '嘉善', '嘉靖', '折衝', '僉知', '僉正', '僉樞',
    '副護軍', '副司果', '司果', '主簿', '參奉', '縣監', '郡守', '牧使', '府使',
    '觀察使', '學生', '處士', '進士', '生員', '持平', '掌令', '正郞', '佐郞',
    '判書', '參判', '參議', '承旨', '監役', '護軍', '宣傳官', '贈',
  ];

  /// 차례(숫자 한자) → 서수 라벨.
  static const _ordinal = <String, String>{
    '一': '첫째', '二': '둘째', '三': '셋째', '四': '넷째', '五': '다섯째',
    '六': '여섯째', '七': '일곱째', '八': '여덟째', '九': '아홉째', '十': '열째',
  };

  /// 차례(차례 한자)가 없을 때 형제 순서(1부터)로 매기는 서수 라벨.
  static const _ordinalByIndex = <String>[
    '첫째', '둘째', '셋째', '넷째', '다섯째', '여섯째', '일곱째', '여덟째',
    '아홉째', '열째', '열한째', '열두째', '열셋째', '열넷째', '열다섯째',
  ];

  /// OCR 인식 텍스트(세로쓰기 → 정렬된 평문)를 받아 인물 카드 목록 추출
  static List<Person> parse(String rawText,
      {String? sourceImagePath,
      String? clanHanjaOverride,
      String? clanHangulOverride}) {
    final normalized = _normalize(rawText);
    // 문서 전체에서 가문(본관) 성씨 자동 감지 — 예: "固城李氏…" → 李/이
    final detected = Genealogy.detectClanSurname(normalized);
    // v2.7 — [족보작성]에서 미리 입력받은 성씨가 있으면 자동 감지보다 우선 적용한다.
    // v3.4 — 한자/한글 중 한쪽만 입력됐을 때 다른 쪽을 자동 감지값으로
    // 채우지 않는다. 샘플에서 한글 "이"만 입력됐는데 감지된 배우자 쪽
    // 邊이 한자 성으로 붙어 "이 邊"이 됐다. 쌍이 어긋나면 한자는 비운다.
    final hasHanjaOverride =
        clanHanjaOverride != null && clanHanjaOverride.isNotEmpty;
    final hasHangulOverride =
        clanHangulOverride != null && clanHangulOverride.isNotEmpty;
    final clanPair = (hasHanjaOverride || hasHangulOverride)
        ? Genealogy.sanitizeSurnamePair(
            hasHanjaOverride ? clanHanjaOverride : null,
            hasHangulOverride ? clanHangulOverride : null)
        : (detected?.$1 ?? '', detected?.$2 ?? '');
    final clanHanja = clanPair.$1.isEmpty ? null : clanPair.$1;
    final clanHangul = clanPair.$2.isEmpty ? null : clanPair.$2;
    final entries = _splitByPerson(normalized);

    final persons = <Person>[];
    for (final block in entries) {
      final p = _parsePersonBlock(block,
          sourceImagePath: sourceImagePath,
          clanHanja: clanHanja,
          clanHangul: clanHangul);
      if (p != null) persons.add(p);
    }
    // v3.0 #2 — 족보 차례(형제 순서) 규칙을 정확히 적용한다.
    //  · 아들: 차례 한자(二·三·四…)가 있으면 그 순서, 없으면 장남(첫째아들).
    //         (족보 관례상 장남은 숫자를 생략하고 가장 먼저 등장한다.
    //          → 이 처리는 _parsePersonBlock 에서 이미 완료되므로 그대로 둔다.)
    //  · 딸: 차례 표기가 거의 없으므로, '연속한 女 항목'(같은 아버지의
    //        딸 묶음) 안의 등장 순서로 첫째딸·둘째딸…을 부여한다.
    //        아들(子)이 나오면 딸 연속 카운터를 초기화한다.
    var dauRun = 0;
    for (final p in persons) {
      if (p.gender == 'F') {
        final m = RegExp(r'^女\s*([一二三四五六七八九十]+)?')
            .firstMatch((p.rawText ?? '').trim());
        final oc = m?.group(1);
        final explicit = oc != null && oc.length == 1 ? _ordinal[oc] : null;
        dauRun += 1;
        final lab = explicit ??
            (dauRun - 1 < _ordinalByIndex.length
                ? _ordinalByIndex[dauRun - 1]
                : '$dauRun번째');
        p.relation = '$lab딸';
      } else {
        dauRun = 0; // 아들 등장 → 딸 연속 묶음 종료
      }
    }
    // v2.2 — 세(世) 기반 출생연도 추정 보완
    Genealogy.fillGenerationEstimates(persons);
    return persons;
  }

  static String _normalize(String raw) {
    // v3.1 — 간체자·신자체 → 번체자, 干支 혼동 보정, 잡음 제거를 먼저 적용
    raw = OcrTextNormalizer.normalize(raw);
    final lines = raw.split(RegExp(r'[\r\n]+'));
    final buf = StringBuffer();
    for (var l in lines) {
      l = l.trim();
      if (l.isEmpty) continue;
      buf.write(l);
      buf.write(' ');
    }
    var s = buf.toString();
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    return s;
  }

  static List<String> _splitByPerson(String text) {
    // 子 가 干支(甲子·壬子 등)의 일부일 때는 분리하지 않는다(앞 글자가 天干이면 제외)
    // 子·男=아들, 女=딸. (일부 족보는 아들을 男으로 표기)
    final pattern = RegExp(r'(?<![甲乙丙丁戊己庚辛壬癸])(?=[子女男])');
    final parts = text.split(pattern).where((s) => s.trim().isNotEmpty).toList();
    return parts.where((p) {
      final t = p.trim();
      return t.startsWith('子') || t.startsWith('女') || t.startsWith('男');
    }).toList();
  }

  /// 처가 직계(父·祖·曾祖) 이름 앞 관직·품계 제거.
  static String _stripTitle(String s) {
    var r = s.trim();
    for (final t in _titles) {
      if (r.startsWith(t) && r.length > t.length) {
        r = r.substring(t.length).trim();
        break;
      }
    }
    return r;
  }

  /// 外祖(아내의 외가) 이름에서 앞의 본관(지역) 두 글자 제거.
  /// 예) 文化柳承春 → 柳承春,  濟州高 → 高,  丁若萬 → 丁若萬(그대로)
  static String _stripBongwanPrefix(String s) {
    final r = s.trim();
    final ch = r.runes.map(String.fromCharCode).toList();
    // [본관(지역) 2자][성씨 1자][이름…] 구조이면 3번째 글자가 성씨 → 앞 2자 제거.
    // (예: 文化柳承春 → 柳承春, 濟州高 → 高).  丁若萬처럼 3번째가 이름이면 유지.
    if (ch.length >= 3 && Genealogy.surnamesHanja.contains(ch[2])) {
      return ch.sublist(2).join();
    }
    return r;
  }

  static Person? _parsePersonBlock(String block,
      {String? sourceImagePath, String? clanHanja, String? clanHangul}) {
    final t = block.trim();
    if (t.length < 2) return null;

    final dict = HanjaDict.instance;
    final person = Person(
      id: _uuid.v4(),
      sourceImagePath: sourceImagePath,
      rawText: t,
    );

    // 메모(특이사항) 누적 헬퍼
    void addNote(String s) {
      final v = s.trim();
      if (v.isEmpty) return;
      person.note =
          (person.note == null || person.note!.isEmpty) ? v : '${person.note} / $v';
    }

    void addFlag(String f) {
      if (!person.reviewFlags.contains(f)) person.reviewFlags.add(f);
    }

    // 공통 표기(입양·무후·이어짐·향년·음양) — 메모로만 기록하고
    // 관계를 자동으로 잇거나 단정하지 않는다(족보 번역 규칙).
    void applyCommonMarkers() {
      // 세(世): 명시 표기(○○世)만 세대로 인정한다.
      final segaM =
          RegExp(r'([0-9]+|[一二三四五六七八九十百]+)\s*世').firstMatch(t);
      if (segaM != null) {
        final n = JokboRules.hanjaNumber(segaM.group(1)!);
        if (n != null) person.sega = n;
      }
      if (person.sega == null) addFlag(ReviewFlag.missingSega);

      // 입양·출계: 出系/出后/出繼/系子/繼子/生父 — 메모+확인 필요만.
      for (final kw in const ['出后', '出繼', '繼子', '系子', '生父', '養子']) {
        if (t.contains(kw)) {
          addNote('$kw 표기 — 입양·출계 관계는 사람이 원문으로 확인');
          addFlag(ReviewFlag.adoption);
        }
      }
      // 무후: 자녀 없음으로 단정하지 않는다.
      for (final kw in const ['無后', '無嗣', '無子', '絶嗣']) {
        if (t.contains(kw)) {
          addNote('$kw 표기 — 후사 없음으로 단정하지 않음(원문 보존)');
          addFlag(ReviewFlag.noSuccessor);
        }
      }
      // 이어지는 기록: 見上/未單/下續/續載 등.
      for (final kw in const ['見上', '未單', '下續', '續載', '見下']) {
        if (t.contains(kw)) {
          addNote('$kw 표기 — 앞뒤 면의 이어지는 기록 확인');
          addFlag(ReviewFlag.continuation);
        }
      }
      // 향년(享年○○歲): 메모로 보존(생몰 연도를 역산해 단정하지 않음).
      final age = RegExp(r'享年\s*([一二三四五六七八九十百廿念卅]{1,4})\s*[歲歳]')
          .firstMatch(t);
      if (age != null) {
        final n = JokboRules.hanjaNumber(age.group(1)!);
        addNote('享年 ${age.group(1)}歲${n != null ? ' ($n세)' : ''}');
      }
      // 음력/양력 구분 표기(陰·陽)가 날짜 근처에 있으면 메모로 보존.
      if (RegExp(r'[陰陽]\s*[一-鿿]{0,6}[生卒忌]').hasMatch(t)) {
        addNote('陰/陽 날짜 구분 표기 있음 — 음력·양력 구분 원문 확인');
      }
      // 네모(□) 표기: 글자를 읽지 못한 자리이므로 원문 보존+확인 필요.
      if (t.contains('□')) {
        addNote('□ 표기 — 읽지 못한 글자 자리, 원본 사진 확인');
        addFlag(ReviewFlag.missingName);
      }
      // 묘 관련: 합폄·각장·묘상동.
      for (final entry in const {
        '合窆': '합폄(부부 합장)',
        '合葬': '합장',
        '各葬': '각장(따로 매장)',
        '墓上同': '묘상동(같은 묘역)',
        '祔葬': '부장(조상 묘 곁에 매장)',
      }.entries) {
        if (t.contains(entry.key)) addNote('${entry.key} — ${entry.value}');
      }
    }

    // 성별 + (차례) + 이름: 子/女 [차례한자] 이름(한자 1~3자)
    // 子/男=아들, 女=딸 + (차례) + 이름(한자 1~3자)
    final nameMatch =
        RegExp(r'^([子女男])\s*([一二三四五六七八九十]+)?\s*([一-鿿]{1,3})')
            .firstMatch(t);
    if (nameMatch == null) return null;
    final isFemale = nameMatch.group(1) == '女';
    person.gender = isFemale ? 'F' : 'M';
    final orderChar = nameMatch.group(2);
    var headName = nameMatch.group(3)!;
    // 이름 뒤에 구조 키워드가 붙어버린 경우 잘라낸다 (예: 承勳出 → 承勳)
    for (final kw in const ['出', '字', '配', '生', '卒', '墓', '忌', '號', '娶', '贈', '系']) {
      final ki = headName.indexOf(kw);
      if (ki > 0) headName = headName.substring(0, ki);
    }

    // v3.4 — 이름 자리에 구조 글자·차례·간지가 온 경우(본명 OCR 누락)는
    // 이름으로 쓰지 않고 비워 둔다. 샘플: 字良甫(자만 인식), 甲子十(날짜),
    // 二(차례만 인식)가 본명으로 저장됐다. 원문은 rawText에 보존된다.
    var nameMissingByStructure = false;
    if (!isFemale && headName.isNotEmpty) {
      final first = headName[0];
      final isOrdinalOnly =
          headName.length == 1 && _ordinal.containsKey(headName);
      final isGanzhi = headName.length >= 2 &&
          JokboRules.isValidGanzhi(headName.substring(0, 2)) &&
          (headName.length == 2 ||
              '一二三四五六七八九十月日生卒'.contains(headName[2]));
      if ('字號配墓忌生卒娶贈系出諡'.contains(first) ||
          isOrdinalOnly ||
          isGanzhi) {
        if (isOrdinalOnly && orderChar == null) {
          // 차례만 있고 이름이 빠진 경우 — 차례는 관계로 기록한다.
          person.relation = '${_ordinal[headName]}아들';
          addNote('${_ordinal[headName]} 아들');
        }
        addNote('이름 자리 원문 보존, 본명 미확인: $headName');
        headName = '';
        nameMissingByStructure = true;
      }
    }

    // 차례(四子 = 넷째 아들) → 아버지와의 관계(v2.6). 차례 숫자가 없으면 첫째(장남/장녀).
    final orderLab = (orderChar != null &&
            orderChar.length == 1 &&
            _ordinal[orderChar] != null)
        ? _ordinal[orderChar]!
        : '첫째';
    if ((person.relation ?? '').isEmpty) {
      person.relation = '$orderLab${isFemale ? '딸' : '아들'}';
    }
    if (orderChar != null &&
        orderChar.length == 1 &&
        _ordinal[orderChar] != null) {
      addNote('$orderLab ${isFemale ? '딸' : '아들'}');
    }

    // 配(배우자) 위치 기준으로 본인부 / 배우자부 분리
    final paeIdx = t.indexOf('配');
    final personPart = paeIdx >= 0 ? t.substring(0, paeIdx) : t;
    final spousePart = paeIdx >= 0 ? t.substring(paeIdx) : '';

    // ── 딸(女): 표기된 한자는 남편(사위) 이름, 딸 본인은 이름이 없으므로
    //    아버지(가문) 성을 따라 "○씨" 로 표기한다. 사위 본관(○○人)도 추출.
    //    표기가 본관(○○人)뿐이면 사위 이름은 미상으로 둔다.
    if (isFemale) {
      person.nameHanja = '';
      person.nameHangul = '';
      final body = t.replaceFirst(RegExp(r'^女\s*[一二三四五六七八九十]?\s*'), '');
      // 딸 본인 이름 + 夫 + 남편 표기(女○○夫○○): 딸 이름을 보존한다.
      // 단, 女夫로 시작하면 사위로 단정하지 않고 확인 필요로 둔다.
      final ownName = RegExp(r'^([一-鿿]{1,3})\s*夫\s*([一-鿿]{2,4})')
          .firstMatch(body);
      if (body.startsWith('女夫') || body.startsWith('夫')) {
        addFlag(ReviewFlag.ambiguousDaughter);
        addNote('女夫 표기 — 사위로 단정하지 않음(원문 보존)');
      } else if (ownName != null) {
        person.nameHanja = ownName.group(1)!;
        person.nameHangul = dict.toHangul(person.nameHanja);
        person.spouseHanja = ownName.group(2);
        person.spouseHangul = dict.toHangul(ownName.group(2)!);
        addNote('딸 본인 이름 표기 있음: ${person.nameHanja}');
      }
      if (person.spouseHanja == null &&
          !person.reviewFlags.contains(ReviewFlag.ambiguousDaughter)) {
        // 사위 본관은 보통 두 글자+人(安東人·金海人). 공백 없는 OCR에서도
        // 이름 끝 글자를 본관으로 잘못 잡지 않게 마지막 매치를 쓴다.
        final bgMatches = RegExp(r'([一-鿿]{2})人').allMatches(body).toList();
        final bgM = bgMatches.isEmpty ? null : bgMatches.last;
        String husband;
        if (bgM != null) {
          person.spouseBongwan = bgM.group(1); // 사위 본관 (安東·金海·全州 등)
          final pre = body.substring(0, bgM.start); // 본관 앞쪽 = 사위 이름
          husband =
              RegExp(r'[一-鿿]+').allMatches(pre).map((m) => m.group(0)!).join();
          // 본관 앞 글자가 세대 표기뿐이면 사위 이름 미상.
          husband = husband.replaceAll(
              RegExp(r'[一二三四五六七八九十百]+世'), '');
        } else {
          // 날짜·묘 등 구조 표기 뒤는 사위 이름이 아니다.
          final cut = body.split(RegExp(r'[生卒歿墓忌字號]')).first;
          husband =
              RegExp(r'[一-鿿]+').allMatches(cut).map((m) => m.group(0)!).join();
          husband = husband.replaceAll(
              RegExp(r'[一二三四五六七八九十百]+世'), '');
        }
        if (husband.length > 4) husband = husband.substring(0, 4);
        // 사위 이름 4자는 두 사위 병합 의심(샘플 李集權軀, 尹航秀圖).
        if (husband.runes.length >= 4) {
          addFlag(ReviewFlag.ambiguousDaughter);
          addNote('사위 이름 ${husband.runes.length}자: $husband '
              '(두 인물 병합 의심, 원문 확인)');
        }
        if (bgMatches.length > 1) {
          addFlag(ReviewFlag.ambiguousDaughter);
          addNote('사위 본관 후보가 여럿임 — 원문 확인');
        }
        person.spouseHanja = husband.isEmpty ? null : husband;
        person.spouseHangul = husband.isEmpty ? null : dict.toHangul(husband);
      }
      if (person.nameHanja.isEmpty) addFlag(ReviewFlag.missingName);
      // 딸의 성은 가문 성씨 상속 (이름 없음 → 내보내기에서 "○씨")
      if ((clanHanja ?? '').isNotEmpty) person.surnameHanja = clanHanja;
      if ((clanHangul ?? '').isNotEmpty) person.surnameHangul = clanHangul;
      // 딸 본인 생졸·기일·묘도 읽는다(있을 때만).
      final db = _matchGanzhiDate(t, '生');
      if (db != null && db.error != null) {
        addFlag(db.error!);
        addNote('출생 표기 원문 보존, 해석 보류: ${db.raw}');
      } else if (db != null) {
        person.birthDateLunar = db.label;
      }
      final dd = _matchGanzhiDate(t, r'[卒歿没終]');
      if (dd != null && dd.error != null) {
        addFlag(dd.error!);
        addNote('사망 표기 원문 보존, 해석 보류: ${dd.raw}');
      } else if (dd != null) {
        person.deathDateLunar = dd.label;
      }
      final dmyo = RegExp(r'墓\s*([一-鿿]{2,10})').firstMatch(t);
      if (dmyo != null) person.burialPlace = dmyo.group(1);
      applyCommonMarkers();
      return person;
    }

    // ── 아들(子, 본손) ──
    person.nameHanja = headName;
    person.nameHangul = headName.isEmpty ? '' : dict.toHangul(headName);
    if (nameMissingByStructure) addFlag(ReviewFlag.missingName);
    // 이름 3자는 성씨 포함·두 인물 병합 의심(샘플 權童輯) — 지우지 않고 표시.
    if (headName.runes.length >= 3) {
      addFlag(ReviewFlag.ambiguous);
      addNote('이름 ${headName.runes.length}자: $headName '
          '(성씨 포함·인물 병합 의심, 원문 확인)');
    }
    // 같은 글자 연속(寅東東 등)은 OCR 중복 의심 — 단정하지 않고 표시.
    final nameChars = headName.runes.map(String.fromCharCode).toList();
    for (var i = 1; i < nameChars.length; i++) {
      if (nameChars[i] == nameChars[i - 1]) {
        addFlag(ReviewFlag.ambiguous);
        addNote('이름에 같은 글자 연속: $headName (OCR 중복 의심)');
        break;
      }
    }
    // 사전에 없는 한자는 음을 지어내지 않고 원문을 남기며 확인 필요로 둔다.
    if (dict.size > 0 &&
        headName.runes.any((r) => !dict.contains(String.fromCharCode(r)))) {
      addFlag(ReviewFlag.missingName);
      addNote('사전에 없는 한자 포함: $headName (음 확인 필요)');
    }

    // 出系(출계, 양자로 나감): "出系 ○○后" → 특이사항 메모
    final chulgye = RegExp(r'出\s*系\s*([一-鿿]{2,4})\s*后').firstMatch(t);
    if (chulgye != null) {
      final who = chulgye.group(1)!;
      addNote('出系 $who后 — ${dict.toHangul(who)}의 후사(後嗣)로 출계(양자)');
      addFlag(ReviewFlag.adoption);
      final whoChars = who.runes.map(String.fromCharCode).toList();
      for (var i = 1; i < whoChars.length; i++) {
        if (whoChars[i] == whoChars[i - 1]) {
          addFlag(ReviewFlag.ambiguous);
          addNote('出系 대상에 같은 글자 연속: $who (OCR 중복 의심)');
          break;
        }
      }
    }

    // 字 / 號 / 諡號 (본인부에서만). 字는 본명이 아닌 관례명이므로 메모에도 기록.
    // v3.4 — 자·호는 보통 두 글자다. 세 글자까지 잡으면 뒤 간지·관직
    // 글자까지 먹는다(샘플: 字良甫丁, 字君平士).
    final ja = RegExp(r'字([一-鿿]{1,2})').firstMatch(personPart);
    if (ja != null) {
      person.ja = ja.group(1);
      addNote('字(자) ${dict.toHangul(ja.group(1)!)}(${ja.group(1)}) — 관례 때 받은 이름(본명 아님)');
    }
    final ho = RegExp(r'號([一-鿿]{1,2})').firstMatch(personPart);
    if (ho != null) person.ho = ho.group(1);
    final siho = RegExp(r'諡號?([一-鿿]{1,2})').firstMatch(personPart);
    if (siho != null) person.siho = siho.group(1);

    // 본인 출생 (干支 + 월·일 선택)
    final pb = _matchGanzhiDate(personPart, '生');
    if (pb != null && pb.error != null) {
      addFlag(pb.error!);
      addNote('출생 표기 원문 보존, 해석 보류: ${pb.raw}');
    } else if (pb != null) {
      person.birthDateLunar = pb.label;
      person.birthDateSolar = _estimateBirthYear(pb.ganzhi);
    }
    // 본인 사망 (卒)
    final pd = _matchGanzhiDate(personPart, r'[卒歿没終]');
    if (pd != null && pd.error != null) {
      addFlag(pd.error!);
      addNote('사망 표기 원문 보존, 해석 보류: ${pd.raw}');
    } else if (pd != null) {
      person.deathDateLunar = pd.label;
      person.deathDateSolar =
          _estimateDeathYear(pd.ganzhi, person.birthDateSolar);
    }
    // 忌(기일) — 연도 미상, 월·일만
    final gi = RegExp(
            r'忌\s*(閏)?\s*([正冬臘腊零一二三四五六七八九十百○]{1,3}月[零一二三四五六七八九十○初廿念卅]{1,3}日)')
        .firstMatch(personPart);
    if (gi != null && person.deathDateLunar == null) {
      final md = gi.group(2)!;
      final parts = md.split('月');
      final month = JokboRules.monthNumber(parts[0]);
      final day = JokboRules.dayNumber(parts[1].replaceAll('日', ''));
      if (month == null || day == null) {
        addFlag(ReviewFlag.invalidDate);
        addNote('기일 표기 원문 보존, 해석 보류: 忌$md');
      } else {
        person.deathDateLunar =
            '忌 ${gi.group(1) ?? ''}$md (연도 미상, 음력 $month월 $day일)';
      }
    }

    // 居/籍/生於 (출생·거주지)
    final place = RegExp(
            r'(?:居|籍|生於|生于|貫鄕|本生)\s*([一-鿿]{1,4}[道郡州府縣面里洞]?[一-鿿]{0,4}[面里洞山]?)')
        .firstMatch(personPart);
    if (place != null) {
      final v = place.group(1);
      if (v != null && v.isNotEmpty) person.birthPlace = v;
    }

    // 墓 (묘 위치) — 묘 뒤 한자 덩어리(좌향·합폄 포함)
    final myo = RegExp(r'墓\s*([一-鿿]{2,10})').firstMatch(personPart);
    if (myo != null) person.burialPlace = myo.group(1);
    // 좌향: ○坐○向 (합폄 뒤에 와도 찾는다). 정반대가 아니면 해석을
    // 비우고 원문만 보존하며 확인 필요로 표시한다(추측 금지).
    final jwa = RegExp(r'([一-鿿])坐([一-鿿])向').firstMatch(personPart);
    if (jwa != null) {
      final label = JokboRules.orientationLabel(jwa.group(1)!, jwa.group(2)!);
      if (label != null) {
        person.burialOrientation = label;
      } else {
        person.burialOrientation = '${jwa.group(1)}坐${jwa.group(2)}向';
        addFlag(ReviewFlag.orientationMismatch);
        addNote('좌향 원문 보존: ${jwa.group(1)}坐${jwa.group(2)}向');
      }
    }

    // 어머니 표기(母○○氏)는 메모로 보존한다.
    final mother = RegExp(r'母\s*([一-鿿]{1,4}氏)').firstMatch(personPart);
    if (mother != null) addNote('어머니: ${mother.group(1)}');

    // ── 配 (배우자/처가 계열) ──
    if (spousePart.isNotEmpty) {
      // 재혼 표기(繼配·再配·後配·續配)는 메모로 보존하고 첫 배우자와 섞지 않는다.
      for (final kw in const ['繼配', '再配', '後配', '續配']) {
        if (t.contains(kw)) {
          addNote('$kw 표기 — 재혼 배우자 정보는 원문으로 확인');
          addFlag(ReviewFlag.ambiguous);
        }
      }
      // v3.4 — 배우자는 [본관 2자][성씨 1자]氏 구조로 읽는다.
      // 예전 패턴은 交河盧氏에서 본관을 떼지 못해 통째로 배우자 이름이 됐다.
      // 복성(南宮·司馬 등)은 본관으로 떼지 않는다.
      final pae = RegExp(
              r'配\s*(?:(南宮|司馬|諸葛|歐陽|皇甫|夏侯|上官|東方|公孫|長孫|慕容|鮮于|司徒|西門|東門|南門|百里|第五)氏'
              r'|([一-鿿]{2})\s*([一-鿿]氏)|([一-鿿]氏))')
          .firstMatch(spousePart);
      if (pae != null) {
        person.spouseBongwan = pae.group(2);
        person.spouseHanja = pae.group(1) != null
            ? '${pae.group(1)}氏'
            : (pae.group(3) ?? pae.group(4));
        person.spouseHangul = dict.toHangul(person.spouseHanja!);
        // 성씨 자리가 알려진 성씨가 아니면(샘플 交河虛氏의 虛) 원문을
        // 보존하고 확인 필요로 표시한다. 盧로 추측해 바꾸지 않는다.
        final spouseSurnameChar = person.spouseHanja![0];
        if (!Genealogy.surnamesHanja.contains(spouseSurnameChar)) {
          addFlag(ReviewFlag.ambiguous);
          addNote('배우자 성씨 글자 확인 필요: ${person.spouseHanja} (원문 보존)');
        }
        // 아내는 이름을 거의 기록하지 않으므로 본관+성씨를 메모에 보존
        if ((pae.group(2) ?? '').isNotEmpty) {
          addNote('아내 본관: ${pae.group(2)}${person.spouseHanja} '
              '(${dict.toHangul(pae.group(2)! + person.spouseHanja!)})');
        }
      }
      // 배우자 출생/사망
      final sb = _matchGanzhiDate(spousePart, '生');
      if (sb != null && sb.error != null) {
        addFlag(sb.error!);
        addNote('배우자 출생 표기 원문 보존, 해석 보류: ${sb.raw}');
      } else if (sb != null) {
        person.spouseBirth = sb.label;
      }
      final sd = _matchGanzhiDate(spousePart, r'[卒歿没終]');
      if (sd != null && sd.error != null) {
        addFlag(sd.error!);
        addNote('배우자 사망 표기 원문 보존, 해석 보류: ${sd.raw}');
      } else if (sd != null) {
        person.spouseDeath = sd.label;
      }

      // 처가 조상: 外祖 → 曾祖 → 祖 → 父 순으로 추출(겹침 방지 위해 추출 후 제거)
      var w = spousePart;
      String? grab(RegExp re) {
        final m = re.firstMatch(w);
        if (m != null) {
          final g = m.group(1);
          w = w.replaceRange(m.start, m.end, '·');
          return (g != null && g.trim().isNotEmpty) ? g.trim() : null;
        }
        return null;
      }

      // v3.4 — 처가 이름은 구조 글자(字·號·配·生·卒·墓·忌·父·祖·曾·外·子·女)
      // 앞에서 끊는다. 공백 없는 OCR에서 다음 표기까지 먹던 오류 방지
      // (샘플: 曾祖尙字君, 祖東憶曾).
      const nameChars = r'(?:(?![字號配生卒墓忌父祖曾外子女男])[一-鿿])';
      // 外祖(외가) — 자체 성씨 보유 → 앞 본관(지역) 두 글자만 제거
      final outer = grab(RegExp('(?:聘\\s*)?外祖\\s*($nameChars{2,6})'));
      person.spouseMaternalGrandfather =
          outer == null ? null : _stripBongwanPrefix(outer);
      // 曾祖/祖/父(친가 직계) — 관직·품계 제거(아내 성씨는 내보내기에서 부여)
      final gGf = grab(RegExp('曾祖\\s*($nameChars{1,5})'));
      person.spouseGreatGrandfather = gGf == null ? null : _stripTitle(gGf);
      final gf = grab(RegExp('祖\\s*($nameChars{1,4})'));
      person.spouseGrandfather = gf == null ? null : _stripTitle(gf);
      final fa = grab(RegExp('父\\s*($nameChars{1,4})'));
      person.spouseFather = fa == null ? null : _stripTitle(fa);
      // 同知는 관직일 수도 이름일 수도 있어 지우지 않고 확인 필요로 둔다.
      for (final v in [
        person.spouseFather,
        person.spouseGrandfather,
        person.spouseGreatGrandfather,
      ]) {
        if (v != null && v.contains('同知')) {
          addNote('同知 표기 — 관직인지 이름인지 원문 확인');
          addFlag(ReviewFlag.ambiguous);
        }
      }
    }

    // 娶 (결혼) — 干支年
    final marry = RegExp('娶\\s*([$_gan][$_ji])?年?').firstMatch(personPart);
    if (marry != null && marry.group(1) != null) {
      person.marriageDate = '${marry.group(1)}年 (婚)';
    }

    // 사위 (婿/壻)
    final sonsInLaw = RegExp(r'[婿壻]\s*([一-鿿]{2,4})')
        .allMatches(t)
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    if (sonsInLaw.isNotEmpty) {
      person.sonsInLawNote =
          sonsInLaw.map((n) => '$n (${dict.toHangul(n)})').join(', ');
    }

    // 사돈 (査頓/姻/親家) — 사돈부인은 별도
    final inLaws = RegExp(r'(?:査頓|姻家?|親家)\s*([一-鿿]{2,5})')
        .allMatches(t)
        .where((m) => !m.group(0)!.contains('婦'))
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    if (inLaws.isNotEmpty) {
      person.inLawsNote =
          inLaws.map((n) => '$n (${dict.toHangul(n)})').join(', ');
    }

    // 사돈부인 (査頓婦/姻家婦/사돈부인)
    final inLawWives = RegExp(r'(?:査頓婦|姻家婦|사돈부인)\s*([一-鿿]{2,5})')
        .allMatches(t)
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    if (inLawWives.isNotEmpty) {
      person.inLawsSpouseNote =
          inLawWives.map((n) => '$n (${dict.toHangul(n)})').join(', ');
    }

    // 한글 표기 오기 점검: 블록 내 한글 음(같은 글자 수)이 한자 사전음과 다르면 메모
    final hangulShown = RegExp(r'[가-힣]{2,3}').firstMatch(personPart);
    if (hangulShown != null && person.nameHanja.isNotEmpty) {
      final shown = hangulShown.group(0)!;
      final reading = dict.toHangul(person.nameHanja);
      final isReadable = reading != person.nameHanja; // 사전 로드 시에만 의미
      if (isReadable &&
          shown.length == person.nameHanja.runes.length &&
          shown != reading) {
        addNote("한글표기 '$shown' ↔ 한자음 '$reading' 불일치(확인요망)");
        addFlag(ReviewFlag.hangulMismatch);
      }
    }

    applyCommonMarkers();

    // 성(姓) 분리 — 본인 이름은 외자/이름만(예: 格) → 가문 성씨 상속
    final np = Genealogy.split(
      hanja: person.nameHanja,
      hangul: person.nameHangul,
      fallbackSurnameHanja: clanHanja,
      fallbackSurnameHangul: clanHangul,
    );
    if (np.surnameHanja.isNotEmpty) person.surnameHanja = np.surnameHanja;
    if (np.surnameHangul.isNotEmpty) person.surnameHangul = np.surnameHangul;

    return person;
  }

  /// 干支(+月日) + 接尾(生/卒 등) 매칭. 월·일은 선택.
  /// 전통 월 이름(正月·冬月·臘月), 윤달(閏), 初·廿·念·卅 일 표기를 읽는다.
  /// 간지 조합이 불가능하거나 월·일이 범위를 벗어나면 해석을 비우고
  /// error에 확인 필요 사유를 담는다(원문은 raw에 보존, 추측 금지).
  static _GzDate? _matchGanzhiDate(String text, String suffix) {
    final re = RegExp(
        '([$_gan][$_ji])(?:\\s*(閏)?\\s*([正冬臘腊零一二三四五六七八九十百○]{1,3})月'
        '([零一二三四五六七八九十○初廿念卅]{1,3})日)?\\s*($suffix)');
    final m = re.firstMatch(text);
    if (m == null) return null;
    final gz = m.group(1)!;
    final leap = m.group(2);
    final monthRaw = m.group(3);
    final dayRaw = m.group(4);
    final suf = m.group(5)!;
    final raw = m.group(0)!.trim();
    if (!JokboRules.isValidGanzhi(gz)) {
      return _GzDate(gz, '', raw: raw, error: ReviewFlag.impossibleGanzhi);
    }
    String? mdLabel;
    if (monthRaw != null && dayRaw != null) {
      final month = JokboRules.monthNumber(monthRaw);
      final day = JokboRules.dayNumber(dayRaw);
      if (month == null || day == null) {
        return _GzDate(gz, '', raw: raw, error: ReviewFlag.invalidDate);
      }
      mdLabel = '${leap ?? ''}$monthRaw月$dayRaw日 '
          '(음력 ${leap != null ? '윤' : ''}$month월 $day일)';
    }
    final label =
        mdLabel != null ? '$gz年 $mdLabel $suf' : '$gz年 $suf';
    return _GzDate(gz, label, raw: raw);
  }

  static String? _estimateBirthYear(String gz) {
    final c = LunarService.estimateYearsFromGanzhi(gz);
    final r = c.where((y) => y <= DateTime.now().year).toList();
    if (r.isEmpty) return null;
    return '대략 ${r.last}년 (干支 추정)';
  }

  static String? _estimateDeathYear(String gz, String? birthSolar) {
    if (birthSolar == null) return null;
    final c = LunarService.estimateYearsFromGanzhi(gz);
    final bm = RegExp(r'(\d{4})').firstMatch(birthSolar);
    if (bm == null) return null;
    final by = int.parse(bm.group(1)!);
    final dy = c.firstWhere((y) => y > by && y <= DateTime.now().year,
        orElse: () => -1);
    return dy > 0 ? '대략 $dy년 (干支 추정)' : null;
  }

}

class _GzDate {
  final String ganzhi;
  final String label;
  final String raw;
  final String? error;
  _GzDate(this.ganzhi, this.label, {this.raw = '', this.error});
}
