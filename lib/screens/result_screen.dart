import '../widgets/source_image.dart';
import '../widgets/source_snippet.dart';
import '../widgets/candidate_editor.dart';
import '../widgets/family_candidates_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/person.dart';
import '../services/jokbo_reading.dart';
import '../services/hanja_dict.dart';
import '../services/db_service.dart';
import '../services/lunar_service.dart';
import '../services/ganzhi_year_label.dart';
import '../services/parent_child_review.dart';
import '../services/surname_review.dart';
import '../services/review_queue.dart';
import '../services/family_name_candidates.dart';
import '../services/female_name_display.dart';
import '../services/daughter_order.dart';
import '../theme/traditional_theme.dart';
import '../widgets/surname_input_dialog.dart';
import 'person_card_screen.dart';
import 'crop_screen.dart';
import '../services/ocr_service.dart';

class ResultScreen extends StatefulWidget {
  final String rawText;
  final List<Person> persons;
  final String imagePath;
  final List<String> unparsedRegions;
  final List<Person> comparisonNames;
  final String? sourceDocumentPath;
  final int? sourcePageNumber;

  /// 새 한자 엔진을 쓰지 못한 까닭. 있으면 맨 위에 알린다.
  final String? engineProblem;

  /// 읽다가 실패해 결과에 없는 세대 구획의 번호.
  final List<int> unreadRows;
  const ResultScreen(
      {super.key,
      required this.rawText,
      required this.persons,
      this.unparsedRegions = const [],
      this.comparisonNames = const [],
      this.sourceDocumentPath,
      this.sourcePageNumber,
      this.engineProblem,
      this.unreadRows = const [],
      required this.imagePath});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  late final List<Person> _persons;
  bool _saved = false;
  bool _saving = false;
  bool _rereading = false;
  bool _largeText = false;
  bool _showReviewGuide = false;
  bool _relationshipsReviewed = false;
  int _reviewStep = 0;
  bool _showOnlyRelationshipIssues = false;
  bool _showOnlyAttention = false;
  final TransformationController _imageTransform = TransformationController();
  final List<(Person, int, List<(String, String)>)> _excluded = [];

  @override
  void initState() {
    super.initState();
    _persons = widget.persons.map((person) => Person.fromMap(person.toMap())).toList();
    _persons.forEach(ReviewQueue.recordOcrReading);
  }

  @override
  void dispose() {
    _imageTransform.dispose();
    super.dispose();
  }

  void _resetImageZoom() {
    _imageTransform.value = Matrix4.identity();
  }

  Future<void> _deletePerson(Person person) async {
    if (_saved || _saving) return;
    final index = _persons.indexOf(person);
    if (index < 0) return;
    setState(() {
      final links = <(String, String)>[];
      for (final other in _persons) {
        if (other.id == person.id) continue;
        if (other.fatherId == person.id || other.motherId == person.id) {
          links.add((person.id, other.id));
        }
        if (person.fatherId == other.id || person.motherId == other.id) {
          links.add((other.id, person.id));
        }
      }
      _excluded.add((person, index, links));
      ParentChildReview.detachExcluded(person, _persons);
      _persons.removeAt(index);
      _relationshipsReviewed = false;
      _reviewStep = 0;
    });
  }

