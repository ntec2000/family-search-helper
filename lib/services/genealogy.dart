import 'romanizer.dart';
import '../models/person.dart';

/// v2.2 — 성(姓)/이름 분리, 성씨 상속, 세대 기반 연도 추정 등 가계도 계산 로직.
/// 순수 Dart(플러터 비의존) — 단위 시뮬레이션(테스트) 가능.
class Genealogy {
  Genealogy._();

  /// 출생/사망지 미상 시 기본값.
  static const defaultPlace = '대한민국';
  static const defaultPlaceRoman = 'Republic of Korea';

  /// 한 세대 평균 연수 (출생연도 추정 기준).
  static const generationYears = 30;

  /// 흔한 한국 성씨 — 한자.
  static const surnamesHanja = <String>{
    '金','李','朴','崔','鄭','姜','趙','尹','張','林','韓','吳','徐','申','權','黃',
    '安','宋','全','洪','柳','高','文','孫','白','許','盧','南','沈','禹','具','閔',
    '劉','羅','池','車','朱','郭','成','方','桂','都','咸','卞','廉','梁','表','馬',
    '蔡','元','千','玄','明','邊','嚴','蘇','陳','丁','魏','石','宣','薛','卓','周',
    '延','秋','睦','陰','夫','余','印','諸','楊','王','陸','章','尚','孟','潘','奇',
  };

  /// 흔한 한국 성씨 — 한글.
  static const surnamesHangul = <String>{
    '김','이','박','최','정','강','조','윤','장','임','한','오','서','신','권','황',
    '안','송','전','홍','류','유','고','문','손','백','허','노','남','심','우','구',
    '민','라','지','차','주','곽','성','방','계','도','함','변','염','양','표','마',
    '채','원','천','현','명','엄','소','진','위','석','선','설','탁','연','추','목',
    '음','부','여','인','제','맹','반','기','왕','육',
  };

  /// 대표 성씨 한자 → 한글 (순수 Dart 내장 — 사전 미로드 환경에서도 동작).
  static const surnameHanjaToHangul = <String, String>{
    '金':'김','李':'이','朴':'박','崔':'최','鄭':'정','姜':'강','趙':'조','尹':'윤',
    '張':'장','林':'임','韓':'한','吳':'오','徐':'서','申':'신','權':'권','黃':'황',
    '安':'안','宋':'송','全':'전','洪':'홍','柳':'류','高':'고','文':'문','孫':'손',
    '白':'백','許':'허','盧':'노','南':'남','沈':'심','禹':'우','具':'구','閔':'민',
    '劉':'유','羅':'라','池':'지','車':'차','朱':'주','郭':'곽','成':'성','方':'방',
    '桂':'계','都':'도','咸':'함','卞':'변','廉':'염','梁':'양','表':'표','馬':'마',
    '蔡':'채','元':'원','千':'천','玄':'현','明':'명','邊':'변','嚴':'엄','蘇':'소',
    '陳':'진','丁':'정','魏':'위','石':'석','宣':'선','薛':'설','卓':'탁','周':'주',
    '延':'연','秋':'추','睦':'목','陰':'음','夫':'부','余':'여','印':'인','諸':'제',
    '楊':'양','王':'왕','陸':'육','章':'장','尚':'상','孟':'맹','潘':'반','奇':'기',
    '慶':'경','邕':'옹','龐':'방','賓':'빈',
  };

  /// 성씨 한자·한글 쌍이 서로 맞는지 검사한다.
  /// v3.4 — 샘플(固城李氏)에서 한글 성은 "이"인데 한자 성에 배우자 쪽
  /// 邊이 붙는 오류가 있었다. 한자→한글 표와 어긋나는 쌍은 한자 쪽을
  /// 비워 둔다(어느 한자가 맞는지는 추측하지 않는다). 한자만 있고 표에
  /// 있으면 한글을 채운다.
  static (String hanja, String hangul) sanitizeSurnamePair(
      String? hanja, String? hangul) {
    var hj = (hanja ?? '').trim();
    var hg = (hangul ?? '').trim();
    if (hj.isNotEmpty && hg.isNotEmpty) {
      final expected = surnameHanjaToHangul[hj];
      if (expected != null && expected != hg) hj = '';
    } else if (hj.isNotEmpty && hg.isEmpty) {
      hg = surnameHanjaToHangul[hj] ?? '';
    }
    return (hj, hg);
  }

