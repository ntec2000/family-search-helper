import '../models/person.dart';

/// 추출한 인물 이름 목록을 CSV로 내보내기 (v3.1).
///
/// 패밀리서치 기록 완성을 돕는 자료 추출용: 엑셀·구글 시트에서 열어
/// 이름·생졸·배우자를 한눈에 확인하고, 수동 입력 자료로 쓸 수 있다.
/// 한글이 깨지지 않도록 UTF-8 BOM을 붙인다.
class NameListExport {
  static const List<String> _header = [
    '세(世)', '관계', '성별', '성(한글)', '성(한자)', '이름(한글)', '이름(한자)',
    '자(字)', '호(號)', '출생', '사망', '배우자', '배우자 본관', '장인',
    '묘 위치', '좌향', '메모', '확인 필요', '원문',
  ];

  static String toCsv(List<Person> persons) {
    final buf = StringBuffer();
    buf.write('﻿'); // UTF-8 BOM (엑셀 한글 깨짐 방지)
    buf.writeln(_header.map(_escape).join(','));
    for (final p in persons) {
      final row = <String>[
        p.sega?.toString() ?? '',
        p.relation ?? '',
        p.gender == 'M' ? '남' : (p.gender == 'F' ? '여' : ''),
        p.surnameHangul ?? '',
        p.surnameHanja ?? '',
        // 딸은 이름이 없으므로 "○씨"로 표기한다(족보 규칙).
        p.gender == 'F' && p.nameHangul.isEmpty
            ? '${p.surnameHangul ?? ''}씨'
            : p.nameHangul,
        p.nameHanja,
        p.ja ?? '',
        p.ho ?? '',
        p.birthDateSolar ?? p.birthDateLunar ?? '',
        p.deathDateSolar ?? p.deathDateLunar ?? '',
        p.spouseHangul ?? p.spouseHanja ?? '',
        p.spouseBongwan ?? '',
        p.spouseFather ?? '',
        p.burialPlace ?? '',
        p.burialOrientation ?? '',
        p.note ?? '',
        p.reviewFlags.join('; '),
        p.rawText ?? '',
      ];
      buf.writeln(row.map(_escape).join(','));
    }
    return buf.toString();
  }

  static String _escape(String v) {
    if (v.contains(',') || v.contains('"') || v.contains('\n')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }
}
