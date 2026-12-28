/// Plain-Korean readings of short jokbo record phrases (dates, grave
/// orientation). A reading is a help for the reviewer: it never replaces the
/// source text, and it returns null rather than guess at anything it cannot
/// read completely.
class JokboReading {
  static const _stems = '甲乙丙丁戊己庚辛壬癸';
  static const _branches = '子丑寅卯辰巳午未申酉戌亥';
  static const _stemReads = ['갑', '을', '병', '정', '무', '기', '경', '신', '임', '계'];
  static const _branchReads = ['자', '축', '인', '묘', '진', '사', '오', '미', '신', '유', '술', '해'];
  static const _digits = {
    '一': 1, '二': 2, '三': 3, '四': 4, '五': 5,
    '六': 6, '七': 7, '八': 8, '九': 9,
  };
  static const _events = {
    '生': '출생', '卒': '사망', '歿': '사망', '没': '사망', '終': '사망',
    '忌': '기일',
  };

  /// Reads a whole number written with Han numerals, 1 to 39:
  /// 三, 十, 十三, 二十, 二十八, 廿八, 卄八, 三十. Null for anything else.
  static int? _number(String text) {
    final t = text.replaceFirst(RegExp(r'^[廿卄念]'), '二十')
        .replaceFirst(RegExp(r'^卅'), '三十');
    if (t.isEmpty) return null;
    if (_digits.containsKey(t)) return _digits[t];
    final match = RegExp(r'^([二三])?十([一二三四五六七八九])?$').firstMatch(t);
    if (match == null) return null;
    final tens = match[1] == null ? 1 : _digits[match[1]]!;
    final ones = match[2] == null ? 0 : _digits[match[2]]!;
    return tens * 10 + ones;
  }

  static int? _month(String text) => switch (text) {
        '正' => 1,
        '冬' || '至' => 11,
        '臘' || '腊' => 12,
        _ => _number(text),
      };

  /// The sexagenary year, if [text] starts with a valid one (stem and branch
  /// of the same parity), as `경신년`.
  static String? ganzhiYear(String text) {
    if (text.length < 2) return null;
    final stem = _stems.indexOf(text[0]);
    final branch = _branches.indexOf(text[1]);
    if (stem < 0 || branch < 0 || stem % 2 != branch % 2) return null;
    return '${_stemReads[stem]}${_branchReads[branch]}년';
  }

  /// `庚申八月三日卒` → `경신년 8월 3일 사망`; `甲子生` → `갑자년 출생`;
  /// `忌四月十三` → `기일 4월 13일`; `閏三月初五日卒` → `윤3월 5일 사망`.
  /// Months and days are lunar as written; no solar year is inferred.
  static String? date(String? raw) {
    final text = (raw ?? '').replaceAll(RegExp(r'\s+'), '');
    if (text.isEmpty) return null;
    final match = RegExp(
      r'^(忌)?'
      r'([甲乙丙丁戊己庚辛壬癸][子丑寅卯辰巳午未申酉戌亥])?年?'
      r'(?:(閏)?([正冬至臘腊一二三四五六七八九十]{1,3})月)?'
      r'(?:初?([一二三四五六七八九十廿卄念卅]{1,3})日?)?'
      r'(生|卒|歿|没|終|忌)?$',
    ).firstMatch(text);
    if (match == null) return null;
    final leadingGi = match[1] != null;
    final yearText = match[2];
    final leap = match[3] != null;
    final monthText = match[4];
    final dayText = match[5];
    final eventText = match[6];
    if (leadingGi && (yearText != null || eventText != null)) return null;
    // A day needs its month; a bare number is not a date.
    if (dayText != null && monthText == null) return null;
    if (yearText == null && monthText == null) return null;
    final parts = <String>[];
    if (leadingGi) parts.add('기일');
    if (yearText != null) {
      final year = ganzhiYear(yearText);
      if (year == null) return null;
      parts.add(year);
    }
    if (monthText != null) {
      final month = _month(monthText);
      if (month == null || month < 1 || month > 12) return null;
      var monthDay = '${leap ? '윤' : ''}$month월';
      if (dayText != null) {
        final day = _number(dayText);
        if (day == null || day < 1 || day > 30) return null;
        monthDay = '$monthDay $day일';
      }
      parts.add(monthDay);
    }
    if (eventText != null) {
      final event = _events[eventText]!;
      if (event == '기일') {
        parts.insert(0, '기일');
      } else {
        parts.add(event);
      }
    }
    return parts.join(' ');
  }