  /// 문서에서 가문(본관) 성씨 자동 감지.
  /// 예) "固城李氏思菴公派譜" → ('李','이').  찾지 못하면 null.
  ///
  /// v3.4 — 본문 속 배우자 표기(配原州邊氏)의 氏를 가문 성씨로 잘못
  /// 잡지 않도록, 인물 표기(子/女/男)가 시작되기 전 머리말에 있는 氏나
  /// "○氏…公派譜/族譜" 같은 제목 표기만 인정한다. 머리말이 OCR에서
  /// 빠졌으면 성씨를 비워 두고(추측 금지) 사용자가 입력하게 한다.
  static (String hanja, String hangul)? detectClanSurname(String text) {
    (String, String)? fromChar(String ch) {
      final hg = surnameHanjaToHangul[ch];
      return hg == null ? null : (ch, hg);
    }

    final firstPerson =
        RegExp(r'(?<![甲乙丙丁戊己庚辛壬癸])[子女男]').firstMatch(text);
    final header =
        firstPerson == null ? text : text.substring(0, firstPerson.start);
    for (final m in RegExp(r'([㐀-鿿])\s*氏').allMatches(header)) {
      final r = fromChar(m.group(1)!);
      if (r != null) return r;
    }
    // 머리말이 인물 뒤로 밀려 인식된 경우를 위한 제목 표기.
    final title =
        RegExp(r'([㐀-鿿])氏[㐀-鿿]{0,6}(?:公派|派譜|族譜)').firstMatch(text);
    if (title != null) return fromChar(title.group(1)!);
    return null;
  }

  /// 배우자 표기(예: "原州邊氏" / "邊氏")에서 (성한자, 성한글) 추출.
  /// 장인·장인 부친 등 처가 인물에 성을 붙여 표기할 때 사용.
  static (String hanja, String hangul)? spouseSurname(String? spouseHanja) {
    if (spouseHanja == null) return null;
    final text = spouseHanja.trim();
    const compounds = <String, String>{
      '南宮': '남궁', '諸葛': '제갈', '皇甫': '황보', '鮮于': '선우',
      '司空': '사공', '西門': '서문', '東方': '동방',
    };
    for (final entry in compounds.entries) {
      if (text == '${entry.key}氏') return (entry.key, entry.value);
      // 본관과 복성이 붙어 있고 구분 근거가 없으면 마지막 글자로 추정하지 않는다.
      if (text.endsWith('${entry.key}氏')) return null;
    }
    final m = RegExp(r'([㐀-鿿])氏$').firstMatch(text);
    if (m == null) return null;
    final ch = m.group(1)!;
    final hg = surnameHanjaToHangul[ch];
    if (hg == null) return null;
    return (ch, hg);
  }

  /// 사위의 성함에서 알려진 성씨만 후보로 분리한다. 원문은 변경하지 않는다.
  static (String hanja, String hangul)? personalNameSurname(String fullName) {
    final name = fullName.trim();
    for (final prefix in ['南宮', '諸葛', '皇甫', '鮮于', '司空', '西門', '東方']) {
      if (name.startsWith(prefix) && name.length > prefix.length) {
        return spouseSurname('$prefix氏');
      }
    }
    if (name.length < 2) return null;
    final first = name.substring(0, 1);
    final reading = surnameHanjaToHangul[first];
    return reading == null ? null : (first, reading);
  }

  static const _compoundSurnames = <String>{
    '南宮', '諸葛', '皇甫', '鮮于', '司空', '西門', '東方',
  };

