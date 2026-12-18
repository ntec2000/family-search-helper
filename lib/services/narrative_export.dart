import '../models/person.dart';
import 'genealogy.dart';
import 'hanja_dict.dart';
import 'jokbo_reading.dart';
import 'spouse_parent_text.dart';
import 'unknown_spouse_name.dart';

/// 인물별 서술형 정리(본인 → 아내 → 처가 → 자녀 → 딸·사위 순).
/// 저장된 필드와 사람이 연결한 부모 ID만 사용한다. 원문에 없는 이름·날짜·관계를
/// 만들지 않고, 비어 있으면 '정보 미상'·'기록 없음'으로 적는다.
/// 첫째·둘째는 같은 부친에 연결된 자녀의 기록 순서이며 출생 순서를 확정하지 않는다.
class NarrativeExport {
  static const _ordinals = ['첫째', '둘째', '셋째', '넷째', '다섯째',
    '여섯째', '일곱째', '여덟째', '아홉째', '열째'];
  static final _continuation = RegExp(
      r'見下|見後|見次|下見|續見|接下|移錄|[一二三四五六七八九十]+\s*卷\s*[一二三四五六七八九十百〇零0-9]+');

  static String _ordinal(int index) =>
      index < _ordinals.length ? _ordinals[index] : '${index + 1}번째';

  static String _t(String? value) => (value ?? '').trim();

  /// 한글 이름(한자) — 한글 성+이름, 한자는 기록된 이름 그대로.
  static String _name(Person p) {
    final hanja = _t(p.nameHanja);
    final hangul = _t(p.nameHangul).isNotEmpty
        ? _t(p.nameHangul) : HanjaDict.instance.toHangul(hanja);
    final surname = _t(p.surnameHangul);
    final full = surname.isNotEmpty && hangul.isNotEmpty && !hangul.startsWith(surname)
        ? '$surname$hangul' : hangul;
    if (full.isEmpty && hanja.isEmpty) return p.displayName;
    if (hanja.isEmpty) return full;
    return full.isEmpty ? hanja : '$full($hanja)';
  }

  static String _short(Person p) {
    final hanja = _t(p.nameHanja);
    final hangul = _t(p.nameHangul).isNotEmpty
        ? _t(p.nameHangul) : HanjaDict.instance.toHangul(hanja);
    final surname = _t(p.surnameHangul);
    if (hangul.isEmpty) return p.displayName;
    return surname.isNotEmpty && !hangul.startsWith(surname) ? '$surname$hangul' : hangul;
  }

  /// The source text with a plain-Korean reading beside it when one applies.
  static String _read(String text) {
    final reading = JokboReading.any(text);
    return reading == null || reading == text ? text : '$text (풀이: $reading)';
  }

  static String _lifeLine(String? birth, String? death) {
    final b = _read(_t(birth)), d = _read(_t(death));
    if (b.isEmpty && d.isEmpty) return '출생 · 사망: 정보 미상';
    return '출생 · 사망: ${b.isEmpty ? '출생 정보 미상' : b} · '
        '${d.isEmpty ? '사망 정보 미상' : d}';
  }

  static String build(List<Person> people) {
    final byId = {for (final p in people) p.id: p};
    final children = <String, List<Person>>{};
    for (final p in people) {
      final father = p.fatherId;
      if (father != null && byId.containsKey(father)) {
        children.putIfAbsent(father, () => []).add(p);
      }
    }
    final buf = StringBuffer()
      ..writeln('족보 인물별 정리')
      ..writeln('※ 첫째·둘째는 족보에 적힌 기록 순서이며 출생 순서를 확정한 것이 아닙니다.')
      ..writeln('※ 「○○의 부인」은 원문에 이름이 없어 만든 표시명입니다.')
      ..writeln();
    final visited = <String>{};
    // 부친이 목록에 없는 인물부터 세대 순으로 내려간다.
    var level = people.where((p) => !byId.containsKey(p.fatherId)).toList();
    while (level.isNotEmpty) {
      final next = <Person>[];
      for (final p in level) {
        if (!visited.add(p.id)) continue;
        _writePerson(buf, p, byId, children);
        next.addAll(children[p.id] ?? const []);
      }
      level = next;
    }
    return buf.toString().trimRight();
  }