  void _restoreLastExcluded() {
    if (_saved || _saving || _excluded.isEmpty) return;
    final (person, index, links) = _excluded.removeLast();
    var skippedLinks = 0;
    final failedLinkIds = <String>[];
    setState(() {
      _persons.insert(index.clamp(0, _persons.length), person);
      _relationshipsReviewed = false;
      for (final (parentId, childId) in links) {
        final parents = _persons.where((p) => p.id == parentId);
        final children = _persons.where((p) => p.id == childId);
        if (parents.isEmpty || children.isEmpty) {
          failedLinkIds.add('$parentId → $childId (인물 누락)');
          skippedLinks++;
          continue;
        }
        final parent = parents.first;
        final child = children.first;
        final error = ParentChildReview.conflict(parent, child) ??
            ParentChildReview.cycleConflict(parent, child, _persons);
        if (error == null) {
          ParentChildReview.restoreReviewedLink(parent, child);
        } else {
          failedLinkIds.add('$parentId → $childId ($error)');
          skippedLinks++;
        }
      }
    });
    if (skippedLinks > 0) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('가족관계 $skippedLinks건 복원 실패'),
          content: SingleChildScrollView(
            child: Text('${failedLinkIds.join('\n')}\n\n원문과 가족관계를 다시 확인하세요.'),
          ),
          actions: [TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: failedLinkIds.join('\n'))), child: const Text('내역 복사')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('확인'))],
        ),
      );
    }
  }

  Future<void> _editCandidate(Person person) async {
    if (_saved || _saving) return;
    final edited = await showDialog<Person>(context: context,
        builder: (_) => CandidateEditor(person: person));
    if (edited == null || !mounted || _saved || _saving) return;
    final index = _persons.indexOf(person);
    if (index < 0) return;
    setState(() {
      _persons[index] = edited;
      _relationshipsReviewed = false;
    });
  }

  Future<void> _chooseParent(Person child) async {
    if (_saved || _saving) return;
    // 성별 미확인·세대 불일치·기존 부모와 충돌하는 후보는 제외한다.
    // 후보를 자동 연결하지 않으며 최종 선택은 사용자가 원문을 대조한다.
    final options = _persons.where((p) =>
        p.id != child.id &&
        ParentChildReview.conflict(p, child) == null &&
        ParentChildReview.cycleConflict(p, child, _persons) == null).toList();
    if (options.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('연결 가능한 부모 후보가 없습니다. 성별·세대·기존 관계를 먼저 확인하세요.'),
        ));
      }
      return;
    }
    final parent = await showDialog<Person>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('원문을 확인한 부모 선택'),
        children: options.map((p) => SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, p),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${p.displayName} · ID: ${p.id} · ${p.sega == null ? "세대 미상" : "${p.sega}世"} · ${p.gender == "M" ? "남" : p.gender == "F" ? "여" : "성별 미상"}'),
              Text('출생: ${p.birthDateLunar ?? p.birthDateSolar ?? "미상"} · 사망: ${p.deathDateLunar ?? p.deathDateSolar ?? "미상"}',
                  style: const TextStyle(fontSize: 12)),
              if (p.rawText?.trim().isNotEmpty == true)
                Text('원문: ${p.rawText!.trim()}',
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12)),
            ],
          ),
        )).toList(),
      ),
    );
    if (parent == null || !mounted || _saved || _saving ||
        !_persons.contains(child) || !_persons.contains(parent)) {
      return;
    }
    final error = ParentChildReview.conflict(parent, child) ??
        ParentChildReview.cycleConflict(parent, child, _persons);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() {
      ParentChildReview.applyReviewedLink(parent, child);
      _relationshipsReviewed = false;
    });
  }

  void _clearParentLinks(Person child) {
    if (_saved || _saving) return;
    setState(() {
      for (final parent in _persons) {
        ParentChildReview.unlink(parent, child);
      }
      _relationshipsReviewed = false;
    });
  }

  /// 관계 오류의 인물 ID를 정확한 토큰으로만 치환한다.
  /// p1을 치환할 때 p10의 일부를 잘못 바꾸지 않는다.
  String _describeRelationshipIssue(String issue) {
    final byId = {for (final person in _persons) person.id: person};
    final orderedIds = byId.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (orderedIds.isEmpty) return issue;
    final pattern = RegExp(
      '(?<![A-Za-z0-9_])(?:${orderedIds.map(RegExp.escape).join('|')})(?![A-Za-z0-9_])',
    );
    return issue.replaceAllMapped(pattern, (match) {
      final id = match.group(0)!;
      final person = byId[id]!;
      final name = person.nameHanja.isNotEmpty
          ? person.nameHanja : person.nameHangul;
      return name.isEmpty ? id : '$name ($id)';
    });
  }

  Set<String> _relationshipIssueIds() {
    final issues = ParentChildReview.validateReviewedBatch(_persons);
    final knownIds = _persons.map((person) => person.id).toSet();
    final involved = <String>{};
    for (final issue in issues) {
      // 검증 메시지는 ': ' 뒤에 ID 또는 '부모 ID → 자녀 ID'가 온다.
      // ID에 공백이 있어도 화살표 양쪽을 독립된 전체 ID로 취급한다.
      final colon = issue.indexOf(':');
      if (colon < 0) continue;
      final details = issue.substring(colon + 1).trim();
      for (final id in details.split(RegExp(r'\s*→\s*'))) {
        if (knownIds.contains(id.trim())) involved.add(id.trim());
      }
    }
    return involved;
  }

  Future<void> _reviewApproximateYear(Person person, {bool death = false}) async {
    if (_saved || _saving) return;
    final current = death ? person.deathDateSolar : person.birthDateSolar;
    final source = death ? person.deathDateLunar : person.birthDateLunar;
    final label = death ? '사망' : '출생';
    if (current?.isNotEmpty == true && !current!.startsWith('about ')) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('이미 입력된 $label 날짜가 있습니다. 인물 수정에서 확인하세요.'),
      ));
      return;
    }
    final controller = TextEditingController();
    final anchorGeneration = TextEditingController();
    final targetGeneration = TextEditingController(text: person.sega?.toString() ?? '');
    final generationLength = TextEditingController(text: '30');
    final anchorSource = TextEditingController();
    var byGeneration = false;
    var sameBasis = false;
    final ganzhi = LunarService.explicitYearGanzhi(source ?? '');
    final candidates = ganzhi == null ? <int>[] : LunarService.estimateYearsFromInput(ganzhi);
    int? selectedYear;
    try {
      final route = DialogRoute<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
          final anchorYear = int.tryParse(controller.text.trim());
          final anchorSega = int.tryParse(anchorGeneration.text.trim());
          final targetSega = int.tryParse(targetGeneration.text.trim());
          final interval = int.tryParse(generationLength.text.trim());
          final model = byGeneration && sameBasis &&
                  anchorSource.text.trim().isNotEmpty && interval != null
              ? LunarService.approximateYearByGeneration(
                  ancestorBirthYear: anchorYear, ancestorGeneration: anchorSega,
                  personGeneration: targetSega, yearsPerGeneration: interval)
              : null;
          final reference = byGeneration
              ? int.tryParse((model ?? '').replaceFirst('about ', '')) : anchorYear;
          final proposal = reference == null ? null : selectedYear != null
              ? 'about $selectedYear'
              : ganzhi == null ? (byGeneration ? model : null)
              : LunarService.approximateYear(source ?? '', referenceYear: reference);
          return AlertDialog(
            title: Text('$label 연도 추정 검토'),
            content: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('족보 원문: ${source ?? "없음"}'),
                Text('세대: ${person.sega?.toString() ?? "미상"}'),
                if (candidates.isNotEmpty)
                  Text('가능한 간지 연도 (1000~2100): ${candidates.join(', ')}'),
                if (!death)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('세대 차이로 출생 연도 추정'),
                    value: byGeneration,
                    onChanged: (value) => refresh(() {
                      byGeneration = value;
                      sameBasis = false;
                      selectedYear = null;
                    }),
                  ),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: byGeneration ? '기준 인물의 확인된 출생 서기' : '근거가 있는 기준 서기 연도',
                    hintText: '예: 1650',
                  ),
                  onChanged: (_) => refresh(() => selectedYear = null),
                ),
                if (byGeneration) ...[
                  TextField(
                    controller: anchorGeneration,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '기준 인물의 世 번호'),
                    onChanged: (_) => refresh(() => selectedYear = null),
                  ),
                  TextField(
                    controller: targetGeneration,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '대상 인물의 世 번호'),
                    onChanged: (_) => refresh(() => selectedYear = null),
                  ),
                  TextField(
                    controller: generationLength,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '가정한 세대 간격 (20~40년)'),
                    onChanged: (_) => refresh(() => selectedYear = null),
                  ),
                  TextField(
                    controller: anchorSource,
                    decoration: const InputDecoration(labelText: '기준 인물·출처'),
                    onChanged: (_) => refresh(() => selectedYear = null),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('같은 시조·같은 世 계산 기준임을 확인했습니다'),
                    value: sameBasis,
                    onChanged: (value) => refresh(() {
                      sameBasis = value ?? false;
                      selectedYear = null;
                    }),
                  ),
                  const Text('시조를 1世로 세어 후손으로 갈수록 번호가 커지는 기준입니다. 世孫·代孫 표기를 자동 환산하지 않습니다.'),
                  if (model != null) ...[
                    Text('세대 계산: $anchorYear + 세대 차이 ${targetSega! - anchorSega!} × $interval년 = ${GanzhiYearLabel.displayDate(model, null)}'),
                    if (ganzhi != null) const Text('이 계산값 근처의 간지 후보를 대조합니다. 가장 가까운 후보도 확정 연도는 아닙니다.'),
                  ],
                  const Text('세대 간격은 가정값입니다. 세대가 멀어질수록 오차가 누적되며 ±5년 등의 정확도를 보장하지 않습니다. 과거 합격년·묘비 건립년은 출생년으로 넣지 마세요.'),
                ],
                if (candidates.isNotEmpty)
                  DropdownButtonFormField<int>(
                    initialValue: selectedYear,
                    decoration: const InputDecoration(labelText: '연도 직접 선택 (선택 사항)'),
                    hint: const Text('선택하지 않으면 가까운 연도 제안'),
                    items: [for (final year in candidates)
                      DropdownMenuItem(value: year, child: Text('$year'))],
                    onChanged: reference == null ? null :
                        (value) => refresh(() => selectedYear = value),
                  ),
                const SizedBox(height: 12),
                Text('후보: ${proposal == null ? "간지·기준 연도를 확인하세요" : GanzhiYearLabel.displayDate(proposal, null)}'),
                const Text('60갑자는 반복됩니다. 추정 연도는 확정값이 아닙니다. 같은 거리의 후보가 둘이면 연도를 제안하지 않습니다.'),
              ],
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx),
                  child: const Text('취소')),
              FilledButton(
                onPressed: proposal == null ? null :
                    () => Navigator.pop(ctx, proposal),
                child: const Text('승인'),
              ),
            ],
          );
        }),
      );
      final approved = await Navigator.of(context).push(route);
      // pop의 결과는 닫힘 애니메이션보다 먼저 반환될 수 있다.
      // 입력 필드가 제거된 뒤 컨트롤러를 해제해야 한다.
      await route.completed;
      if (approved == null || !mounted || _saved || _saving) return;
      setState(() {
        if (death) {
          person.deathDateSolar = approved;
        } else {
          person.birthDateSolar = approved;
        }
        person.reasonStatement = [
          if (person.reasonStatement?.isNotEmpty == true) person.reasonStatement!,
          if (byGeneration)
            '출생 세대 추정: 기준 ${anchorSource.text.trim()}, 출생 ${controller.text.trim()}년, 기준 ${anchorGeneration.text.trim()}世 → 대상 ${targetGeneration.text.trim()}世, 세대 간격 ${generationLength.text.trim()}년 가정, 동일 世 기준 확인. 원문 ${source ?? "없음"}, ${selectedYear == null ? "계산/간지 대조" : "간지 후보 직접 선택"}: $approved. 누적 오차 미확정.'
          else
            '$label 간지 ${source ?? ""}, 검토자가 입력한 기준 연도 ${controller.text.trim()}년에서 ${selectedYear == null ? "추정" : "후보 직접 선택"}: $approved',
        ].join('\n');
        _relationshipsReviewed = false;
      });
    } finally {
      for (final input in [controller, anchorGeneration, targetGeneration,
          generationLength, anchorSource]) {
        input.dispose();
      }
    }
  }

  /// 성씨가 이미 '씨'로 끝나면 중복으로 붙이지 않는다.
  /// 실제 이름을 만들어 저장하지 않는 화면 표시 전용 값이다.
  String _unknownWomanLabel(Person person) {
    final surname = (person.surnameHangul ?? person.surnameHanja ?? '').trim();
    if (surname.isEmpty) return '성씨 미상';
    return surname.endsWith('씨') || surname.endsWith('氏')
        ? surname : '$surname씨';
  }

  Future<void> _saveReviewedPersons() async {
    if (_saved || _saving) return;
    if (_persons.isEmpty || _persons.any((p) => p.gender != 'F' &&
        p.nameHanja.trim().isEmpty && p.nameHangul.trim().isEmpty && p.nameRoman.trim().isEmpty &&
        (p.generatedName ?? '').trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('이름이 비어 있는 후보를 수정하거나 제외하세요.')));
      return;
    }
    final issues = ParentChildReview.validateReviewedBatch(_persons);
    if (issues.isNotEmpty) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('저장 전 확인할 관계 ${issues.length}건'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('아래 ID를 인물 이름과 대조한 뒤 관계 검토 메뉴에서 수정하세요.'),
                const SizedBox(height: 12),
                ...issues.map((issue) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _describeRelationshipIssue(issue),
                  ),
                )),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('관계 검토로 돌아가기'))],
        ),
      );
      return;
    }
    if (_reviewStep != 1 || !_relationshipsReviewed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('가족관계 검토 완료를 먼저 확인해 주세요.')),
      );
      return;
    }
    setState(() => _saving = true);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('검토한 인물 저장 확인'),
        content: SingleChildScrollView(
          child: Text(
            '저장 대상: ${_persons.length}명\n'
            '검토 중 제외한 후보: ${_excluded.length}명\n'
            '부친·모친 모두 연결: ${_persons.where((p) => p.fatherId != null && p.motherId != null).length}명\n'
            '한쪽만 연결: ${_persons.where((p) => (p.fatherId == null) != (p.motherId == null)).length}명\n'
            '부모 미연결: ${_persons.where((p) => p.fatherId == null && p.motherId == null).length}명\n\n'
            '연결 상태는 원본 족보와 검토한 결과입니다. '
            '미연결 관계를 임의로 생성하지 않습니다.\n'
            '원본 이미지와 OCR 원문은 변경하지 않습니다.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('저장')),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _saving = false);
      return;
    }
    // Recheck immediately before persistence, after the confirmation dialog.
    // No invalid relationship or stale review approval may be written.
    final finalIssues = ParentChildReview.validateReviewedBatch(_persons);
    if (finalIssues.isNotEmpty || !_relationshipsReviewed || _reviewStep != 1) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('저장 직전 관계 검증이 실패했습니다. 관계를 다시 확인하세요.'),
      ));
      return;
    }
    try {
      await DbService.instance.upsertPersonsAtomically(_persons, sourceOcrText: widget.rawText);
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('저장 전 인물·가족관계 확인 필요'),
          content: SingleChildScrollView(
            child: Text('저장하지 않았습니다. 아래 내용을 확인하고 수정한 뒤 다시 저장하세요.\\n\\n${error.message}'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('검토 화면으로 돌아가기'),
            ),
          ],
        ),
      );
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장 중 오류가 발생했습니다. 다시 시도해 주세요.')),
      );
      return;
    }
    if (!mounted) return;
    // 저장은 확정되었으므로 조회 실패를 저장 실패로 안내하지 않는다.
    setState(() {
      _saved = true;
      _saving = false;
    });
    try {
      final stored = await DbService.instance.listPersons();
      if (!mounted) return;
      // 족보에 적힌 차례대로 보여야 원본과 맞춰 보기 쉽다.
      final storedById = {for (final p in stored) p.id: p};
      final verified = [for (final p in _persons) ?storedById[p.id]];
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('저장 완료 · 데이터 확인 (${verified.length}명)'),
          content: SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(verified.length == _persons.length
                  ? '저장된 인물 정보를 데이터베이스에서 다시 불러왔습니다.'
                  : '저장 대상 ${_persons.length}명 중 ${verified.length}명이 조회됩니다. 목록을 확인하세요.'),
              const SizedBox(height: 12),
              Flexible(child: ListView.builder(
                shrinkWrap: true,
                itemCount: verified.length,
                itemBuilder: (_, index) {
                  final p = verified[index];
                  final displayName = p.gender == 'F' &&
                          p.nameHanja.isEmpty && p.nameHangul.isEmpty
                      ? _unknownWomanLabel(p)
                      : '${p.surnameHangul ?? ""}${p.nameHangul.isNotEmpty ? p.nameHangul : p.nameHanja}';
                  return ListTile(
                    dense: true,
                    title: Text('${p.sega != null ? "${p.sega}世 · " : ""}$displayName'
                        ' ${p.nameHanja.isNotEmpty ? "(${p.nameHanja})" : ""}'),
                    subtitle: Text([
                      if (p.birthDateLunar?.isNotEmpty == true) '출생 ${p.birthDateLunar}',
                      if (p.deathDateLunar?.isNotEmpty == true) '사망 ${p.deathDateLunar}',
                      if (p.spouseHanja?.isNotEmpty == true) '배우자/사위 ${p.spouseHanja}',
                      if (p.spouseFather?.isNotEmpty == true) '장인 ${p.spouseFather}',
                    ].join(' · ')),
                  );
                },
              )),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('이 화면에서 확인')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              child: const Text('저장 인물 목록으로 이동'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장은 완료됐지만 저장 목록을 확인하지 못했습니다. 인물 목록에서 확인해 주세요.')),
      );
    }
  }

  Future<void> _rereadRegion() async {
    if (_rereading || _saving) return;
    setState(() => _rereading = true);
    try {
      final path = await Navigator.push<String>(context, MaterialPageRoute(
          builder: (_) => CropScreen(imagePath: widget.imagePath)));
      if (path == null || !mounted) return;
      final result = await OcrService.recognize(path, singleColumn: true);
      if (!mounted) return;
      final selected = await showDialog<Person>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('선택 영역 재판독 후보'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('원본과 대조하고 필요한 글자만 복사해 인물 내용을 수정하세요. 기존 이름과 관계는 자동 변경하지 않습니다.'),
            const SizedBox(height: 12),
            SelectableText(result.text.trim().isEmpty ? '판독된 글자가 없습니다.' : result.text),
          ])),
        actions: [
          if (result.text.trim().isNotEmpty)
            TextButton(onPressed: () async {
              try {
                await Clipboard.setData(ClipboardData(text: result.text));
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('후보를 복사했습니다.')));
              } catch (_) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('복사하지 못했습니다. 후보를 직접 선택해 복사하세요.')));
              }
            },
                child: const Text('후보 복사')),
          if (!_saved && !_saving && _persons.isNotEmpty)
            PopupMenuButton<Person>(
              tooltip: '수정할 인물 선택',
              onSelected: (person) => Navigator.pop(ctx, person),
              itemBuilder: (_) => [for (final p in _persons)
                PopupMenuItem(value: p, child: Text('${p.displayName} · ${p.id}'))],
              child: const Padding(padding: EdgeInsets.all(12), child: Text('인물 수정'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('닫기')),
        ],
      ));
      if (selected != null && mounted && !_saved && !_saving) {
        await _editCandidate(selected);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('선택 영역을 읽지 못했습니다. 원본을 확인하고 다시 시도하세요.')));
      }
    } finally {
      if (mounted) setState(() => _rereading = false);
    }
  }

  Future<void> _addPerson({String? sourceRegion, Person? comparison}) async {
    if (_saved || _saving) return;
    final candidate = Person(id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
        sourceImagePath: widget.imagePath,
        nameHanja: comparison?.nameHanja ?? '',
        nameHangul: comparison?.nameHangul ?? '',
        surnameHanja: comparison?.surnameHanja,
        surnameHangul: comparison?.surnameHangul,
        spouseHanja: comparison?.gender == 'F' ? comparison?.spouseHanja : null,
        spouseHangul: comparison?.gender == 'F' ? comparison?.spouseHangul : null,
        gender: comparison?.gender ?? 'U',
        rawText: sourceRegion,
        sourceDocumentPath: widget.sourceDocumentPath,
        sourcePageNumber: widget.sourcePageNumber,
        reasonStatement: sourceRegion == null ? null :
          '사용자가 선택한 OCR 문장 · 원본 대조 필요${widget.sourcePageNumber == null ? "" : " · 입력 문서 ${widget.sourcePageNumber}쪽"}');
    final person = await showDialog<Person>(context: context,
        builder: (_) => CandidateEditor(person: candidate));
    if (person == null || !mounted || _saved || _saving) return;
    setState(() {
      _persons.add(person);
      _relationshipsReviewed = false;
    });
  }

  Set<String> _attentionIds() => {
    for (final person in _persons)
      if (person.reviewStatus != Person.reviewReviewed &&
          ReviewQueue.flagsFor(person, _persons, rawText: widget.rawText).isNotEmpty)
        person.id,
  };

  void _setReviewStatus(Person person, String status) {
    if (_saved || _saving) return;
    setState(() => ReviewQueue.mark(person, status));
  }

  bool _containsOcrExcerpt(String value) => value.trim().isNotEmpty &&
      widget.rawText.split('\n[OCR 비교 결과 · 전체/세로 열]\n')
          .any((result) => result.contains(value));

  Future<void> _addPersonFromOcr() async {
    if (_saved || _saving) return;
    var inputText = '';
    final source = await showDialog<String>(context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
        return AlertDialog(
          title: const Text('OCR 문장으로 인물 추가'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('인식 결과에서 확인할 문장을 그대로 복사해 붙여 넣고 원본 이미지와 대조하세요. 직접 판독한 내용은 인물 추가 메뉴에서 입력하세요.'),
            TextField(minLines: 2, maxLines: 5,
              decoration: InputDecoration(labelText: '확인할 OCR 문장',
                errorText: inputText.trim().isNotEmpty && !_containsOcrExcerpt(inputText)
                    ? '화면의 OCR 결과와 정확히 일치하는 문장을 붙여 넣으세요.' : null),
              onChanged: (value) => refresh(() => inputText = value)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
            FilledButton(onPressed: !_containsOcrExcerpt(inputText) ? null :
              () => Navigator.pop(ctx, inputText), child: const Text('인물 내용 입력')),
          ],
        );
      }));
    if (source == null || !mounted || _saved || _saving) return;
    await _addPerson(sourceRegion: source);
  }

  /// 일괄 추정 대신 사용자가 검토한 개별 인물에만 성씨를 적용한다.
  Future<void> _applySurname() async {
    if (_saved || _saving) return;
    final entered = await showSurnameInputDialog(context);
    if (entered == null || !mounted || _saved || _saving) return;
    final sHanja = entered.$1, sHangul = entered.$2;
    final candidates = _persons.where(
      (p) => SurnameReview.eligible(p, sHanja, sHangul),
    ).toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('성씨를 보완할 인물이 없습니다.')),
      );
      return;
    }

    final selectedIds = <String>{};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('성씨 적용 인물 개별 선택'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text('원문을 확인한 인물만 선택하세요. '
                    '딸도 직접 선택할 수 있습니다. 성별 미확인 인물과 기존 성씨는 변경하지 않습니다.'),
                ...candidates.map((p) => CheckboxListTile(
                  value: selectedIds.contains(p.id),
                  onChanged: (checked) => refresh(() {
                    if (checked == true) {
                      selectedIds.add(p.id);
                    } else {
                      selectedIds.remove(p.id);
                    }
                  }),
                  title: Text('${p.displayName} (${p.gender == 'F' ? '여' : '남'}, ID: ${p.id})'),
                  subtitle: Text('세대: ${p.sega?.toString() ?? "미상"}'
                      '${p.rawText?.trim().isNotEmpty == true ? " · 원문: ${p.rawText!.trim()}" : ""}',
                      maxLines: 3, overflow: TextOverflow.ellipsis),
                )),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
                child: const Text('취소')),
            TextButton(
              onPressed: selectedIds.isEmpty
                  ? null : () => Navigator.pop(ctx, true),
              child: Text('선택한 ${selectedIds.length}명에 적용'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || _saved || _saving) return;
    int applied;
    try {
      applied = SurnameReview.applySelected(
        _persons, selectedIds, hanja: sHanja, hangul: sHangul,
      );
    } on StateError {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('인물 정보가 변경되었습니다. 다시 선택해 주세요.'),
      ));
      return;
    }
    if (applied > 0) {
      setState(() => _relationshipsReviewed = false);
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('선택한 인물 $applied명의 누락된 성씨를 보완했습니다.'),
    ));
  }

  Future<void> _showFamilyCandidates() async {
    if (_saved || _saving) return;
    final sourceById = {for (final person in _persons) person.id: person};
    final rows = [for (final person in _persons)
      ...FamilyNameCandidates.fromPerson(person)];
    final selected = await showDialog<List<FamilyNameCandidate>>(
      context: context, builder: (_) => FamilyCandidatesDialog(
          rows: rows, existingIds: _persons.map((p) => p.id).toSet(),
          sourceNames: {for (final p in _persons)
            p.id: [p.nameHanja, p.nameHangul, p.spouseHanja ?? '', '이름 미상']
                .firstWhere((name) => name.trim().isNotEmpty)}));
    if (selected == null || selected.isEmpty || !mounted || _saved || _saving) return;
    setState(() {
      final ids = _persons.map((p) => p.id).toSet();
      for (final row in selected) {
        final source = sourceById[row.sourcePersonId];
        if (source != null && ids.add(row.candidateId)) {
          _persons.add(row.materialize(source));
        }
      }
      _relationshipsReviewed = false;
      _reviewStep = 0;
    });
  }

  List<Person> get _comparisonNames => widget.comparisonNames.where((candidate) {
    return !_persons.any((person) => person.gender == candidate.gender &&
        (candidate.gender == 'F'
            ? person.spouseHanja == candidate.spouseHanja
            : person.nameHanja == candidate.nameHanja));
  }).toList();

  int get _reviewRegionCount => widget.unparsedRegions.length + _comparisonNames.length;

  void _showUnparsedRegions() {
    final comparisons = _comparisonNames;
    showDialog<void>(context: context, builder: (ctx) {
      Widget tile(String title, String source, [Person? candidate]) => ListTile(
          title: Text(title), subtitle: SelectableText(source),
          trailing: TextButton(
            onPressed: _saved || _saving ? null : () {
              Navigator.pop(ctx);
              _addPerson(sourceRegion: source, comparison: candidate);
            },
            child: const Text('인물 추가'),
          ));
      return AlertDialog(
        title: Text('인물 미분류 구획 ($_reviewRegionCount건)'),
        content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('원본 이미지와 대조해 누락 인물을 추가하세요. 子·女 표시가 없는 기록은 '
                '앞 쪽 인물에게서 이어진 내용일 수 있으니 앞 쪽을 먼저 확인하세요.'),
            const SizedBox(height: 8),
            for (final (index, source) in widget.unparsedRegions.indexed)
              tile('구획 ${index + 1}', source),
            if (comparisons.isNotEmpty) ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: widget.unparsedRegions.isEmpty,
              title: Text('다르게 읽은 이름 ${comparisons.length}건'),
              subtitle: const Text('다른 엔진의 판독입니다. 대부분 이미 목록에 있는 인물이지만 '
                  '빠진 형제가 섞여 있을 수 있습니다.'),
              children: [for (final candidate in comparisons)
                tile('비교 OCR 후보 · ${candidate.gender == 'F'
                    ? '女 ${candidate.spouseHanja ?? ''}' : candidate.nameHanja}',
                    candidate.rawText ?? '', candidate)],
            ),
          ]),
        )),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('닫기'))],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final hangulText = HanjaDict.instance.toHangul(widget.rawText);
    return Scaffold(
      appBar: AppBar(
        title: Text('결과 ${_persons.length}명'),
        actions: [
          if (_reviewRegionCount > 0)
            IconButton(icon: const Icon(Icons.find_in_page_outlined),
              tooltip: '인물 미분류 구획', onPressed: _showUnparsedRegions),
          IconButton(icon: const Icon(Icons.people_outline),
            tooltip: '가족 이름 후보 목록', onPressed: _showFamilyCandidates),
          IconButton(
            icon: const Icon(Icons.drive_file_rename_outline),
            tooltip: '성씨 입력',
            onPressed: _saved || _saving ? null : _applySurname,
          ),
          if (!_saved && _excluded.isNotEmpty) IconButton(
            icon: const Icon(Icons.undo),
            tooltip: '제외 복원',
            onPressed: _saving ? null : _restoreLastExcluded,
          ),
          IconButton(
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: '인물 추가',
            onPressed: _saved || _saving ? null : _addPerson,
          ),
        ],
      ),
      bottomNavigationBar: _saved ? null : SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: FilledButton.icon(
        onPressed: _saving || _reviewStep != 1 || !_relationshipsReviewed
            ? null : _saveReviewedPersons,
        icon: const Icon(Icons.save),
        label: Text(_saving ? '저장 중...' : '검토한 인물 저장'),
      ))),
      body: SafeArea(
        child: DefaultTabController(
          length: 3,
          child: Column(children: [
            const TabBar(
              isScrollable: true, tabAlignment: TabAlignment.start,
              tabs: [Tab(text: '추출 인물'), Tab(text: '한자/한글'), Tab(text: '원본 이미지')],
              labelColor: HanjiColors.muk, indicatorColor: HanjiColors.ju,
            ),
            Expanded(child: NestedScrollView(
            headerSliverBuilder: (_, __) => [SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: HanjiColors.hanjiLight,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: HanjiColors.hanjiDark),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('족보 원문 대조 · 인물 검토',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700,
                            color: HanjiColors.muk)),
                    const SizedBox(height: 8),
                    const Text('1단계 · 인물 정보 수정 → 2단계 · 가족관계 검토 → 3단계 · 저장',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                            color: HanjiColors.muk)),
                    if (widget.engineProblem != null) ...[
                      const SizedBox(height: 8),
                      const Text('이 기기에서 새 한자 엔진을 쓰지 못해 기본 엔진으로 읽었습니다. '
                          '틀린 글자가 많을 수 있으니 원문과 꼭 대조하세요.',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700,
                              color: HanjiColors.ju)),
                      SelectableText('원인: ${widget.engineProblem}', maxLines: 2,
                          style: const TextStyle(fontSize: 12, color: HanjiColors.muk)),
                    ],
                    if (widget.unreadRows.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('위에서 ${widget.unreadRows.join(', ')}번째 세대 칸은 읽지 못해 아래 '
                          '결과에 빠져 있습니다. 사진을 다시 읽거나 직접 추가하세요.',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700,
                              color: HanjiColors.ju)),
                    ],
                    if (_reviewRegionCount > 0)
                      TextButton.icon(
                        onPressed: _showUnparsedRegions,
                        icon: const Icon(Icons.find_in_page_outlined),
                        label: Text('미분류 구획 $_reviewRegionCount건 확인'),
                      ),
                    Row(children: [
                      Expanded(child: OutlinedButton(
                        onPressed: _saving || _saved ? null : () => setState(() {
                          _reviewStep = 0;
                          _relationshipsReviewed = false;
                        }),
                        child: const Text('1. 내용 수정'),
                      )),
                      const SizedBox(width: 8),
                      Expanded(child: FilledButton.tonal(
                        onPressed: _saving || _saved ? null : () => setState(() {
                          _reviewStep = 1;
                        }),
                        child: const Text('2. 관계 검토'),
                      )),
                    ]),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('가족관계 검토 완료'),
                      subtitle: const Text('먼저 인물 이름을 수정하고 부모 연결과 원본 기록을 대조한 뒤 체크하세요. 관계 오류가 남아 있으면 완료할 수 없습니다.'),
                      value: _relationshipsReviewed,
                      onChanged: _saved || _saving || _reviewStep != 1 ||
                              ParentChildReview.validateReviewedBatch(_persons).isNotEmpty
                          ? null
                          : (value) => setState(
                              () => _relationshipsReviewed = value ?? false),
                    ),
                    if (_reviewStep == 1)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('관계 오류 인물만 보기'),
                        subtitle: Text(
                          '현재 검증 오류 ${ParentChildReview.validateReviewedBatch(_persons).length}건'
                          ' · 관련 인물 ${_relationshipIssueIds().length}명',
                        ),
                        value: _showOnlyRelationshipIssues,
                        onChanged: (value) => setState(
                          () => _showOnlyRelationshipIssues = value ?? false),
                      ),
                    if (_reviewStep == 1 &&
                        ParentChildReview.validateReviewedBatch(_persons).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('수정이 필요한 가족관계',
                                    style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 6),
                                ...ParentChildReview.validateReviewedBatch(_persons)
                                    .map((issue) => Padding(
                                          padding: const EdgeInsets.only(bottom: 6),
                                          child: Text(_describeRelationshipIssue(issue)),
                                        )),
                                const Text('해당 인물의 부모 연결을 원본과 대조해 수정하세요.'),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_reviewStep == 1 &&
                        ParentChildReview.validateReviewedBatch(_persons).isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          '가족관계 오류가 남아 있습니다. 아래 「관계 오류 인물만 보기」를 선택하고 원문과 대조해 수정하세요.',
                          style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (_reviewStep == 1) ...[
                      const SizedBox(height: 6),
                      Text(
                        '부모 양쪽 연결 ${_persons.where((p) => p.fatherId != null && p.motherId != null).length}명'
                        ' · 일부 연결 ${_persons.where((p) => (p.fatherId == null) != (p.motherId == null)).length}명'
                        ' · 미연결 ${_persons.where((p) => p.fatherId == null && p.motherId == null).length}명',
                        style: const TextStyle(fontSize: 12, color: HanjiColors.mukSoft),
                      ),
                      const Text('미연결은 오류로 단정하지 않습니다. 원본 기록과 대조해 확인하세요.',
                          style: TextStyle(fontSize: 12, color: HanjiColors.mukSoft)),
                    ],
                    Text('검토 대상 ${_persons.length}명  ·  제외 ${_excluded.length}명',
                        style: const TextStyle(fontSize: 15,
                            fontWeight: FontWeight.w600, color: HanjiColors.ju)),
                    Text(ReviewQueue.summarize(_persons, rawText: widget.rawText).label,
                        key: const Key('review-summary'),
                        style: const TextStyle(fontSize: 14, color: HanjiColors.muk)),
                    if (_reviewStep == 0)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('확인이 필요한 인물만 보기'),
                        subtitle: const Text('이름 누락, 판독 경로 간 불일치, 수정한 이름, 세대 미확인, '
                            '양자·출계, 페이지 이어짐, 부모 미연결, 불명확 표시를 모읍니다. '
                            '여기 없는 인물도 원본과 대조하세요.'),
                        value: _showOnlyAttention,
                        onChanged: (value) => setState(
                            () => _showOnlyAttention = value ?? false),
                      ),
                    const Text('누락·오독은 원문을 대조해 수정하거나 인물을 추가하세요.',
                        style: TextStyle(fontSize: 12, color: HanjiColors.mukSoft)),
                    TextButton.icon(
                      onPressed: () => setState(() => _showReviewGuide = !_showReviewGuide),
                      icon: Icon(_showReviewGuide ? Icons.expand_less : Icons.expand_more),
                      label: Text(_showReviewGuide ? '검토 안내 접기' : '검토 안내 펼치기'),
                    ),
                    if (_showReviewGuide)
                      const Text('원본 이미지와 한자 OCR을 대조한 뒤 이름과 가족관계를 확인하세요. '
                        '인물이 아닌 후보는 제외할 수 있으며 저장 전까지 데이터베이스에 반영되지 않습니다.',
                        style: TextStyle(fontSize: 13, height: 1.5,
                            color: HanjiColors.mukSoft)),
                  ],
                ),
              ),
            )),
            SliverToBoxAdapter(child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                const Icon(Icons.format_size, size: 19,
                    color: HanjiColors.mukSoft),
                const SizedBox(width: 8),
                const Expanded(child: Text('큰 글씨로 인물 확인',
                    style: TextStyle(fontSize: 14))),
                Switch(
                  value: _largeText,
                  onChanged: (value) => setState(() => _largeText = value),
                ),
              ]),
            ),
            Builder(builder: (tabContext) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                Expanded(child: TextButton.icon(
                  onPressed: () => DefaultTabController.of(tabContext).animateTo(2),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('원본 족보 보기'),
                )),
                Expanded(child: TextButton.icon(
                  onPressed: () => DefaultTabController.of(tabContext).animateTo(0),
                  icon: const Icon(Icons.people_outline),
                  label: const Text('인물 검토로 이동'),
                )),
              ]),
            )),
            if (_imageTransform.value.getMaxScaleOnAxis() > 1.01)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _resetImageZoom,
                  icon: const Icon(Icons.center_focus_strong),
                  label: const Text('이미지 확대 초기화'),
                ),
              ),
            ]))],
            body: TabBarView(children: [
                _PersonList(persons: _persons, onEstimate: _reviewApproximateYear, onEstimateDeath: (p) => _reviewApproximateYear(p, death: true), onDelete: _deletePerson, onEdit: _editCandidate, onParent: _chooseParent, onUnlink: _clearParentLinks, saved: _saved || _saving, largeText: _largeText, relationshipMode: _reviewStep == 1, rawText: widget.rawText, onReviewStatus: _setReviewStatus, issueIds: _reviewStep == 1 && _showOnlyRelationshipIssues ? _relationshipIssueIds() : _reviewStep == 0 && _showOnlyAttention ? _attentionIds() : null),
                _TextCompare(hanja: widget.rawText, hangul: hangulText,
                    onAddFromOcr: _saved || _saving ? null : _addPersonFromOcr),
                Column(children: [
                  TextButton.icon(
                    onPressed: _rereading || _saving ? null : _rereadRegion,
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: Text(_rereading ? '선택 영역 인식 중...' : '세로열 영역 선택 후 재판독')),
                  Expanded(child: Container(
                  color: Colors.black,
                  child: InteractiveViewer(
                    transformationController: _imageTransform,
                    minScale: 1.0,
                    maxScale: 8.0,
                    panEnabled: true,
                    onInteractionEnd: (_) => setState(() {}),
                    child:
                        SourceImage(widget.imagePath),
                  ),
                )),
                ]),
              ]),
          )),
          ]),
        ),
      ),
    );
  }
}

