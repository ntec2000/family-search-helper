import 'package:flutter/material.dart';
import '../models/person.dart';
import '../services/db_service.dart';
import '../services/hanja_dict.dart';
import '../services/family_tree_builder.dart';
import '../services/genealogy.dart';
import '../theme/traditional_theme.dart';
import 'person_card_screen.dart';

/// #17 / v2.2 가계도(Family Tree) — 중심 인물의 윗대와 자손을 세대별로 연결.
/// · v3.7: 검토 화면에서 연결한 관계로 여러 세대를 그린다. 자녀 메모에만 있는 이름은
///   중심 인물 아래에 후보로 따로 보여 준다.
/// · 아들: 성|이름 두 칸 + 로마자 두 칸
/// · 딸(이름 없음): "○씨" 한 칸
/// · 장인 옆에 장모, 자녀(딸) 아래 사위·사돈·사돈부인 연결
/// · 자녀는 출생연도순(첫째·둘째) 정렬, 아들/딸 구분
/// · 박스를 탭하면 인물카드로 이동 (이름→레코드 자동 매칭)
class FamilyTreeScreen extends StatefulWidget {
  const FamilyTreeScreen({super.key});
  @override
  State<FamilyTreeScreen> createState() => _State();
}

class _State extends State<FamilyTreeScreen> {
  List<Person> _persons = [];
  Person? _focus;
  bool _fit = true;
  FamilyTreeBuilder _builder = FamilyTreeBuilder(const []);
  int _up = 1;
  int _down = 2;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await DbService.instance.listPersons(creationOrder: true);
    if (!mounted) return;
    final builder = FamilyTreeBuilder(list);
    setState(() {
      _persons = list;
      _builder = builder;
      // 보던 인물을 유지하고, 처음에는 연결된 자손이 가장 많은 윗대 인물을 보여 준다.
      _focus = _findById(_focus?.id) ??
          builder.defaultFocus() ??
          list.where((p) => (p.childrenNote ?? '').isNotEmpty).firstOrNull ??
          list.firstOrNull;
    });
  }

  Person? _findById(String? id) {
    if (id == null) return null;
    for (final p in _persons) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 한자가 있으면 한자를 우선하고, 유일한 다른 인물일 때만 카드에 연결한다.
  Person? _matchByName(String hanja, String hangul) {
    final matches = <Person>[];
    for (final p in _persons) {
      if (p.id == _focus?.id) continue;
      final matchesName = hanja.isNotEmpty
          ? (p.nameHanja == hanja ||
              (p.surnameHanja ?? '') + p.nameHanja == hanja)
          : hangul.isNotEmpty && p.nameHangul == hangul;
      if (matchesName) {
        matches.add(p);
      }
    }
    return matches.length == 1 ? matches.single : null;
  }

  List<String> _splitNames(String? note) {
    if (note == null) return const [];
    return note
        .split(RegExp(r'[,、·/\n;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// 중심 인물(아버지)의 성(姓) — 자녀 상속용.
  (String, String) _focusSurname(Person f) {
    final np = Genealogy.split(
      hanja: f.nameHanja,
      hangul: f.nameHangul.isNotEmpty
          ? f.nameHangul
          : HanjaDict.instance.toHangul(f.nameHanja),
      surnameHanja: f.surnameHanja,
      surnameHangul: f.surnameHangul,
      inferSurnameFromName: false,
    );
    return (np.surnameHanja, np.surnameHangul);
  }

  /// 토큰 → 표시 스펙(성 분리·성별·정렬연도·매칭ID).
  _ChildSpec _buildChild(String token, String fbHanja, String fbHangul) {
    final parsed = Genealogy.parseToken(token);
    final hanja = parsed.$1;
    var hangul = parsed.$2;
    if (hangul.isEmpty && hanja.isNotEmpty) {
      hangul = HanjaDict.instance.toHangul(hanja);
    }
    final matched = _matchByName(hanja, hangul);
    final isFemale = matched?.gender == 'F' ||
        hangul.endsWith('씨') ||
        hanja.endsWith('氏');
    final np = Genealogy.split(
      hanja: hanja,
      hangul: hangul,
      surnameHanja: matched?.surnameHanja,
      surnameHangul: matched?.surnameHangul,
      fallbackSurnameHanja: fbHanja,
      fallbackSurnameHangul: fbHangul,
      isFemale: isFemale,
      inferSurnameFromName: matched == null,
    );
    final year = Genealogy.yearOf(matched?.birthDateSolar);
    return _ChildSpec(
      parts: np,
      isFemale: isFemale,
      birthYear: year,
      personId: matched?.id,
      rawHangul: hangul,
      rawHanja: hanja,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('가계도 (家系圖)'),
        actions: [
          IconButton(
            tooltip: _fit ? '확대/이동 모드' : '한 화면에 맞추기',
            icon: Icon(_fit ? Icons.zoom_out_map : Icons.fit_screen),
            onPressed: () => setState(() => _fit = !_fit),
          ),
        ],
      ),
      body: SafeArea(
        child: _persons.isEmpty
            ? const Center(
                child: Text('등록된 인물이 없습니다.',
                    style: TextStyle(color: HanjiColors.mukSoft)))
            : Column(
                children: [
                  _focusPicker(),
                  _generationPicker(),
                  const Divider(height: 1),
                  Expanded(child: _buildTree()),
                ],
              ),
      ),
    );
  }

  Widget _focusPicker() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          const Text('중심 인물 ',
              style: TextStyle(
                  color: HanjiColors.ju, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: _focus?.id,
              items: _persons
                  .map((p) => DropdownMenuItem(
                        value: p.id,
                        child: Text('${p.nameHanja} (${p.nameHangul})',
                            overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (id) =>
                  setState(() => _focus = _findById(id) ?? _focus),
            ),
          ),
        ],
      ),
    );
  }

  Widget _generationPicker() {
    Widget picker(String label, int value, int min, ValueChanged<int> onChanged) =>
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label),
          const SizedBox(width: 8),
          DropdownButton<int>(
            value: value,
            items: [
              for (var i = min; i <= 5; i++)
                DropdownMenuItem(value: i, child: Text('$i대')),
            ],
            onChanged: (v) => setState(() => onChanged(v ?? value)),
          ),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(spacing: 24, children: [
        picker('윗대', _up, 0, (v) => _up = v),
        picker('자손', _down, 1, (v) => _down = v),
      ]),
    );
  }

  void _focusOn(Person person) => setState(() => _focus = person);

  NameParts _partsOf(Person p) => Genealogy.split(
        hanja: p.nameHanja,
        hangul: p.nameHangul.isNotEmpty
            ? p.nameHangul
            : HanjaDict.instance.toHangul(p.nameHanja),
        surnameHanja: p.surnameHanja,
        surnameHangul: p.surnameHangul,
        inferSurnameFromName: false,
      );

  /// '全州李氏'·'박씨'처럼 성씨로만 적힌 기록은 성과 이름으로 나누지 않고 적힌 대로 보여 준다.
  static String? _clanLabel(String hanja, String hangul) {
    final h = hanja.trim(), k = hangul.trim();
    if (!h.endsWith('氏') && !k.endsWith('씨')) return null;
    return [h, k].where((s) => s.isNotEmpty).join('\n');
  }

  Widget _personBox(Person p, String relation, {bool focus = false}) {
    final label = p.sega == null ? relation : '$relation · ${p.sega}세';
    final female = p.gender == 'F';
    void open() => _openPerson(p.id);
    final unnamed = p.nameHanja.trim().isEmpty && p.nameHangul.trim().isEmpty;
    final literal = unnamed
        ? p.displayName
        : _clanLabel(p.nameHanja, p.nameHangul.isNotEmpty
            ? p.nameHangul : HanjaDict.instance.toHangul(p.nameHanja));
    return _PersonBox(
      relation: label,
      parts: literal == null ? _partsOf(p) : null,
      literalHangul: literal,
      female: female,
      highlight: focus,
      onTap: open,
      onCenter: focus ? null : () => _focusOn(p),
    );
  }

  static String _childRole(Person p) => switch (p.gender) {
        'M' => '아들',
        'F' => '딸',
        _ => '자녀',
      };

  static String _coParentRole(Person p) => switch (p.gender) {
        'M' => '자녀의 아버지',
        'F' => '자녀의 어머니',
        _ => '자녀의 다른 부모',
      };

  /// 기록에 적힌 배우자. 자녀의 부모로 이미 그린 한 사람과 같으면 되풀이하지 않는다.
  Widget? _spouseBox(Person p, List<Person> drawn) {
    final hanja = (p.spouseHanja ?? '').trim();
    final hangul = (p.spouseHangul ?? '').trim().isNotEmpty
        ? p.spouseHangul!.trim()
        : HanjaDict.instance.toHangul(hanja);
    if (hanja.isEmpty && hangul.isEmpty) return null;
    if (drawn.length == 1) {
      final other = drawn.single;
      final names = [
        other.nameHanja, other.nameHangul, other.displayName,
        '${other.surnameHanja ?? ''}${other.nameHanja}',
      ].map((s) => s.trim()).where((s) => s.isNotEmpty);
      if (names.contains(hanja) || names.contains(hangul)) return null;
    }
    final female = p.gender != 'F';
    final literal = _clanLabel(hanja, hangul);
    return _PersonBox(
      relation: '배우자',
      parts: literal == null
          ? Genealogy.split(hanja: hanja, hangul: hangul, isFemale: female)
          : null,
      literalHangul: literal,
      female: female,
    );
  }

  /// 한 사람(과 배우자) 아래로 자녀를 이어 그린다.
  Widget _descendant(TreeNode node) {
    final spouse = _spouseBox(node.person, node.coParents);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          _personBox(node.person, _childRole(node.person)),
          for (final other in node.coParents) ...[
            const _HLine(),
            _personBox(other, _coParentRole(other)),
          ],
          if (spouse != null) ...[const _HLine(), spouse],
        ]),
        ..._below(node, node.children.map(_descendant).toList()),
      ],
    );
  }

  List<Widget> _below(TreeNode node, List<Widget> branches) => [
        if (branches.isNotEmpty) ...[
          const _VLine(),
          _DescendantsBus(boxes: branches),
        ],
        if (node.hiddenChildren > 0)
          TextButton(
            onPressed: () => _focusOn(node.person),
            child: Text('자녀 ${node.hiddenChildren}명 더 보기'),
          ),
      ];

  Widget _buildTree() {
    final f = _focus;
    if (f == null) return const SizedBox.shrink();

    final data = _builder.build(f, up: _up, down: _down);
    final linkedChildren = _builder.childrenOf(f.id);
    final (fbHanja, fbHangul) = _focusSurname(f);

    final spouseBox = _spouseBox(f, data.root.coParents);

    // 장인 + 장모
    final inLawBoxes = <Widget>[];
    final filRaw = f.spouseFather ?? '';
    if (filRaw.isNotEmpty) {
      final fp = Genealogy.split(
          hanja: filRaw,
          hangul: HanjaDict.instance.toHangul(filRaw),
          isFemale: false);
      inLawBoxes.add(_PersonBox(relation: '장인', parts: fp, female: false));
      // 장모: 명시값 없으면 "○○○의 부인"
      final motherRaw = f.spouseMother;
      final NameParts mp;
      if (motherRaw != null && motherRaw.isNotEmpty) {
        mp = Genealogy.split(
            hanja: motherRaw.contains(RegExp(r'[㐀-鿿]')) ? motherRaw : '',
            hangul: motherRaw.contains(RegExp(r'[㐀-鿿]'))
                ? HanjaDict.instance.toHangul(motherRaw)
                : motherRaw,
            isFemale: true);
        inLawBoxes.add(_PersonBox(relation: '장모', parts: mp, female: true));
      } else {
        inLawBoxes.add(_PersonBox.literal(
            relation: '장모',
            hangul: '${fp.singleHangul}의 부인',
            roman: '${fp.surnameRoman}\'s wife',
            female: true));
      }
    }

    // 자녀 — 출생연도순 정렬 + 첫째/둘째 + 아들/딸
    final childSpecs = _splitNames(f.childrenNote)
        .map((t) => _buildChild(t, fbHanja, fbHangul))
        // 이미 관계로 연결해 그린 자녀는 메모 후보로 되풀이하지 않는다.
        .where((c) => !linkedChildren.any((p) => p.id == c.personId ||
            (c.rawHanja.isNotEmpty
                ? c.rawHanja == p.nameHanja ||
                    c.rawHanja == '${p.surnameHanja ?? ''}${p.nameHanja}'
                : c.rawHangul.isNotEmpty && c.rawHangul == p.nameHangul)))
        .toList();
    childSpecs.sort((a, b) {
      final ya = a.birthYear, yb = b.birthYear;
      if (ya == null && yb == null) return 0;
      if (ya == null) return 1;
      if (yb == null) return -1;
      return ya.compareTo(yb);
    });

    // 사위 / 사돈 / 사돈부인
    final sonsInLaw = _splitNames(f.sonsInLawNote)
        .map((t) => _buildChild(t, '', ''))
        .toList();
    final inLaws = _splitNames(f.inLawsNote)
        .map((t) => _buildChild(t, '', ''))
        .toList();
    final inLawSpouses = _splitNames(f.inLawsSpouseNote)
        .map((t) => _buildChild(t, '', ''))
        .toList();

    // descendant 박스 묶음
    final descendants = <Widget>[...data.root.children.map(_descendant)];
    for (final c in childSpecs) {
      descendants.add(_PersonBox(
        relation: c.personId == null ? '자녀 후보 · 확인 필요' : '자녀 메모 · 이름 일치',
        parts: c.parts,
        female: c.isFemale,
        onTap: c.personId != null ? () => _openPerson(c.personId!) : null,
      ));
    }
    for (final s in sonsInLaw) {
      descendants.add(_PersonBox(
          relation: s.personId == null ? '사위 후보 · 확인 필요' : '사위',
          parts: s.parts,
          female: false,
          onTap: s.personId != null ? () => _openPerson(s.personId!) : null));
    }
    for (final s in inLaws) {
      descendants.add(_PersonBox(relation: '사돈', parts: s.parts, female: false));
    }
    for (final s in inLawSpouses) {
      descendants
          .add(_PersonBox(relation: '사돈부인', parts: s.parts, female: true));
    }

    final coupleRow = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _personBox(f, '중심', focus: true),
        for (final other in data.root.coParents) ...[
          const _HLine(),
          _personBox(other, _coParentRole(other)),
        ],
        if (spouseBox != null) ...[const _HLine(), spouseBox],
        for (final b in inLawBoxes) ...[const _HLine(), b],
      ],
    );

    final tree = Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (data.hasMoreAncestors)
            TextButton(
              onPressed: () => _focusOn(
                  data.ancestors.isEmpty ? f : data.ancestors.first.person),
              child: const Text('윗대 더 보기'),
            ),
          for (final a in data.ancestors) ...[
            Row(mainAxisSize: MainAxisSize.min, children: [
              _personBox(a.person, a.label),
              if (a.coParent != null) ...[
                const _HLine(),
                _personBox(a.coParent!, a.label == '아버지' ? '어머니' : '배우자(자녀의 어머니)'),
              ],
            ]),
            const _VLine(),
          ],
          coupleRow,
          ..._below(data.root, descendants),
        ],
      ),
    );

    if (_fit) {
      return SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topCenter,
          child: tree,
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: tree,
      ),
    );
  }

  void _openPerson(String id) {
    Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => PersonCardScreen(personId: id)))
        .then((_) => _load());
  }
}