  /// 본관으로 쓰이는 지명. 붙여 쓴 표기에서 본관을 떼어도 되는지 확인하는 데만
  /// 쓰며, 목록에 없으면 나누지 않고 원문을 그대로 둔다.
  static const knownOrigins = <String>{
    '慶州','金海','全州','密陽','晉州','晋州','安東','光山','坡平','淸州','清州','羅州',
    '南原','海州','延安','豊壤','豐壤','豊川','豐川','豊山','豐山','交河','務安','原州',
    '固城','礪山','靈光','順興','驪興','平山','南陽','東萊','迎日','延日','河東','草溪',
    '瑞山','溫陽','奉化','濟州','文化','高興','晉陽','晋陽','仁同','仁川','陽川','金寧',
    '金寜','善山','義城','尙州','尚州','星州','京山','碧珍','廣州','廣平','全義','禮安',
    '龍仁','德水','韓山','眞寶','眞城','眞珠','咸平','咸安','咸陽','咸悅','咸從','星山',
    '江陵','江華','三陟','水原','利川','陽城','陽州','楊州','漢陽','白川','林川','淳昌',
    '玉川','沃川','平澤','平海','寧海','寧越','寧山','靈山','昌寧','昌原','達城','大邱',
    '順天','寶城','長興','長水','長城','潭陽','昌平','光州','竹山','竹州','陰城','忠州',
    '淸風','丹陽','堤川','槐山','報恩','懷德','恩津','連山','扶餘','扶安','洪州','新平',
    '牙山','天安','木川','稷山','安城','富平','金浦','通津','喬桐','開城','豊德','牛峰',
    '載寧','黃州','信川','谷山','遂安','順川','平壤','定州','義州','咸興','安邊','德源',
    '杞溪','興海','盈德','英陽','靑松','青松','聞慶','醴泉','永川','永陽','河陽','慶山',
    '淸道','玄風','高靈','陜川','居昌','山陰','丹城','宜寧','漆原','梁山','機張','蔚山',
    '泗川','南海','巨濟','押海','耽津','康津','海南','靈巖','錦城','綾城','綾州','和順',
    '同福','樂安','光陽','求禮','谷城','南平','玉果','泰仁','古阜','井邑','興德','茂長',
    '高敞','金堤','萬頃','沃溝','臨陂','益山','任實','鎭安','錦山','珍山','茂朱','龍潭',
    '幸州','高陽','果川','衿川','始興','安山','龍宮','花山','缶溪','缶林','一直','新安',
    '紆州','新昌','居平','八莒','兎山','鐵原','春川','橫城','洪川','江陰','加平','朔寧',
    '永春','永興','端川','延豊','結城','沔川','唐津','德山','藍浦','舒川','庇仁','鴻山',
    '石城',
  };

  /// `坡平尹氏`에서 본관 `坡平`을 돌려준다. 앞 두 글자가 알려진 본관이고 나머지가
  /// 알려진 성씨(복성 포함)일 때만 나누며, 아니면 null이다.
  static String? originOfClanLabel(String label) {
    final text = label.trim();
    if (!text.endsWith('氏') || text.length < 4) return null;
    final origin = text.substring(0, 2);
    final surname = text.substring(2, text.length - 1);
    if (!knownOrigins.contains(origin)) return null;
    return surnameHanjaToHangul.containsKey(surname) ||
        _compoundSurnames.contains(surname) ? origin : null;
  }

  /// `全州李喆圭` → (`全州`, `李喆圭`). 본관이 확실하지 않으면 (null, 원문).
  static (String? origin, String name) splitOrigin(String fullName) {
    final text = fullName.trim();
    if (text.length >= 4 && knownOrigins.contains(text.substring(0, 2)) &&
        personalNameSurname(text.substring(2)) != null) {
      return (text.substring(0, 2), text.substring(2));
    }
    return (null, text);
  }

  /// 화면·서술용 배우자 표기. 성씨 표기에 본관이 이미 들어 있으면 한 번만 쓴다.
  static String originWithLabel(String? origin, String? label) {
    final o = (origin ?? '').trim();
    final l = (label ?? '').trim();
    if (o.isEmpty) return l;
    return l.startsWith(o) ? l : [o, l].where((s) => s.isNotEmpty).join(' ');
  }

  /// 이미 성씨가 붙어 있는 이름에 성씨를 중복해서 붙이지 않는다.
  static String surnamePrefixedName(String name, String surname) {
    final n = name.trim();
    final s = surname.trim();
    return s.isEmpty || n.startsWith(s) ? n : '$s$n';
  }