class _PersonList extends StatelessWidget {
  final List<Person> persons;
  final Future<void> Function(Person) onEstimate;
  final Future<void> Function(Person) onEstimateDeath;
  final Future<void> Function(Person) onDelete;
  final Future<void> Function(Person) onEdit;
  final Future<void> Function(Person) onParent;
  final void Function(Person) onUnlink;
  final bool saved;
  final bool largeText;
  final bool relationshipMode;
  final Set<String>? issueIds;
  final String rawText;
  final void Function(Person, String) onReviewStatus;
  const _PersonList({required this.persons, required this.onEstimate, required this.onEstimateDeath, required this.onDelete, required this.onEdit, required this.onParent, required this.onUnlink, required this.saved, required this.largeText, required this.relationshipMode, required this.rawText, required this.onReviewStatus, this.issueIds});

  static String _statusLabel(String status) => switch (status) {
        Person.reviewReviewed => '검수 완료',
        Person.reviewUncertain => '불명확',
        _ => '검수 전',
      };

  // 날짜·좌향 풀이. 원문은 그대로 두고 옆에 덧붙인다.
  static String _r(String? s) {
    final reading = JokboReading.any(s);
    return reading == null ? '' : ' → $reading';
  }

  // 한자(한글) 표기
  static String _a(String? s) =>
      (s == null || s.trim().isEmpty) ? '' : HanjaDict.instance.annotate(s.trim());