class _ChildSpec {
  final NameParts parts;
  final bool isFemale;
  final int? birthYear;
  final String? personId;
  final String rawHangul;
  final String rawHanja;
  _ChildSpec({
    required this.parts,
    required this.isFemale,
    required this.birthYear,
    required this.personId,
    required this.rawHangul,
    required this.rawHanja,
  });
}

/// 자녀/사위/사돈을 가로 버스(수평선)로 연결해 아래로 나열.
class _DescendantsBus extends StatelessWidget {
  final List<Widget> boxes;
  const _DescendantsBus({required this.boxes});

  @override
  Widget build(BuildContext context) {
    if (boxes.length == 1) return boxes.first;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < boxes.length; i++)
          CustomPaint(
            painter: _BranchPainter(
                first: i == 0, last: i == boxes.length - 1),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 20, 10, 0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 164),
                child: Center(widthFactor: 1, heightFactor: 1, child: boxes[i]),
              ),
            ),
          ),
      ],
    );
  }
}

/// 가지마다 폭이 달라도 가로선이 첫 가지 중앙에서 마지막 가지 중앙까지 이어지게 한다.
class _BranchPainter extends CustomPainter {
  const _BranchPainter({required this.first, required this.last});
  final bool first;
  final bool last;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = HanjiColors.muk
      ..strokeWidth = 2;
    final center = size.width / 2;
    canvas.drawLine(Offset(first ? center : 0, 1),
        Offset(last ? center : size.width, 1), paint);
    canvas.drawLine(Offset(center, 0), Offset(center, 20), paint);
  }

  @override
  bool shouldRepaint(_BranchPainter old) =>
      old.first != first || old.last != last;
}