  static void _writePerson(StringBuffer buf, Person p, Map<String, Person> byId,
      Map<String, List<Person>> children) {
    final father = byId[p.fatherId];
    final female = p.gender == 'F';
    String heading;
    if (father != null) {
      final siblings = (children[father.id] ?? const [])
          .where((c) => (c.gender == 'F') == female).toList();
      final role = female ? '딸' : '아들';
      heading = '${_short(father)}의 ${_ordinal(siblings.indexOf(p))} $role 이름: ';
    } else {
      heading = '이름: ';
    }
    final hasPersonalName = _t(p.nameHanja).isNotEmpty || _t(p.nameHangul).isNotEmpty;
    buf.writeln(female && !hasPersonalName
        ? '$heading${p.displayName} (이름 미기재)' : '$heading${_name(p)}');
    buf.writeln(_lifeLine(p.birthDateLunar ?? p.birthDateSolar,
        p.deathDateLunar ?? p.deathDateSolar));
    if (!female || _t(p.burialPlace).isNotEmpty) {
      final orientation = _t(p.burialOrientation);
      buf.writeln('매장지: ${_t(p.burialPlace).isEmpty ? '기록 없음'
          : _read('${_t(p.burialPlace)}${orientation.isEmpty ? '' : ' $orientation'}')}');
    }
    if (father == null && _t(p.relation).isNotEmpty) buf.writeln(_t(p.relation));
    final notes = [
      if (_t(p.ja).isNotEmpty) '자(字)는 ${_t(p.ja)}',
      if (_t(p.ho).isNotEmpty) '호(號)는 ${_t(p.ho)}',
      if (_t(p.note).isNotEmpty) _t(p.note),
    ];
    if (notes.isNotEmpty) buf.writeln('특이사항: ${notes.join(' · ')}');
    final continuation = _continuation.firstMatch(p.rawText ?? '');
    if (continuation != null) {
      buf.writeln('다른 페이지 이어짐 표기: ${continuation[0]} (원문에서 확인)');
    }
    if (female) {
      _writeHusband(buf, p);
    } else {
      _writeWife(buf, p);
    }
    buf.writeln();
  }

  static void _writeHusband(StringBuffer buf, Person p) {
    final self = p.displayName;
    final husband = _t(p.spouseHanja);
    final reading = _t(p.spouseHangul).isNotEmpty
        ? _t(p.spouseHangul) : HanjaDict.instance.toHangul(husband);
    buf.writeln('$self의 남편 이름: ${husband.isEmpty ? '기록 없음' : '$reading($husband)'}');
    final origin = _t(p.spouseBongwan);
    buf.writeln('남편 가족 정보: ${origin.isEmpty ? '기록 없음' : origin}');
  }

  static void _writeWife(StringBuffer buf, Person p) {
    if (!UnknownSpouseName.hasSpouseEvidence(p)) return;
    final self = _short(p);
    final wifeHanja = _t(p.spouseHanja);
    final wife = UnknownSpouseName.hasPersonalNameCandidate(p)
        ? (_t(p.spouseHangul).isNotEmpty ? _t(p.spouseHangul)
            : HanjaDict.instance.toHangul(wifeHanja))
        : (UnknownSpouseName.wifeDisplayName(p) ?? '이름 미상');
    final origin = [
      if (_t(p.spouseBongwan).isNotEmpty) _t(p.spouseBongwan),
      if (wifeHanja.isNotEmpty) wifeHanja,
    ].join(' ');
    buf.writeln();
    buf.writeln('$self의 아내 이름: $wife${origin.isEmpty ? '' : ', $origin'}');
    buf.writeln(_lifeLine(p.spouseBirth, p.spouseDeath));
    final surname = Genealogy.spouseSurname(p.spouseHanja);
    String relative(String? raw) {
      final name = _t(raw);
      if (name.isEmpty) return '';
      final full = SpouseParentText.candidatePaternalName(p, name);
      final reading = HanjaDict.instance.toHangul(full);
      return reading.isEmpty || reading == full ? full : '$reading($full)';
    }
    final lines = <String>[
      if (_t(p.spouseFather).isNotEmpty)
        '처의 아버지(장인) 이름: ${relative(p.spouseFather)} / 부인이름: '
            '${_t(p.spouseMother).isNotEmpty ? _t(p.spouseMother)
                : '${relative(p.spouseFather)}의 부인'}',
      if (_t(p.spouseGrandfather).isNotEmpty)
        '할아버지(장인의 아버지) 이름: ${relative(p.spouseGrandfather)} / 부인이름: '
            '${relative(p.spouseGrandfather)}의 부인',
      if (_t(p.spouseGreatGrandfather).isNotEmpty)
        '증조할아버지(장인의 조부) 이름: ${relative(p.spouseGreatGrandfather)} / 부인이름: '
            '${relative(p.spouseGreatGrandfather)}의 부인',
      // 외조부는 아내 성씨가 아니므로 기록된 이름 그대로 쓴다.
      if (_t(p.spouseMaternalGrandfather).isNotEmpty)
        '처의 외할아버지 이름: ${_t(p.spouseMaternalGrandfather)} / 부인이름: '
            '${_t(p.spouseMaternalGrandfather)}의 부인',
    ];
    if (lines.isNotEmpty) {
      buf.writeln();
      buf.writeln('$self의 처가 가족 정보${surname == null ? '' : '(아내 ${surname.$2}씨의 가족)'}');
      lines.forEach(buf.writeln);
    }
  }
}