  @override
  Widget build(BuildContext context) {
    if (persons.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              '인물이 없습니다.\n"한자/한글" 탭에서 원본 텍스트를 확인하여\n수동 입력으로 이어가실 수 있습니다.',
              textAlign: TextAlign.center,
              style: TextStyle(color: HanjiColors.mukSoft, height: 1.6)),
        ),
      );
    }
    final visiblePersons = issueIds == null
        ? persons
        : persons.where((person) => issueIds!.contains(person.id)).toList();
    if (visiblePersons.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            issueIds == null
                ? '표시할 인물이 없습니다.'
                : relationshipMode
                ? '현재 목록에서 확인할 관계 오류 인물이 없습니다.\n'
                  '오류가 인물 ID 중복 등 목록 전체에 관한 것인지도 확인하세요.'
                : '자동 점검에서 확인 필요로 분류된 인물이 없습니다.\n'
                  '자동 점검이 모든 오독을 찾지는 못하므로 원본과 대조하세요.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final generationCounts = <int?, int>{};
    for (final person in persons) {
      generationCounts.update(person.sega, (n) => n + 1, ifAbsent: () => 1);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: visiblePersons.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final p = visiblePersons[i];
        final isFemale = p.gender == 'F';
        // v2.6(#7) — 아들은 \"성+이름\" 으로 합쳐 표기 (성씨가 있으면).
        final sHangul = p.surnameHangul ?? '';
        final fullHangul = (!isFemale &&
                sHangul.isNotEmpty &&
                p.nameHangul.isNotEmpty &&
                !p.nameHangul.startsWith(sHangul))
            ? sHangul + p.nameHangul
            : p.nameHangul;
        // 관계 표기가 있는 경우에만 딸이나 배우자 관계를 표시한다.
        final segaPrefix = p.sega != null ? '[${p.sega}世] ' : '';
        final String nameLine;
        if (isFemale) {
          final daughterRole = DaughterOrder.label(p, persons);
          final ord = daughterRole.isNotEmpty ? daughterRole : '여성';
          final displayed = FemaleNameDisplay.forPerson(p);
          final nm = p.nameHangul.trim().isEmpty && p.nameHanja.trim().isEmpty
              ? '$displayed (개인 이름 미상)' : displayed;
          nameLine = '$segaPrefix$ord (이름: $nm)';
        } else if ((p.generatedName ?? '').trim().isNotEmpty &&
            p.nameHanja.trim().isEmpty && p.nameHangul.trim().isEmpty) {
          nameLine = '$segaPrefix${p.generatedName} (생성 표시명)';
        } else if (p.nameHanja.isNotEmpty) {
          final nm = fullHangul.isNotEmpty ? fullHangul : p.nameHanja;
          nameLine = '$segaPrefix${p.nameHanja} (이름: $nm)';
        } else {
          nameLine = '$segaPrefix${fullHangul.isEmpty ? '(이름 미상)' : fullHangul}';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (i == 0 || visiblePersons[i - 1].sega != p.sega)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
                child: Row(children: [
                  const Icon(Icons.account_tree_outlined, size: 18,
                      color: HanjiColors.ju),
                  const SizedBox(width: 8),
                  Expanded(child: Text(p.sega == null ? '세대 미확인' : '${p.sega}세대',
                      style: const TextStyle(fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: HanjiColors.muk))),
                  Flexible(child: Text('전체 ${generationCounts[p.sega]}명',
                      style: const TextStyle(fontSize: 13,
                          color: HanjiColors.mukSoft))),
                ]),
              ),
            Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
            title: Text(nameLine,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.bold,
                    fontSize: largeText ? 22 : 17, height: 1.4)),
            isThreeLine: relationshipMode,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            subtitle: Text([
              if (relationshipMode)
                '부친: ${p.fatherId == null ? "미연결" : persons.where((candidate) => candidate.id == p.fatherId).map((candidate) => candidate.nameHanja.isNotEmpty ? candidate.nameHanja : candidate.nameHangul).firstOrNull ?? "외부 인물(${p.fatherId})"}',
              if (relationshipMode)
                '모친: ${p.motherId == null ? "미연결" : persons.where((candidate) => candidate.id == p.motherId).map((candidate) => candidate.nameHanja.isNotEmpty ? candidate.nameHanja : candidate.nameHangul).firstOrNull ?? "외부 인물(${p.motherId})"}',

              if (p.ja != null) '字 ${_a(p.ja)}',
              if (p.birthDateLunar != null) '生 ${p.birthDateLunar}${_r(p.birthDateLunar)}',
              if (p.birthDateSolar?.isNotEmpty == true) '서기 ${p.birthDateSolar}',
              if (p.birthPlace != null) '生地 ${_a(p.birthPlace)}',
              if (p.deathDateLunar != null) '卒 ${p.deathDateLunar}${_r(p.deathDateLunar)}',
              if (p.deathDateSolar?.isNotEmpty == true) '사망 서기 ${p.deathDateSolar}',
              if (p.burialPlace != null) '墓 ${_a(p.burialPlace)}${_r(p.burialPlace)}',
              if (p.spouseHanja != null)
                (isFemale ? '夫(사위) ' : '配 ') + _a(p.spouseHanja) +
                    (p.spouseBongwan != null &&
                            !p.spouseHanja!.startsWith(p.spouseBongwan!)
                        ? ' (${_a(p.spouseBongwan)})' : ''),
              if (!isFemale && p.spouseFather != null) '聘父(장인) ${_a(p.spouseFather)}',
              if (!isFemale && p.spouseGrandfather != null) '聘祖 ${_a(p.spouseGrandfather)}',
              if (!isFemale && p.spouseGreatGrandfather != null) '聘曾祖 ${_a(p.spouseGreatGrandfather)}',
              if (!isFemale && p.spouseMaternalGrandfather != null) '聘外祖 ${_a(p.spouseMaternalGrandfather)}',
              if (p.note != null) '※ ${p.note}',
              if (p.reviewFlags.isNotEmpty) '⚠ 확인 필요: ${p.reviewFlags.join(', ')}',
              if (!relationshipMode) '[${_statusLabel(p.reviewStatus)}]',
              if (!relationshipMode && !saved && p.reviewStatus != Person.reviewReviewed)
                ...ReviewQueue.flagsFor(p, persons, rawText: rawText)
                    .where((flag) => flag.kind != 'no_parent')
                    .map((flag) => '△ ${flag.message}'),
            ].where((s) => s.trim().isNotEmpty).join('\n'),
                style: TextStyle(height: 1.55, fontSize: largeText ? 18 : 14)),
            leading: relationshipMode
                ? Icon(
                    p.fatherId == null && p.motherId == null
                        ? Icons.link_off
                        : p.fatherId != null && p.motherId != null
                            ? Icons.account_tree
                            : Icons.account_tree_outlined,
                    color: p.fatherId == null && p.motherId == null
                        ? HanjiColors.mukSoft
                        : HanjiColors.ju,
                  )
                : null,
            trailing: PopupMenuButton<String>(
              tooltip: '인물 작업 메뉴 · 인물 아님 제외',
              icon: const Icon(Icons.more_vert),
              onSelected: (action) {
                switch (action) {
                  case 'estimate':
                    onEstimate(p);
                    break;
                  case 'estimateDeath':
                    onEstimateDeath(p);
                    break;
                  case 'parent':
                    onParent(p);
                    break;
                  case 'unlink':
                    onUnlink(p);
                    break;
                  case 'edit':
                    if (saved) {
                      Navigator.push(context, MaterialPageRoute(
                          builder: (_) => PersonCardScreen(personId: p.id)));
                    } else {
                      onEdit(p);
                    }
                    break;
                  case 'exclude':
                    onDelete(p);
                    break;
                  case Person.reviewReviewed:
                  case Person.reviewUncertain:
                  case Person.reviewUnreviewed:
                    onReviewStatus(p, action);
                    break;
                }
              },
              itemBuilder: (_) => [
                if (!saved)
                  const PopupMenuItem(value: 'estimate',
                    child: ListTile(leading: Icon(Icons.calendar_month),
                      title: Text('만세력 출생 연도 추정'))),
                if (!saved && p.deathDateLunar?.isNotEmpty == true)
                  const PopupMenuItem(value: 'estimateDeath',
                    child: ListTile(leading: Icon(Icons.calendar_month),
                      title: Text('만세력 사망 연도 추정'))),
                if (!saved && relationshipMode)
                  const PopupMenuItem(value: 'parent',
                      child: ListTile(leading: Icon(Icons.account_tree_outlined),
                          title: Text('부모 관계 연결'))),
                if (!saved && relationshipMode && (p.fatherId != null || p.motherId != null))
                  const PopupMenuItem(value: 'unlink',
                      child: ListTile(leading: Icon(Icons.link_off),
                          title: Text('부모 연결 해제'))),
                if (!relationshipMode || saved)
                  PopupMenuItem(value: 'edit',
                    child: ListTile(leading: const Icon(Icons.edit_note),
                        title: Text(saved ? '인물 상세 보기' : '내용 수정'))),
                if (!saved && !relationshipMode && p.reviewStatus != Person.reviewReviewed)
                  const PopupMenuItem(value: Person.reviewReviewed,
                      child: ListTile(leading: Icon(Icons.task_alt),
                          title: Text('원본 대조 · 검수 완료로 표시'))),
                if (!saved && !relationshipMode && p.reviewStatus != Person.reviewUncertain)
                  const PopupMenuItem(value: Person.reviewUncertain,
                      child: ListTile(leading: Icon(Icons.help_outline),
                          title: Text('판독 불명확으로 표시'))),
                if (!saved && !relationshipMode && p.reviewStatus != Person.reviewUnreviewed)
                  const PopupMenuItem(value: Person.reviewUnreviewed,
                      child: ListTile(leading: Icon(Icons.undo),
                          title: Text('검수 전으로 되돌리기'))),
                if (!saved && !relationshipMode)
                  const PopupMenuItem(value: 'exclude',
                      child: ListTile(leading: Icon(Icons.person_remove_outlined),
                          title: Text('인물 아님 — 후보 제외'))),
              ],
            ),
            onTap: saved ? () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => PersonCardScreen(personId: p.id))) : null,
          ),
          // 그림만으로는 뜻을 알기 어려워 자주 쓰는 일은 글자로 적는다.
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 6), child: Wrap(children: [
            if (SourceSnippet.available(p))
              Tooltip(message: '원본 사진에서 위치 보기', excludeFromSemantics: true, child: TextButton.icon(
                onPressed: () => SourceSnippet.showWhole(context, p),
                icon: const Icon(Icons.image_search), label: const Text('원본 위치'))),
            if (!saved && !relationshipMode) ...[
              TextButton.icon(onPressed: () => onEdit(p),
                icon: const Icon(Icons.edit_note), label: const Text('고치기')),
              Tooltip(message: '인물 아님 · 후보 제외', excludeFromSemantics: true, child: TextButton.icon(
                onPressed: () => onDelete(p),
                style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
                icon: const Icon(Icons.delete_outline), label: const Text('제외'))),
            ],
          ])),
          ]),
            ),
          ],
        );
      },
    );
  }
}