  /// 자유 텍스트 토큰 "海원 (해원)" / "崔海斗(최해두)" / "최씨" 등에서
  /// (한자이름, 한글이름) 추출.
  static (String hanja, String hangul) parseToken(String token) {
    final m = RegExp(r'^\s*([^()（）]+?)\s*[(（]([^)）]*)[)）]\s*$')
        .firstMatch(token);
    if (m != null) {
      return (m.group(1)!.trim(), m.group(2)!.trim());
    }
    final t = token.trim();
    // 괄호 없는 토큰: 한자/한글 자동 판별
    final hasHanja = t.runes.any((c) => c >= 0x3400 && c <= 0x9FFF);
    final hasHangul = t.runes.any((c) => c >= 0xAC00 && c <= 0xD7A3);
    if (hasHanja && !hasHangul) return (t, '');
    if (hasHangul && !hasHanja) return ('', t);
    return (t, '');
  }

  /// 인물 이름을 성/이름으로 분리. 성이 토큰에 없으면 상속 성씨를 사용.
  static NameParts split({
    String hanja = '',
    String hangul = '',
    String? surnameHanja,
    String? surnameHangul,
    String? fallbackSurnameHanja,
    String? fallbackSurnameHangul,
    bool isFemale = false,
    bool inferSurnameFromName = true,
  }) {
    var hj = hanja.trim();
    var hg = hangul.trim();
    // 상속(가문) 성씨가 정해져 있으면 이름은 통째로 이름이다. 賢東(현동)의
    // 첫 음절이 성씨와 같아도 성으로 떼지 않는다.
    final infer = inferSurnameFromName &&
        (fallbackSurnameHanja ?? '').isEmpty && (fallbackSurnameHangul ?? '').isEmpty;

    // 딸 "최씨"/"崔氏" 처리 — 이름 없는 부인/딸
    final ssHangul = hg.endsWith('씨');
    final ssHanja = hj.endsWith('氏');
    if (ssHangul) hg = hg.substring(0, hg.length - 1).trim();
    if (ssHanja) hj = hj.substring(0, hj.length - 1).trim();

    // ── 한자 성/이름 분리 ──
    String shanja = surnameHanja ?? '';
    String ghanja = '';
    if (shanja.isEmpty && hj.isNotEmpty) {
      final chars = hj.runes.map(String.fromCharCode).toList();
      if (infer && chars.length >= 2 && surnamesHanja.contains(chars.first)) {
        shanja = chars.first;
        ghanja = chars.skip(1).join();
      } else if (infer && chars.length == 1 && surnamesHanja.contains(chars.first)) {
        shanja = chars.first;
        ghanja = '';
      } else {
        shanja = fallbackSurnameHanja ?? '';
        ghanja = hj;
      }
    } else if (shanja.isNotEmpty && hj.isNotEmpty) {
      if (hj.startsWith(shanja) && hj.length > shanja.length) {
        ghanja = hj.substring(shanja.length);
      } else {
        ghanja = hj;
      }
    }
    shanja = shanja.isEmpty ? (fallbackSurnameHanja ?? '') : shanja;

    // ── 한글 성/이름 분리 ──
    String shangul = surnameHangul ?? '';
    String ghangul = '';
    if (shangul.isEmpty && hg.isNotEmpty) {
      final chars = hg.runes.map(String.fromCharCode).toList();
      if (infer && chars.length >= 2 && surnamesHangul.contains(chars.first)) {
        shangul = chars.first;
        ghangul = chars.skip(1).join();
      } else if (infer && chars.length == 1 && surnamesHangul.contains(chars.first)) {
        shangul = chars.first; // 성씨 한 글자만 (예: "최")
        ghangul = '';
      } else {
        shangul = fallbackSurnameHangul ?? '';
        ghangul = hg;
      }
    } else if (shangul.isNotEmpty && hg.isNotEmpty) {
      if (hg.startsWith(shangul) && hg.length > shangul.length) {
        ghangul = hg.substring(shangul.length);
      } else {
        ghangul = hg;
      }
    }
    shangul = shangul.isEmpty ? (fallbackSurnameHangul ?? '') : shangul;

    final givenKnown =
        !(ssHangul || ssHanja) && (ghangul.isNotEmpty || ghanja.isNotEmpty);

    final surnameRoman = Romanizer.romanizeSurname(shangul);
    final givenRoman =
        givenKnown ? Romanizer.romanizeGiven(ghangul) : '';

    return NameParts(
      surnameHanja: shanja,
      surnameHangul: shangul,
      givenHanja: ghanja,
      givenHangul: ghangul,
      givenKnown: givenKnown,
      surnameRoman: surnameRoman,
      givenRoman: givenRoman,
    );
  }