  // The 24 grave directions, clockwise from north (壬 = 345°, 子 = 0°).
  static const _mountains = '子癸丑艮寅甲卯乙辰巽巳丙午丁未坤申庚酉辛戌乾亥壬';
  static const _mountainReads = [
    '자', '계', '축', '간', '인', '갑', '묘', '을', '진', '손', '사', '병',
    '오', '정', '미', '곤', '신', '경', '유', '신', '술', '건', '해', '임',
  ];
  static const _compass = ['북', '북동', '동', '남동', '남', '남서', '서', '북서'];

  static const _graveNotes = {
    '合窆': '합폄(부부 합장)', '合葬': '합장', '合墓': '합장', '合封': '합장',
    '各葬': '각장(따로 모심)', '各窆': '각장(따로 모심)',
    '雙墳': '쌍분', '双墳': '쌍분', '墓上同': '묘가 위와 같음',
    '祔葬': '부장(조상 묘 곁에 모심)',
  };

  static String _bearing(int index) =>
      _compass[(((index * 15) + 22) ~/ 45) % 8];

  /// `子坐午向` → `자좌오향 (북쪽을 등지고 남쪽을 향함)`. `子坐` alone gives
  /// the back direction only. Directions are the 8-point nearest of the
  /// 24-direction ring; null for anything else.
  static String? orientation(String? raw) {
    final text = (raw ?? '').replaceAll(RegExp(r'\s+'), '');
    final match = RegExp(r'^(.)坐(?:(.)向)?(?:原|之原)?$').firstMatch(text);
    if (match == null) return null;
    final back = _mountains.indexOf(match[1]!);
    if (back < 0) return null;
    final reading = StringBuffer('${_mountainReads[back]}좌');
    if (match[2] == null) {
      return '$reading (${_bearing(back)}쪽을 등짐)';
    }
    final front = _mountains.indexOf(match[2]!);
    // The facing direction is opposite the back on the ring.
    if (front < 0 || (front - back).abs() != 12) return null;
    reading.write('${_mountainReads[front]}향');
    return '$reading (${_bearing(back)}쪽을 등지고 ${_bearing(front)}쪽을 향함)';
  }

  /// Any reading that applies to one field value, for display beside it.
  static String? any(String? raw) {
    // The parser marks a death anniversary written without a year.
    final text = (raw ?? '').replaceFirst(RegExp(r'\s*\(연도 미상\)\s*$'), '').trim();
    if (text.isEmpty) return null;
    final direct = date(text) ?? orientation(text);
    if (direct != null) return direct;
    // A burial place often ends with its orientation, and a shared grave is
    // noted after it: 墓 ○○ 子坐, 墓 ○○ 壬坐合窆.
    final place = text.replaceAll(RegExp(r'\s+'), '');
    final tail = RegExp(r'(.坐(?:.向)?)(?:之?原)?(?:合窆|合葬|合墓|合封|雙墳|双墳|雙窆|各葬|各窆|祔葬|祔|祔左|祔右)*$')
        .firstMatch(place);
    final facing = tail == null ? null : orientation(tail[1]);
    final graves = [
      for (final entry in _graveNotes.entries)
        if (place.contains(entry.key)) entry.value,
    ];
    if (facing == null && graves.isEmpty) return null;
    return [if (facing != null) facing, ...graves].join(' · ');
  }
}