class _TextCompare extends StatelessWidget {
  final String hanja;
  final String hangul;
  final VoidCallback? onAddFromOcr;
  const _TextCompare({required this.hanja, required this.hangul, required this.onAddFromOcr});
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: const BoxDecoration(
            border: Border(
                right: BorderSide(color: HanjiColors.mukSoft, width: 0.5)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('OCR 인식 결과 (원본 대조 필요)',
                    style: TextStyle(color: HanjiColors.ju, fontWeight: FontWeight.bold)),
                if (hanja.contains('[OCR 비교 결과 · 전체/세로 열]'))
                  const Text('첫 결과는 인물 분석에 사용된 내용입니다. 아래 OCR 비교 결과는 자동으로 인물 목록에 추가되지 않으므로 원본과 함께 확인하세요.'),
                TextButton.icon(onPressed: onAddFromOcr,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('OCR 문장으로 인물 추가')),
                const Divider(),
                SelectableText(hanja, style: const TextStyle(fontSize: 16, height: 1.8)),
              ],
            ),
          ),
        ),
      ),
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('한글 음',
                    style: TextStyle(color: HanjiColors.ju, fontWeight: FontWeight.bold)),
                const Divider(),
                SelectableText(hangul, style: const TextStyle(fontSize: 16, height: 1.8)),
              ],
            ),
          ),
        ),
      ),
    ]);
  }
}

