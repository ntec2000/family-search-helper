import 'package:uuid/uuid.dart';
import '../models/person.dart';
import '../models/source_evidence.dart';
import 'hanja_dict.dart';
import 'lunar_service.dart';
import 'genealogy.dart';
import 'surname_review.dart';
import 'ocr_text_normalizer.dart';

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
  static const _uuid = Uuid();

  static const _gan = '甲乙丙丁戊己庚辛壬癸';
  static const _ji = '子丑寅卯辰巳午未申酉戌亥';

  // 공백 뒤의 子는 다음 인물 표제일 수 있다. 날짜 문맥이 있을 때만
  // 떨어진 천간·지지를 간지로 처리한다.
  static const _monthChars = '正冬臘閏零一二三四五六七八九十百○0-9';
  static final _spacedGanzhi = RegExp(
      '([$_gan])\\s+([$_ji])(?=\\s*(?:[年生卒]|'
      '[$_monthChars](?:\\s*[$_monthChars])*\\s*月))');
  static final _spacedMarriageGanzhi = RegExp('娶\\s*([$_gan])\\s+([$_ji])');

  /// 처가 직계(父·祖·曾祖) 이름 앞에 붙는 관직명·품계 — 이름에서 제거.
  /// 同知는 관직 또는 이름일 수 있어 원문 후보를 남기고 검토하도록 안내한다.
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

  /// 구획 사이에서 이름을 놓쳐도 앞 인물에게 다음 구획의 정보가 붙지 않게 한다.
  static List<Person> parseRegions(List<String> regions, {String? sourceImagePath,
      String? clanHanjaOverride, String? clanHangulOverride,
      List<String?>? generationLabels, List<SourceEvidence?>? evidence}) {
    if (generationLabels != null && generationLabels.length != regions.length) {
      throw ArgumentError('인물 구획과 세대 표제 수가 다릅니다.');
    }
    if (regions.isEmpty) return [];
    final hasOverride = (clanHanjaOverride ?? '').trim().isNotEmpty ||
        (clanHangulOverride ?? '').trim().isNotEmpty;
    final clan = hasOverride ? null : detectWorkingSurname(regions);
    final persons = <Person>[];
    for (var index = 0; index < regions.length; index++) {
      final entries = parse(regions[index],
          sourceImagePath: sourceImagePath,
          clanHanjaOverride: hasOverride ? clanHanjaOverride : clan?.$1,
          clanHangulOverride: hasOverride ? clanHangulOverride : clan?.$2,
          numberDaughters: false, detectLocalClan: false);
      final label = generationLabels?[index];
      final generation = readGenerationLabel(label);
      if (generation != null) {
        for (final person in entries) {
          final note = person.sega != null && person.sega != generation
              ? '본문과 여백 세대 불일치 ($label) · 원문 검토 필요'
              : '여백 세대 표제 ($label) · OCR 후보';
          person.sega ??= generation;
          person.note = [if ((person.note ?? '').isNotEmpty) person.note!, note].join(' / ');
        }
      }
      final source = evidence != null && evidence.length == regions.length
          ? evidence[index] : null;
      if (source != null) {
        for (final person in entries) {
          person.sourceArea = source.area;
          person.ocrCandidates = {
            for (final (key, name) in [('name_hanja', person.nameHanja),
                if (person.gender == 'F') ('spouse_hanja', person.spouseHanja ?? '')])
              if (source.candidatesFor(name) case final found when found.isNotEmpty)
                key: found,
          };
        }
      }
      persons.addAll(entries);
    }
    _numberDaughters(persons);
    return persons;
  }

  /// Comparison results supply names for review without merging person fields.
  static List<Person> reviewAlternativeNames(Iterable<String> texts,
      Iterable<Person> primary, {String? clanHanja, String? clanHangul}) {
    String key(Person person) {
      final name = person.gender == 'F' ? person.spouseHanja ?? '' : person.nameHanja;
      return name.trim().isEmpty ? '' : '${person.gender}:${name.trim()}';
    }

    final seen = primary.map(key).toSet();
    final candidates = <Person>[];
    for (final text in texts.toSet()) {
      final parsed = parse(text, clanHanjaOverride: clanHanja,
          clanHangulOverride: clanHangul, numberDaughters: false);
      for (final person in parsed) {
        final identity = key(person);
        if (identity.isEmpty || !seen.add(identity)) continue;
        candidates.add(person);
      }
    }
    return candidates;
  }

  /// Accept one complete label, never an isolated numeral or a 世孫 label.
  static int? readGenerationLabel(String? raw) {
    final label = (raw ?? '').replaceAll(RegExp(r'\s+'), '');
    final match = RegExp(r'^([1-9][0-9]{0,2}|[一二三四五六七八九十]{1,3})世$')
        .firstMatch(label);
    if (match == null) return null;
    final number = match.group(1)!;
    if (!RegExp(r'^(?:[1-9][0-9]{0,2}|[一二三四五六七八九]|[二三四五六七八九]?十[一二三四五六七八九]?)$')
        .hasMatch(number)) {
      return null;
    }
    return _segaToInt(number);
  }

  /// 서로 다른 표제 후보가 있으면 자동 확정하지 않고 수동 확인을 요청한다.
  static (String, String)? detectWorkingSurname(Iterable<String> texts) {
    (String, String)? found;
    for (final text in texts) {
      for (final clan in _clansFromHeader(_normalize(text))) {
        if (found != null && found.$1 != clan.$1) return null;
        found = clan;
      }
    }
    return found;
  }

  static void _numberDaughters(List<Person> persons) {
    var order = 0;
    for (final person in persons) {
      if (person.gender != 'F') continue;
      order++;
      if ((person.surnameHangul ?? '').isEmpty &&
          (person.surnameHanja ?? '').isEmpty) {
        continue;
      }
      if (person.relation != '순서 미상딸') continue;
      final label = order <= _ordinal.length
          ? _ordinal.values.elementAt(order - 1) : '$order번째';
      person.relation = '$label딸';
      const note = '딸 순번은 현재 분석 쪽의 女 등장 순서 기준이며 실제 출생순서는 확인이 필요합니다.';
      person.note = (person.note ?? '').isEmpty ? note : '${person.note} / $note';
    }
  }

  /// 구획에서 인물로 분류되지 않은 부분을 검토용으로 남긴다.
  /// 이름이 판독된 인물과 미분류 표제가 같은 구획에 있어도 누락하지 않는다.
  static List<String> unparsedRegions(List<String> regions) {
    final result = <String>[];
    for (final region in regions) {
      if (region.trim().isEmpty) continue;
      final blocks = _splitByPerson(_normalize(region));
      if (blocks.isEmpty) {
        result.add(region);
        continue;
      }
      final firstBoundary = _personBoundary.firstMatch(region);
      if (firstBoundary != null && firstBoundary.start > 0) {
        final prefix = region.substring(0, firstBoundary.start);
        if (prefix.trim().isNotEmpty) result.add(prefix);
      }
      final originals = _splitByPerson(region);
      for (var i = 0; i < blocks.length; i++) {
        if (_parsePersonBlock(blocks[i]) != null) continue;
        final original = originals.length == blocks.length &&
            _normalize(originals[i]).trim() == blocks[i].trim()
            ? originals[i] : blocks[i];
        result.add(original);
      }
    }
    return result;
  }

  /// 표제 이전에 개인 주석이 있으면 씨 표기를 가문 성씨로 추정하지 않는다.
  static (String, String)? _detectClanFromHeader(String text) {
    final clans = _clansFromHeader(text);
    return clans.length == 1 ? clans.single : null;
  }

  static List<(String, String)> _clansFromHeader(String text) {
    final firstPerson = _personBoundary.firstMatch(text);
    final prefix = (firstPerson == null ? text : text.substring(0, firstPerson.start))
        .split('配').first;
    if (RegExp(r'[字號生卒墓忌]').hasMatch(prefix)) return [];
    final clans = <String, String>{};
    for (final match in RegExp(r'([㐀-鿿])\s*氏').allMatches(prefix)) {
      final hanja = match.group(1)!;
      final hangul = Genealogy.surnameHanjaToHangul[hanja];
      if (hangul != null) clans[hanja] = hangul;
    }
    return [for (final entry in clans.entries) (entry.key, entry.value)];
  }

  /// OCR 인식 텍스트(세로쓰기 → 정렬된 평문)를 받아 인물 카드 목록 추출
  static List<Person> parse(String rawText,
      {String? sourceImagePath,
      String? clanHanjaOverride,
      String? clanHangulOverride,
      bool numberDaughters = true,
      bool detectLocalClan = true}) {
    final normalized = _normalize(rawText);
    // 문서 표제에서만 가문 성씨를 감지한다.
    final detected = detectLocalClan ? _detectClanFromHeader(normalized) : null;
    // v2.7 — [족보작성]에서 미리 입력받은 성씨가 있으면 자동 감지보다 우선 적용한다.
    final manualHangul = SurnameReview.normalizeHangul(clanHangulOverride);
    // 李와 '변'처럼 어긋나는 쌍이면 한자를 비운다. 어느 쪽이 맞는지 추측하지 않는다.
    final manualHanja = Genealogy.sanitizeSurnamePair(clanHanjaOverride, manualHangul).$1;
    final hasOverride = manualHanja.isNotEmpty ||
        (clanHangulOverride ?? '').trim().isNotEmpty;
    if ((clanHangulOverride ?? '').trim().isNotEmpty && manualHangul.isEmpty) {
      throw ArgumentError('작업할 성씨만 한글로 입력하세요. 예: 이, 김, 최');
    }
    final clanHanja = hasOverride
        ? (manualHanja.isEmpty ? null : manualHanja) : detected?.$1;
    final clanHangul = hasOverride
        ? (manualHangul.isNotEmpty ? manualHangul : Genealogy.surnameHanjaToHangul[manualHanja])
        : detected?.$2;
    final entries = _splitByPerson(normalized);
    final originalEntries = _splitByPerson(rawText);

    final persons = <Person>[];
    for (var index = 0; index < entries.length; index++) {
      final block = entries[index];
      // 원본과 파싱 경계가 일치할 때만 개별 원문으로 사용한다.
      // 일치하지 않으면 다른 인물의 원문을 붙이는 대신 기존 안전 경로를 쓴다.
      final original = originalEntries.length == entries.length &&
              _normalize(originalEntries[index]).trim() == block.trim()
          ? originalEntries[index] : null;
      final p = _parsePersonBlock(block,
          sourceRawText: original,
          sourceImagePath: sourceImagePath,
          clanHanja: clanHanja,
          clanHangul: clanHangul);
      if (p != null) persons.add(p);
    }
    if (numberDaughters) _numberDaughters(persons);
    // 딸의 작업 순번과 실제 부모 관계는 별개이며 ID 관계를 추론하지 않습니다.
    // 각 인물의 명시적 순서 표기는 _parsePersonBlock에서 보존합니다.
    // 간지만으로 서기 연도를 확정할 수 없으므로 세대별 연도 자동 추정은 하지 않습니다.
    return persons;
  }

  static String _normalize(String raw) {
    final lines = raw.split(RegExp(r'[\r\n]+'));
    final buf = StringBuffer();
    for (var l in lines) {
      l = l.trim();
      if (l.isEmpty) continue;
      buf.write(l);
      buf.write(' ');
    }
    var s = buf.toString();
    // 세로 OCR이 구획선·얼룩을 읽은 기호(_ = ~ 『 』 등)는 한자 이름의 일부가
    // 될 수 없다. 원문(rawText)은 그대로 두고 파싱용 문자열에서만 공백으로 바꾼다.
    s = s.replaceAll(_ocrNoiseSymbols, ' ');
    // ML Kit이 간체자로 읽은 글자(号·显·庆)와 간지·날짜의 닮은 글자(己已)를
    // 파싱용 문자열에서만 되돌린다. 인쇄에 쓰이는 이체자(尙·豊·峯)는 바꾸지 않는다.
    s = OcrTextNormalizer.restoreForms(s);
    s = _dropRepeatedReadings(s);
    // 세로 OCR은 간지와 날짜 숫자를 글자별로 나누기도 한다. 원문은
    // Person.rawText에 보존하고, 파싱용 문자열에서만 구조 토큰을 복원한다.
    s = s.replaceAllMapped(_spacedGanzhi, (m) => '${m[1]}${m[2]}');
    s = s.replaceAllMapped(_spacedMarriageGanzhi, (m) => '娶${m[1]}${m[2]}');
    s = s.replaceAllMapped(
        RegExp('([$_gan][$_ji])\\s*年'), (m) => '${m[1]}年');
    s = s.replaceAllMapped(
        RegExp(r'[零一二三四五六七八九十百○0-9](?:\s*[零一二三四五六七八九十百○0-9])*\s*[月日]'),
        (m) => m[0]!.replaceAll(RegExp(r'\s+'), ''));
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    return s;
  }

  static final _glossed = RegExp(
      r'(夫\s*)?([가-힣□]{1,10})\s*[(（]\s*([\u3400-\u9FFF\uF900-\uFAFF]{1,10})\s*[)）]');

  /// 한글로 풀어 쓴 족보는 같은 말을 이씨(李氏)·임진(壬辰)처럼 두 번 적는다.
  /// 괄호 앞 한글이 그 한자의 음일 때만 한글 쪽을 빼서 한문 기록과 같은 모양으로
  /// 읽는다. 夫 뒤의 남편 이름은 본관을 함께 적은 따로 읽는 형식이라 그대로 둔다.
  static String _dropRepeatedReadings(String text) =>
      text.replaceAllMapped(_glossed, (match) {
        final hangul = match[2]!, hanja = match[3]!;
        if (match[1] != null || hangul.length < hanja.length) return match[0]!;
        final at = hangul.length - hanja.length;
        // 한글에서 못 읽은 칸(이□(李氏))은 나머지 음이 맞으면 같은 말로 본다.
        if (!RegExp(r'[가-힣]').hasMatch(hangul.substring(at))) return match[0]!;
        for (var index = 0; index < hanja.length; index++) {
          if (hangul[at + index] == '□') continue;
          final written = withoutInitialRule(hangul[at + index]);
          if (!HanjaDict.instance.readingsAll(hanja[index])
              .any((reading) => withoutInitialRule(reading) == written)) {
            return match[0]!;
          }
        }
        return '${hangul.substring(0, at)}$hanja';
      });

  static final _ocrNoiseSymbols = RegExp(r'[_＿=＝~～『』「」]');

  static final _personBoundary = RegExp(
      r'(?<!\S)(?=[子女男]\s*(?!坐|向|孫|女|男)[一-鿿□])|^(?=[系繼]\s*子\s*(?![生卒字配墓忌父祖])[一-鿿])|^(?=[婿壻]\s*[一-鿿□]{2,4}(?:\s|$))');

  static List<String> _splitByPerson(String text) {
    // 子 가 干支(甲子·壬子 등)의 일부일 때는 분리하지 않는다(앞 글자가 天干이면 제외)
    // 子·男=아들, 女=딸. (일부 족보는 아들을 男으로 표기)
    // 인물 시작 표지는 독립 토큰일 때만 인정한다.
    // 子坐午向의 子, 본문 속 女/男 및 간지의 子를 인물로 오인하지 않는다.
    // OCR가 공백 없이 붙여 놓은 애매한 후보는 자동 분리하지 않고 원문에 남긴다.
    final dateBranchOffsets = {
      for (final match in _spacedGanzhi.allMatches(text)) match.end - 1,
      for (final match in _spacedMarriageGanzhi.allMatches(text)) match.end - 1,
    };
    final boundaries = _personBoundary.allMatches(text).where((match) {
      if (dateBranchOffsets.contains(match.start)) return false;
      // 系 子처럼 떨어진 글자를 두 번째 인물 표제로 다시 분리하지 않는다.
      if (!text.substring(match.start).startsWith('子')) return true;
      return !RegExp(r'[系繼]\s+$').hasMatch(text.substring(0, match.start));
    }).map((match) => match.start).toList();
    final parts = <String>[];
    for (var i = 0; i < boundaries.length; i++) {
      final end = i + 1 < boundaries.length ? boundaries[i + 1] : text.length;
      final part = text.substring(boundaries[i], end);
      if (part.trim().isNotEmpty) parts.add(part);
    }
    return parts;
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

  /// 同知가 이름 앞에 붙어 있으면(同知珌) 관직으로 보고 이름만 남긴다.
  /// 同知만 있으면 이름인지 관직인지 알 수 없어 원문을 그대로 둔다.
  static String _stripDongji(String s, void Function(String) addNote) {
    if (!s.startsWith('同知') || s.length <= 2) return s;
    addNote('처가 조상 「$s」: 同知를 관직으로 보고 이름에서 제외, 원문 확인 필요');
    return s.substring(2).trim();
  }

  /// 외조부 표기 앞의 聘은 표지일 수도, 바로 앞 증조부 이름의 끝 글자일 수도
  /// 있다(曾祖判官尚聘外祖). 같은 기록의 다른 처가 항목에도 聘이 표지로 쓰였을
  /// 때만 표지로 본다.
  static bool _usesBingMarker(String spousePart) =>
      RegExp(r'聘\s*(?:父|祖|曾祖)').hasMatch(spousePart);

  /// 딸 본인 이름이 따로 있고 남편을 夫로 적는 형식:
  /// 女美先 … 夫 전주이철규(全州李喆圭). 大夫·士夫·夫人은 남편 표지가 아니다.
  static final _husbandMarker = RegExp(
      r'(?<![大士])夫\s*(?!人)(?:[가-힣]{2,7}\s*[(（]\s*([一-鿿]{2,6})\s*[)）]|([一-鿿]{2,6})(?=\s|$|[、。,，生卒墓])|([가-힣]{2,7})(?=\s|$))');

  static RegExpMatch? _gluedDaughter(String text) {
    const head = r'^(女)\s*([一二三四五六七八九十]+)?\s*';
    final withHusband =
        RegExp('$head([一-鿿]{1,3}?)(?=夫(?!人)[一-鿿]{2,6}(?:\\s|\$))').firstMatch(text);
    if (withHusband != null) return withHusband;
    final glued = RegExp('$head([一-鿿]{2,5})(?=([一-鿿]{2})人)').firstMatch(text);
    return glued != null && Genealogy.knownOrigins.contains(glued.group(4))
        ? glued : null;
  }

  /// 外祖(아내의 외가) 이름에서 앞의 본관(지역) 두 글자 제거.
  /// 예) 文化柳承春 → 柳承春,  濟州高 → 高,  丁若萬 → 丁若萬(그대로)
  static String _stripBongwanPrefix(String s) {
    final r = s.trim();
    final ch = r.runes.map(String.fromCharCode).toList();
    // [본관(지역) 2자][성씨 1자][이름…] 구조이면 3번째 글자가 성씨 → 앞 2자 제거.
    // (예: 文化柳承春 → 柳承春, 濟州高 → 高).  丁若萬처럼 3번째가 이름이면 유지.
    // 세 글자가 모두 개인 이름일 수 있다(예: 李承金). 첫 글자도
    // 성씨로 쓰이면 본관인지 단정할 근거가 없으므로 원문을 보존한다.
    if (ch.length == 3 && Genealogy.surnamesHanja.contains(ch[0])) {
      return r;
    }
    if (ch.length >= 3 && Genealogy.surnamesHanja.contains(ch[2])) {
      return ch.sublist(2).join();
    }
    return r;
  }

  static Person? _parsePersonBlock(String block,
      {String? sourceImagePath, String? sourceRawText, String? clanHanja, String? clanHangul}) {
    var t = block.trim();
    if (t.length < 2) return null;
    // 女 대신 婿를 표제로 쓰는 족보도 뒤에 사위 이름을 적는다. 같은 뜻이므로 女와 같은
    // 방법으로 읽고, 원문과 메모에는 婿 표기를 남긴다.
    final inLawHeading = RegExp(r'^([婿壻])\s*(?=[一-鿿□]{2,4}(?:\s|$))').firstMatch(t);

    final dict = HanjaDict.instance;
    final person = Person(
      id: _uuid.v4(),
      sourceImagePath: sourceImagePath,
      rawText: sourceRawText ?? t,
    );
    if (inLawHeading != null) t = '女${t.substring(inLawHeading.end)}';

    // 메모(특이사항) 누적 헬퍼
    void addNote(String s) {
      final v = s.trim();
      if (v.isEmpty) return;
      person.note =
          (person.note == null || person.note!.isEmpty) ? v : '${person.note} / $v';
    }

    if (inLawHeading != null) addNote('${inLawHeading.group(1)} 표제 — 사위 이름으로 적은 딸의 기록');

    // 女夫는 일부 옛 족보의 사위 표기다. 女 다음 이름으로 확정하지 않고
    // 원문을 미분류 구획에 남겨 대상 딸과의 관계를 검토한다.
    if (RegExp(r'^女\s*夫').hasMatch(t)) return null;

    // 본명 없이 별명 표지만 있는 표제는 인물 이름으로 확정하지 않는다.
    if (RegExp(r'^([子男]|[系繼]\s*子)\s*(?:[一二三四五六七八九十]+\s*)?(?:初名|初諱|一名|兒名|異名)(?=\s|$)').hasMatch(t)) {
      return null;
    }

    // 성별 + (차례) + 이름: 子/女 [차례한자] 이름(한자 1~3자)
    // 子/男=아들, 女=딸 + (차례) + 이름(한자 1~3자)
    final nameMatch =
        RegExp('^([子女男]|[系繼]\\s*子)\\s*([一二三四五六七八九十]+)?\\s*([一-鿿□]{1,3}?)(?=\\s|\$|[、。:：;；,，.!?！？「」-]|(?:初名|初諱|一名|兒名|異名)|[出字配生卒墓忌號娶贈系]|[$_gan][$_ji](?:年|[一二三四五六七八九十正閏0-9]|生|卒)|[一二三四五六七八九十百0-9]+世)')
            .firstMatch(t)
        // 女貞淑夫金大韓 · 女權大運安東人처럼 띄어 쓰지 않은 딸·사위 표기.
        ?? _gluedDaughter(t);
    if (nameMatch == null) return null;
    final isFemale = nameMatch.group(1) == '女';
    person.gender = isFemale ? 'F' : 'M';
    final orderChar = nameMatch.group(2);
    var headName = nameMatch.group(3)!;
    // 이름 뒤에 구조 키워드가 붙어버린 경우 잘라낸다 (예: 承勳出 → 承勳)
    for (final kw in const ['出', '字', '配', '生', '卒', '墓', '忌', '號', '娶', '贈', '系']) {
      final ki = headName.indexOf(kw);
      if (ki >= 0) headName = headName.substring(0, ki);
    }
    if (!isFemale && (headName.isEmpty ||
        RegExp(r'^(?:父|祖|曾祖|外祖|判官|通政|[零一二三四五六七八九十百]+世?|[一-鿿]*氏)$')
            .hasMatch(headName))) {
      return null;
    }
    if (!isFemale && RegExp('^[$_gan][$_ji](?:[一二三四五六七八九十百]+)?\$')
        .hasMatch(headName)) {
      return null;
    }

    // 인물 표제에 뒤따르는 구조어·본관·날짜를 본명으로 채택하지 않는다.
    // OCR에서 子 다음에 이름 대신 주석이 붙는 경우를 보수적으로 제외한다.
    if (!isFemale && (headName.endsWith('氏') ||
        headName.endsWith('人') ||
        headName.startsWith('外祖') ||
        headName.startsWith('曾祖') ||
        headName.startsWith('配') ||
        headName.startsWith('墓') ||
        headName.startsWith('忌'))) {
      return null;
    }

    // 차례 숫자가 명시된 경우에만 순서를 부여한다.
    final explicitOrder = orderChar == null ? null : _segaToInt(orderChar);
    final orderLab = (explicitOrder != null && explicitOrder > 0)
        ? (_ordinal[orderChar] ?? '$explicitOrder번째') : '순서 미상';
    person.relation = '$orderLab${isFemale ? '딸' : '아들'}';
    if (explicitOrder != null && explicitOrder > 0) {
      addNote('$orderLab ${isFemale ? '딸' : '아들'}');
    }

    // 配(배우자) 위치 기준으로 본인부 / 배우자부 분리
    final paeIdx = t.indexOf('配');
    final personPart = paeIdx >= 0 ? t.substring(0, paeIdx) : t;
    final spousePart = paeIdx >= 0 ? t.substring(paeIdx) : '';
    // 世孫·世祖는 기준 인물과 문중의 셈법이 필요하므로 世로 확정하지 않는다.
    final segaMatch = RegExp(r'([0-9]+|[一二三四五六七八九十百]+)\s*世(?!\s*[孫祖])')
        .firstMatch(personPart);
    if (segaMatch != null) person.sega = _segaToInt(segaMatch[1]!);
    for (final match in RegExp(r'([0-9]+|[一二三四五六七八九十百]+)\s*(?:世|代)\s*[孫祖]')
        .allMatches(personPart)) {
      addNote('${match.group(0)} — 기준 인물과 셈법 확인 필요');
    }

    // ── 딸(女): 표기된 한자는 남편(사위) 이름, 딸 본인은 이름이 없으므로
    //    아버지(가문) 성을 따라 "○씨" 로 표기한다. 사위 본관(○○人)도 추출.
    //    표기가 본관(○○人)뿐이면 사위 이름은 미상으로 둔다.
    if (isFemale) {
      person.nameHanja = '';
      person.nameHangul = '';
      // 女 다음 첫 이름 토큰만 사위 후보로 사용한다.
      // 본관(安東人)은 별도로 읽고, 뒤따르는 卒/墓/配 등은 포함하지 않는다.
      final body = t.replaceFirst(
          RegExp(r'^女\s*[一二三四五六七八九十]*\s*'), '').trim();
      if ((clanHanja ?? '').isNotEmpty) person.surnameHanja = clanHanja;
      if ((clanHangul ?? '').isNotEmpty) person.surnameHangul = clanHangul;
      final ownName = RegExp(r'^([一-鿿]{1,3}?)(?=\s|$|夫|[가-힣(（]|[生卒墓字])').firstMatch(body);
      final marker = ownName == null ? null
          : _husbandMarker.firstMatch(body.substring(ownName.end));
      if (ownName != null && marker != null) {
        person.nameHanja = ownName.group(1)!;
        person.nameHangul = dict.toHangul(person.nameHanja);
        final printed = marker.group(1) ?? marker.group(2);
        if (printed != null) {
          final (origin, name) = Genealogy.splitOrigin(printed);
          person.spouseBongwan = origin;
          person.spouseHanja = name;
          person.spouseHangul = dict.toHangul(name);
        } else {
          person.spouseHangul = marker.group(3);
        }
        // 夫 앞의 생졸은 딸, 뒤의 생졸은 남편의 기록이다.
        final own = body.substring(ownName.end, ownName.end + marker.start);
        final husbandPart = body.substring(ownName.end + marker.end);
        _applyLifeDates(person, own);
        person.spouseBirth = _writtenDate(husbandPart, '生')?.text
            ?? _matchGanzhiDate(husbandPart, '生')?.label;
        person.spouseDeath = _writtenDate(husbandPart, '卒')?.text
            ?? _matchGanzhiDate(husbandPart, '卒')?.label;
        addNote('딸 본인 이름 뒤에 夫로 남편을 적은 형식입니다. 원문 대조가 필요합니다.');
        return person;
      }
      final husbandMatch = RegExp(r'^(?![一-鿿]*人)([一-鿿□]{1,4})(?=\s|$|[、。:：;；,，.!?！？「」-]|[生卒墓忌配字號娶出系])')
          .firstMatch(body);
      // OCR이 이름과 본관을 붙여 읽은 경우(尹兢秀金海人)는 뒤 두 글자가 알려진
      // 본관일 때만 나눈다.
      final glued = husbandMatch != null ? null
          : RegExp(r'^([一-鿿]{2,5})(?=([一-鿿]{2})人)').firstMatch(body);
      final split = glued != null && Genealogy.knownOrigins.contains(glued.group(2))
          ? glued : null;
      final husband = (husbandMatch ?? split)?.group(1) ?? '';
      final afterHusband = body.substring((husbandMatch ?? split)?.end ?? 0);
      final bgM = RegExp(r'^[\s、。:：;；,，.!?！？「」-]*([一-鿿]{2,3})人').firstMatch(afterHusband);
      if (bgM != null) {
        person.spouseBongwan = bgM.group(1);
      }
      person.spouseHanja = husband.isEmpty ? null : husband;
      person.spouseHangul = husband.isEmpty ? null : dict.toHangul(husband);
      // 女 블록의 父는 사위 부친 후보다. 본손의 아버지로 연결하지 않는다.
      final ancestry = afterHusband.substring(bgM?.end ?? 0);
      final fatherMarker = RegExp(r'(?:^|[\s、。:：;；,，])父\s*')
          .firstMatch(ancestry);
      if (fatherMarker != null) {
        var fatherText = ancestry.substring(fatherMarker.end).trim();
        // 學生의 生을 출생 표기로 오인하지 않도록 관직부터 제거한다.
        while (fatherText.isNotEmpty) {
          final title = _titles.where(fatherText.startsWith).firstOrNull;
          if (title == null) break;
          fatherText = fatherText.substring(title.length).trim();
        }
        final fatherName = RegExp(r'^([一-鿿]{1,4}?)(?=\s|$|[祖配生卒忌墓])')
            .firstMatch(fatherText);
        person.spouseFather = fatherName?.group(1);
      }
      addNote('딸의 개인 이름 미상. 女 뒤 표기는 사위 후보이며 원문 대조가 필요합니다.');
      // 딸의 성은 위에서 가문 성씨를 상속했다 (이름 없음 → 내보내기에서 "○씨")
      return person;
    }

    // ── 아들(子, 본손) ──
    person.nameHanja = headName;
    person.nameHangul = dict.toHangul(headName);

    // 출계·출후·출계(繼) 표기는 본인 기록에서만 찾는다.
    // 대상이 없거나 불분명해도 표지를 보존하고 관계는 자동 생성하지 않는다.
    final chulgye = RegExp(r'出\s*([系后繼])').firstMatch(personPart);
    if (chulgye != null) {
      final marker = '出${chulgye.group(1)}';
      final afterMarker = personPart.substring(chulgye.end);
      final target = RegExp(r'^\s*([一-鿿]{2,4})\s*后').firstMatch(afterMarker);
      if (target != null) {
        final who = target.group(1)!;
        addNote('$marker $who后 — ${dict.toHangul(who)}의 후사(後嗣)로 출계(양자)');
      } else {
        addNote('$marker — 출계 표기, 대상 원문 확인 필요');
      }
    }

    // 입양되어 들어온 기록은 출계와 구분하며 부모 관계를 추측하지 않는다.
    final adoptedIn = RegExp(r'(?<!出)([系繼])\s*子').firstMatch(personPart);
    if (adoptedIn != null &&
        !RegExp(r'出\s*$').hasMatch(personPart.substring(0, adoptedIn.start))) {
      addNote('${adoptedIn.group(1)}子 — 입양 표기 후보, 관계 원문 확인 필요');
    }

    // 生父는 양부와 구별이 필요하다. 이름과 관계는 원문 확인 전 확정하지 않는다.
    if (RegExp(r'生\s*父').hasMatch(personPart)) {
      addNote('生父 표기 — 생부 이름과 관계 원문 확인 필요');
    }

    // 무후는 후사에 관한 기록으로, 자녀의 존재 여부를 확정하지 않는다.
    final noHeir = RegExp(r'[無无]\s*[後后]').firstMatch(personPart);
    if (noHeir != null) {
      addNote('${noHeir.group(0)} 표기 — 후사 관련 원문 확인 필요');
    }

    // 별도 이름은 본명과 구별하여 후보 메모로만 남긴다.
    for (final match in RegExp(
        r'(初名|初諱|一名|兒名|異名)\s*([一-鿿]{1,3}?)(?=\s|$|[、。:：;；,，.!?！？]|[字號配生卒墓忌])')
        .allMatches(personPart)) {
      final marker = match.group(1)!;
      final alternate = match.group(2)!;
      if (RegExp(r'^(?:生父|曾祖|外祖|父|祖|字|號|配|墓|忌|卒|生)').hasMatch(alternate)) {
        continue;
      }
      addNote('$marker $alternate — 별도 이름 후보, 원문 확인 필요');
    }

    // 字 / 號 / 諡號 (본인부에서만). 字는 본명이 아닌 관례명이므로 메모에도 기록.
    final ja = RegExp(r'字\s*([一-鿿]{1,3}?)(?=\s|$|[甲乙丙丁戊己庚辛壬癸][子丑寅卯辰巳午未申酉戌亥]|[配生卒墓忌號娶出系])').firstMatch(personPart);
    if (ja != null) {
      person.ja = ja.group(1);
      addNote('字(자) ${dict.toHangul(ja.group(1)!)}(${ja.group(1)}) — 관례 때 받은 이름(본명 아님)');
    }
    final ho = RegExp(r'(?<!諡)號\s*([一-鿿]{1,3}?)(?=\s|$|[甲乙丙丁戊己庚辛壬癸][子丑寅卯辰巳午未申酉戌亥]|[配生卒墓忌字娶出系])').firstMatch(personPart);
    if (ho != null) person.ho = ho.group(1);
    final siho = RegExp(r'諡號?([一-鿿]{1,3})').firstMatch(personPart);
    if (siho != null) person.siho = siho.group(1);

    // 본인 출생·사망 (干支 + 월·일 선택, 또는 연도를 적은 근래 형식)
    _applyLifeDates(person, personPart);
    // 忌(기일) — 연도 미상, 월·일만
    final gi = RegExp(
            r'忌\s*([正冬臘腊閏零一二三四五六七八九十百○0-9]{1,4}月\s*[初廿卄念卅零一二三四五六七八九十○0-9]{1,4}日)')
        .firstMatch(personPart);
    if (gi != null && person.deathDateLunar == null) {
      person.deathDateLunar = '忌 ${gi.group(1)} (연도 미상)';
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
    // 좌향: ○坐○向 (있을 때만)
    final jwa = RegExp(r'([一-鿿])坐([一-鿿])向').firstMatch(personPart);
    if (jwa != null) {
      person.burialOrientation = '${jwa.group(1)}坐${jwa.group(2)}向';
    }

    // ── 配 (배우자/처가 계열) ──
    if (spousePart.isNotEmpty) {
      final pae = RegExp(
              r'配\s*([一-鿿]{1,4}[郡州府])?\s*([一-鿿]{1,8}氏)')
          .firstMatch(spousePart);
      if (pae != null) {
        // 본관이 郡/州/府로 끝나지 않더라도 확인된 조합은 분리한다.
        // 그 밖의 붙여 쓴 표기는 임의로 마지막 글자를 성씨로 확정하지 않는다.
        final origin = Genealogy.originOfClanLabel(pae.group(2)!);
        person.spouseBongwan = pae.group(1) ?? origin;
        person.spouseHanja = pae.group(2);
        person.spouseHangul = dict.toHangul(pae.group(2)!);
        // 아내는 이름을 거의 기록하지 않으므로 본관+성씨를 메모에 보존
        if ((pae.group(1) ?? '').isNotEmpty) {
          addNote('아내 본관: ${pae.group(1)}${pae.group(2)} '
              '(${dict.toHangul(pae.group(1)! + pae.group(2)!)})');
        }
      }
      // 배우자 출생/사망
      person.spouseBirth = _matchGanzhiDate(spousePart, '生')?.label
          ?? _writtenDate(spousePart, '生')?.text;
      person.spouseDeath = _matchGanzhiDate(spousePart, '卒')?.label
          ?? _writtenDate(spousePart, '卒')?.text;
      final spouseGi = RegExp(r'忌\s*([正冬臘腊閏零一二三四五六七八九十百○0-9]{1,4}月\s*[初廿卄念卅零一二三四五六七八九十○0-9]{1,4}日)')
          .firstMatch(spousePart);
      if (person.spouseDeath == null && spouseGi != null) {
        person.spouseDeath = '忌 ${spouseGi[1]} (연도 미상)';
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

      // 外祖(외가) — 자체 성씨 보유 → 앞 본관(지역) 두 글자만 제거
      final outer = grab(RegExp((_usesBingMarker(spousePart) ? r'(?:聘\s*)?' : '') + r'外祖\s*([一-鿿]{2,6}?)(?=\s|$|[·父祖配生卒忌墓]|曾祖)'));
      person.spouseMaternalGrandfather =
          outer == null ? null : _stripBongwanPrefix(outer);
      // 曾祖/祖/父(친가 직계) — 관직·품계 제거(아내 성씨는 내보내기에서 부여)
      final gGf = grab(RegExp(r'曾祖\s*([一-鿿]{2,5}?)(?=\s|$|[·父祖配生卒忌墓]|外祖)'));
      person.spouseGreatGrandfather = gGf == null
          ? null : _stripDongji(_stripTitle(gGf), addNote);
      final gf = grab(RegExp(r'祖\s*([一-鿿]{2,4}?)(?=\s|$|[·父配生卒忌墓]|曾祖|外祖)'));
      person.spouseGrandfather = gf == null
          ? null : _stripDongji(_stripTitle(gf), addNote);
      final fa = grab(RegExp(r'父\s*([一-鿿]{1,4}?)(?=\s|$|[·祖配生卒忌墓]|曾祖|外祖)'));
      person.spouseFather = fa == null
          ? null : _stripDongji(_stripTitle(fa), addNote);
      // 同知는 이름 후보이거나 관직 표기일 수 있어 원문 확인이 필요하다.
      if ([fa, gf, gGf].contains('同知')) {
        addNote('처가 조상의 同知: 이름 또는 관직 여부 원문 확인 필요');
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
      }
    }

    // 성(姓) 분리 — 본인 이름은 외자/이름만(예: 格) → 가문 성씨 상속
    // 子 뒤는 이름이다. 첫 글자가 金·安 등이어도 성씨라고 추측하지 않는다.
    person.surnameHanja = clanHanja;
    person.surnameHangul = clanHangul;

    return person;
  }

  static void _applyLifeDates(Person person, String part) {
    person.birthDateLunar = _matchGanzhiDate(part, '生')?.label;
    person.deathDateLunar = _matchGanzhiDate(part, '卒')?.label;
    if (person.birthDateLunar == null) {
      final written = _writtenDate(part, '生');
      person.birthDateSolar = written?.solar;
      person.birthDateLunar = written?.solar == null ? written?.text : null;
    }
    if (person.deathDateLunar == null) {
      final written = _writtenDate(part, '卒');
      person.deathDateSolar = written?.solar;
      person.deathDateLunar = written?.solar == null ? written?.text : null;
    }
    person.birthDateLunar ??= person.birthDateSolar == null
        ? _markedGanzhiYear(part, '生') : null;
    person.deathDateLunar ??= person.deathDateSolar == null
        ? _markedGanzhiYear(part, '卒') : null;
  }

  /// 한글로 풀어 쓴 기록은 `卒 壬辰년`처럼 표지를 앞에 적는다. 앞에 붙은 왕력은
  /// 원문에 남아 있으며, 월·일은 음력·양력을 알 수 없어 연도만 옮긴다.
  static String? _markedGanzhiYear(String part, String marker) {
    final match = RegExp('$marker[^生卒墓配忌0-9]{0,14}?([$_gan][$_ji])\\s*년')
        .firstMatch(part);
    return match == null || !LunarService.isValidGanzhi(match[1]!)
        ? null : '${match[1]}年 $marker';
  }

  /// 표지가 앞에 오고 서기 연도를 적은 근래 족보 형식:
  /// `生 癸酉 1933년 陰6월17일`, `卒 庚辰 2000년 陽12월10일`.
  /// 陽으로 적힌 날짜만 양력 값으로 돌려주고, 나머지는 적힌 그대로 둔다.
  static ({String text, String? solar})? _writtenDate(String part, String marker) {
    final m = RegExp('$marker\\s*(?:([$_gan][$_ji])\\s*)?([12][0-9]{3})\\s*년'
        r'(?:\s*([陰陽])?\s*([0-9]{1,2})\s*월\s*([0-9]{1,2})\s*일)?').firstMatch(part);
    if (m == null) return null;
    final year = m.group(2)!;
    final month = int.tryParse(m.group(4) ?? '');
    final day = int.tryParse(m.group(5) ?? '');
    if (month != null && (month < 1 || month > 12 || day! < 1 || day > 31)) return null;
    final text = [
      if (m.group(1) != null) m.group(1)!,
      '$year년',
      if (month != null) '${m.group(3) ?? ''}$month월 $day일',
    ].join(' ');
    String two(int n) => n.toString().padLeft(2, '0');
    return (text: text, solar: month != null && m.group(3) == '陽'
        ? '$year-${two(month)}-${two(day!)}' : null);
  }

  /// 干支(+月日) + 接尾(生/卒) 매칭. 월·일은 선택.
  static _GzDate? _matchGanzhiDate(String text, String suffix) {
    final re = RegExp(
        '([$_gan][$_ji])年?\\s*(?:((?:閏)?[正冬臘腊零一二三四五六七八九十百○0-9]{1,3}月\\s*[初廿卄念卅零一二三四五六七八九十○0-9]{1,3}日))?\\s*$suffix');
    final m = re.firstMatch(text);
    if (m == null) return null;
    final gz = m.group(1)!;
    final md = m.group(2)?.replaceAll(RegExp(r'\s+'), '');
    final label = md != null ? '$gz年 $md $suffix' : '$gz年 $suffix';
    return _GzDate(gz, label);
  }

  /// 한자/아라비아 숫자 세(世) → 정수.
  static int? _segaToInt(String s) {
    final a = int.tryParse(s);
    if (a != null) return a;
    const m = {'一':1,'二':2,'三':3,'四':4,'五':5,'六':6,'七':7,'八':8,'九':9};
    if (s == '十') return 10;
    if (s.length == 1) return m[s];
    if (s.length == 2 && s[0] == '十') return 10 + (m[s[1]] ?? 0);
    if (s.length == 2 && s[1] == '十') return (m[s[0]] ?? 0) * 10;
    if (s.length == 3 && s[1] == '十') return (m[s[0]] ?? 0) * 10 + (m[s[2]] ?? 0);
    return null;
  }
}

class _GzDate {
  final String ganzhi;
  final String label;
  _GzDate(this.ganzhi, this.label);
}