class _VLine extends StatelessWidget {
  const _VLine();
  @override
  Widget build(BuildContext context) =>
      Container(width: 2, height: 24, color: HanjiColors.muk);
}

class _HLine extends StatelessWidget {
  const _HLine();
  @override
  Widget build(BuildContext context) =>
      Container(width: 18, height: 2, color: HanjiColors.muk);
}

/// 인물 박스 — 성|이름 두 칸(아들·장인) 또는 한 칸(딸 "○씨").
/// 밑줄 구분은 칸 넓이만큼 표시, 로마자도 칸별로 표시.
class _PersonBox extends StatelessWidget {
  final String relation;
  final NameParts? parts;
  final bool female;
  final bool highlight;
  final VoidCallback? onTap;
  final VoidCallback? onCenter;
  // literal 모드 (장모 "○의 부인" 등)
  final String? literalHangul;
  final String? literalRoman;

  const _PersonBox({
    required this.relation,
    required this.parts,
    this.female = false,
    this.highlight = false,
    this.onTap,
    this.onCenter,
    this.literalHangul,
  }) : literalRoman = null;

  const _PersonBox.literal({
    required this.relation,
    required String hangul,
    required String roman,
    this.female = false,
  })  : parts = null,
        literalHangul = hangul,
        literalRoman = roman,
        highlight = false,
        onCenter = null,
        onTap = null;

