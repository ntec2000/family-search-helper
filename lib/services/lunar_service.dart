import 'package:lunar/lunar.dart';

/// 만세력(음력↔양력 + 60갑자) 변환 서비스
class LunarService {
  /// 양력 → 음력 정보
  /// returns: { 'lunar_date': '己巳年九月初七日', 'ganzhi_year': '己巳', ... }
  static Map<String, String> solarToLunar(DateTime solar) {
    final s = Solar.fromYmd(solar.year, solar.month, solar.day);
    final l = s.getLunar();
    return {
      'lunar_year': l.getYearInChinese(),
      'lunar_month': l.getMonthInChinese(),
      'lunar_day': l.getDayInChinese(),
      'ganzhi_year': l.getYearInGanZhi(),
      'ganzhi_month': l.getMonthInGanZhi(),
      'ganzhi_day': l.getDayInGanZhi(),
      'animal': l.getYearShengXiao(),
      'lunar_text':
          '${l.getYearInGanZhi()}年 ${l.getMonthInChinese()}月 ${l.getDayInChinese()}日',
    };
  }

  /// 음력 → 양력
  static DateTime lunarToSolar(int year, int month, int day,
      {bool isLeap = false}) {
    final l = Lunar.fromYmd(year, isLeap ? -month : month, day);
    final s = l.getSolar();
    return DateTime(s.getYear(), s.getMonth(), s.getDay());
  }

  /// 干支(예: "乙卯")로부터 가능한 양력 연도 목록 추정
  /// 60갑자는 60년 주기. 시작연도 ~ 현재까지 일치하는 연도들 반환.
  static List<int> estimateYearsFromGanzhi(String ganzhi,
      {int from = 1000, int to = 2100}) {
    final results = <int>[];
    for (int y = from; y <= to; y++) {
      final l = Solar.fromYmd(y, 6, 15).getLunar();
      if (l.getYearInGanZhi() == ganzhi) results.add(y);
    }
    return results;
  }

  /// 원문 시작에 연도로 명시된 간지만 인식한다. 간지 일·월은 제외한다.
  static String? explicitYearGanzhi(String raw) {
    final match = RegExp(r'^\s*([甲乙丙丁戊己庚辛壬癸][子丑寅卯辰巳午未申酉戌亥])(?=\s*(?:年|生|卒|[正冬臘閏零一二三四五六七八九十百○0-9]+月|$))')
        .firstMatch(raw);
    final value = match?.group(1);
    return value == null ? null : normalizeGanzhi(value);
  }

  /// 간지와 기준 연도로 서기 연도 후보를 추정한다.
  /// 기준 연도는 확인된 조상 기록 또는 사용자가 검토한 세대 추정값이어야 한다.
  /// 60년마다 반복되므로 정확한 날짜로 확정하지 않고 about 표기로 반환한다.
  static String? approximateYear(String rawGanzhi, {int? referenceYear,
      int from = 1000, int to = 2100, int maxDistance = 45}) {
    if (referenceYear == null) return null;
    final gz = explicitYearGanzhi(rawGanzhi);
    if (gz == null) return null;
    final candidates = estimateYearsFromGanzhi(gz, from: from, to: to);
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final da = (a - referenceYear).abs();
      final db = (b - referenceYear).abs();
      return da != db ? da.compareTo(db) : a.compareTo(b);
    });
    final nearestDistance = (candidates.first - referenceYear).abs();
    if (nearestDistance > maxDistance) return null;
    // 동일하게 가까운 연도가 둘이면 어느 쪽인지 알 수 없다.
    if (candidates.length > 1 &&
        (candidates[1] - referenceYear).abs() == nearestDistance) {
      return null;
    }
    return 'about ${candidates.first}';
  }

  /// 기준 인물의 출생 연도와 같은 기준의 世 차이로 양방향 추정한다.
  /// 世와 世孫의 기산 방식이 확인되지 않았다면 호출하지 않는다.
  static String? approximateYearByGeneration({
    required int? ancestorBirthYear,
    required int? ancestorGeneration,
    required int? personGeneration,
    int yearsPerGeneration = 30,
  }) {
    if (ancestorBirthYear == null || ancestorGeneration == null ||
        personGeneration == null || ancestorGeneration <= 0 ||
        personGeneration <= 0 || yearsPerGeneration < 20 ||
        yearsPerGeneration > 40 || ancestorBirthYear <= 0 ||
        ancestorBirthYear > 9999) {
      return null;
    }
    final year = ancestorBirthYear +
        (personGeneration - ancestorGeneration) * yearsPerGeneration;
    if (year <= 0 || year > 9999) return null;
    return 'about $year';
  }

  /// 천간(天干) 10
  static const tianGan = ['甲', '乙', '丙', '丁', '戊', '己', '庚', '辛', '壬', '癸'];

  /// 지지(地支) 12
  static const diZhi = ['子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥'];

  /// 천간 한글 음 (甲=갑 …)
  static const tianGanKor = ['갑', '을', '병', '정', '무', '기', '경', '신', '임', '계'];

  /// 지지 한글 음 (子=자 …)
  static const diZhiKor = ['자', '축', '인', '묘', '진', '사', '오', '미', '신', '유', '술', '해'];

  static bool isValidGanzhi(String s) {
    if (s.length != 2) return false;
    final stem = tianGan.indexOf(s[0]);
    final branch = diZhi.indexOf(s[1]);
    return stem >= 0 && branch >= 0 && stem % 2 == branch % 2;
  }

  /// 한글/한자 혼용 간지 입력을 표준 干支(한자 2자)로 정규화.
  /// 예) "갑오년" → "甲午", "갑오" → "甲午", "甲午年" → "甲午", "甲午" → "甲午"
  /// 인식 불가 시 null.
  static String? normalizeGanzhi(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    // 뒤따르는 '년' / '年' / 공백 제거
    s = s.replaceAll(RegExp(r'[년年\s]'), '');
    if (s.length != 2) return null;
    final g0 = s[0];
    final j0 = s[1];

    // 이미 한자
    final ganHanja = tianGan.contains(g0)
        ? g0
        : (tianGanKor.contains(g0) ? tianGan[tianGanKor.indexOf(g0)] : null);
    final jiHanja = diZhi.contains(j0)
        ? j0
        : (diZhiKor.contains(j0) ? diZhi[diZhiKor.indexOf(j0)] : null);

    if (ganHanja == null || jiHanja == null) return null;
    final gz = '$ganHanja$jiHanja';
    // 60갑자 유효성: 천간·지지 인덱스 패리티가 맞아야 실제 간지
    final gi = tianGan.indexOf(ganHanja);
    final ji = diZhi.indexOf(jiHanja);
    if ((gi % 2) != (ji % 2)) return null; // 불가능한 조합 (예: 甲丑)
    return gz;
  }

  /// 한글/한자 혼용 간지 입력 → 추정 양력 연도 목록 (#8)
  static List<int> estimateYearsFromInput(String input,
      {int from = 1000, int to = 2100}) {
    final gz = normalizeGanzhi(input);
    if (gz == null) return const [];
    return estimateYearsFromGanzhi(gz, from: from, to: to);
  }
}