  /// 세대수 차이로 출생연도 추정 (한 세대 ≈ 30년).
  static int? estimateBirthYearByGeneration({
    required int anchorYear,
    required int anchorSega,
    required int targetSega,
  }) {
    final diff = targetSega - anchorSega;
    final y = anchorYear + diff * generationYears;
    if (y < 1 || y > DateTime.now().year + 1) return null;
    return (y / 10).round() * 10; // 10년 단위 반올림
  }

  /// 세(世) 기반 출생연도 추정 — 동일 족보 내 기준 인물(세+연도)을 찾아
  /// 한 세대 ≈ 30년으로 연도가 비어있는 인물의 출생연도를 "대략 YYYY"로 채움.
  static void fillGenerationEstimates(List<Person> persons) {
    Person? anchor;
    for (final p in persons) {
      if (p.sega != null && yearOf(p.birthDateSolar) != null) {
        anchor = p;
        break;
      }
    }
    if (anchor == null) return;
    final ay = yearOf(anchor.birthDateSolar)!;
    final asega = anchor.sega!;
    for (final p in persons) {
      final hasYear = (p.birthDateSolar ?? '').isNotEmpty;
      if (p.sega != null && !hasYear) {
        final est = estimateBirthYearByGeneration(
            anchorYear: ay, anchorSega: asega, targetSega: p.sega!);
        if (est != null) p.birthDateSolar = '대략 $est';
      }
    }
  }

  /// 추정 연도 라벨 — 값 없으면 빈칸, 있으면 "대략 YYYY".
  static String approxYearLabel(int? year) =>
      (year == null || year <= 0) ? '' : '대략 $year';

  /// "1929-11-07 (干支 추정)" / "대략 1810" 등에서 4자리 연도 추출.
  static int? yearOf(String? s) {
    if (s == null) return null;
    final m = RegExp(r'(\d{4})').firstMatch(s);
    return m == null ? null : int.parse(m.group(1)!);
  }
}

class NameParts {
  final String surnameHanja;
  final String surnameHangul;
  final String givenHanja;
  final String givenHangul;
  final bool givenKnown;
  final String surnameRoman;
  final String givenRoman;
  const NameParts({
    required this.surnameHanja,
    required this.surnameHangul,
    required this.givenHanja,
    required this.givenHangul,
    required this.givenKnown,
    required this.surnameRoman,
    required this.givenRoman,
  });

  /// 두 칸 표시 여부 (이름이 있으면 성|이름 두 칸, 없으면 "성씨" 한 칸).
  bool get twoColumn => givenKnown;

  /// 한 칸 표시용 한글 (딸 이름 없음 → "최씨").
  String get singleHangul {
    final s = surnameHangul.isNotEmpty ? surnameHangul : surnameHanja;
    return givenKnown ? '$surnameHangul$givenHangul' : '$s씨';
  }

  /// 한 칸 표시용 로마자.
  String get singleRoman => surnameRoman;

  /// 성 칸 한글 (한자 병기).
  String get surnameCell {
    if (surnameHangul.isEmpty && surnameHanja.isEmpty) return '';
    if (surnameHanja.isNotEmpty && surnameHangul.isNotEmpty) {
      return '$surnameHanja\n$surnameHangul';
    }
    return surnameHangul.isNotEmpty ? surnameHangul : surnameHanja;
  }

  /// 이름 칸 한글 (한자 병기).
  String get givenCell {
    if (givenHanja.isNotEmpty && givenHangul.isNotEmpty) {
      return '$givenHanja\n$givenHangul';
    }
    return givenHangul.isNotEmpty ? givenHangul : givenHanja;
  }
}