  static const double _cellW = 84;

  @override
  Widget build(BuildContext context) {
    final accent = female ? HanjiColors.ju : HanjiColors.muk;
    final twoCol = parts != null && parts!.twoColumn;

    Widget body;
    if (literalHangul != null) {
      body = _oneCell(literalHangul!, literalRoman ?? '', accent, double.nan);
    } else if (twoCol) {
      body = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _twoColCell(parts!.surnameCell, parts!.surnameRoman, accent),
          Container(width: 1.2, height: 56, color: accent.withValues(alpha: 0.5)),
          _twoColCell(parts!.givenCell, parts!.givenRoman, accent),
        ],
      );
    } else {
      body = _oneCell(parts!.singleHangul, parts!.singleRoman, accent, _cellW * 1.4);
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: highlight
              ? HanjiColors.ju.withValues(alpha: 0.10)
              : HanjiColors.hanjiLight,
          border: Border.all(color: accent, width: highlight ? 2.0 : 1.2),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(relation,
                      style: const TextStyle(
                          fontSize: 11,
                          color: HanjiColors.hanji,
                          fontWeight: FontWeight.bold)),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.touch_app, size: 12, color: accent.withValues(alpha: 0.7)),
                ],
              ],
            ),
            const SizedBox(height: 6),
            body,
            if (onCenter != null)
              TextButton(
                onPressed: onCenter,
                child: const Text('중심으로 보기'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _twoColCell(String main, String roman, Color accent) {
    return SizedBox(
      width: _cellW,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(main,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: accent,
                  height: 1.2)),
          // 밑줄 구분 — 칸 넓이만큼
          Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              height: 1.2,
              width: _cellW - 8,
              color: accent.withValues(alpha: 0.6)),
          Text(roman,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 11,
                  color: accent.withValues(alpha: 0.85),
                  height: 1.1)),
        ],
      ),
    );
  }

  Widget _oneCell(String main, String roman, Color accent, double width) {
    final w = width.isNaN ? null : width;
    return SizedBox(
      width: w,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(main,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: accent,
                  height: 1.2)),
          if (roman.isNotEmpty) ...[
            Container(
                margin: const EdgeInsets.symmetric(vertical: 3),
                height: 1.2,
                width: (w ?? 100) - 8,
                color: accent.withValues(alpha: 0.6)),
            Text(roman,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 11,
                    color: accent.withValues(alpha: 0.85),
                    height: 1.1)),
          ],
        ],
      ),
    );
  }
}
