import 'dart:convert';

import 'package:flutter/material.dart';
import '../models/person.dart';
import '../services/db_service.dart';
import '../services/person_merge.dart';
import '../services/person_merge_db.dart';
import '../services/person_tasks.dart';
import '../theme/traditional_theme.dart';
import 'person_card_screen.dart';

/// v3.3 — 할 일 목록·중복 후보 화면.
/// v3.5 — 중복 후보를 사람이 확인한 뒤 합치고, 직전 합치기를 되돌릴 수 있다.
/// 자동으로 병합하거나 지우지 않는다.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  static const _undoKey = 'last_merge_undo';
  List<Person> _persons = [];
  bool _loading = true;
  bool _hasUndo = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await DbService.instance.listPersons();
    final undo = await DbService.instance.getConfig(_undoKey);
    if (mounted) {
      setState(() {
        _persons = list;
        _loading = false;
        _hasUndo = undo != null && undo.isNotEmpty;
      });
    }
  }

  Future<void> _openPerson(String id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PersonCardScreen(personId: id)),
    );
    _reload();
  }

  /// 합치기 전 확인 창. 값이 서로 다르면 충돌 목록을 먼저 보여 준다.
  Future<void> _confirmMerge(Person keep, Person remove) async {
    final preview =
        mergePersons(keep: keep, remove: remove, all: _persons);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('두 기록을 합칠까요?'),
        content: SingleChildScrollView(
          child: Text(
            '${personLabel(remove)} 기록을 ${personLabel(keep)} 기록에 합치고, '
            '다른 쪽 기록은 지웁니다.\n\n'
            '빈 항목은 다른 쪽 값으로 채우고, 원문은 둘 다 보존합니다. '
            '합친 뒤에는 이 화면 위쪽의 되돌리기 버튼으로 직전 합치기를 '
            '취소할 수 있습니다.'
            '${preview.conflicts.isEmpty ? '\n\n서로 다른 값은 없습니다.' : '\n\n서로 달라 확인이 필요한 값:\n${preview.conflicts.map((c) => '· $c').join('\n')}\n\n남길 기록의 값을 유지하고, 다른 값은 메모와 확인 필요에 남깁니다.'}',
            style: const TextStyle(height: 1.5),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('확인했으니 합치기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    // 되돌리기용으로 합치기 전 상태(관련 인물 전부)를 저장한다.
    final affected = <Person>[
      keep,
      remove,
      ...preview.updatedOthers.map(
          (u) => _persons.firstWhere((p) => p.id == u.id)),
    ];
    await DbService.instance.setConfig(
        _undoKey, jsonEncode(affected.map((p) => p.toMap()).toList()));
    await DbService.instance.applyMerge(
      merged: preview.merged,
      removeId: remove.id,
      updatedOthers: preview.updatedOthers,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('두 기록을 합쳤습니다. 되돌리기도 가능합니다.')),
    );
    _reload();
  }

  Future<void> _undoMerge() async {
    final raw = await DbService.instance.getConfig(_undoKey);
    if (raw == null || raw.isEmpty) return;
    final rows = (jsonDecode(raw) as List)
        .map((e) => Person.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    await DbService.instance.restorePersons(rows);
    await DbService.instance.setConfig(_undoKey, '');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('합치기를 되돌렸습니다.')),
    );
    _reload();
  }

  IconData _iconFor(PersonTaskKind kind) {
    switch (kind) {
      case PersonTaskKind.reviewFlag:
        return Icons.warning_amber_outlined;
      case PersonTaskKind.missingName:
      case PersonTaskKind.missingHangul:
        return Icons.badge_outlined;
      case PersonTaskKind.missingSega:
        return Icons.account_tree_outlined;
      case PersonTaskKind.missingBirth:
        return Icons.cake_outlined;
      case PersonTaskKind.missingSource:
        return Icons.menu_book_outlined;
    }
  }

  String _summary(Person p) {
    final parts = <String>[
      if (p.sega != null) '${p.sega}세',
      if ((p.birthDateLunar ?? '').isNotEmpty) '生 ${p.birthDateLunar}',
      if ((p.deathDateLunar ?? '').isNotEmpty) '卒 ${p.deathDateLunar}',
      if ((p.spouseHanja ?? '').isNotEmpty) '配 ${p.spouseHanja}',
      if ((p.burialPlace ?? '').isNotEmpty) '墓 ${p.burialPlace}',
    ];
    return parts.isEmpty ? '기록된 정보가 적습니다' : parts.join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final tasks = buildPersonTasks(_persons);
    final duplicates = findDuplicateCandidates(_persons);
    return Scaffold(
      appBar: AppBar(title: const Text('할 일·중복 후보')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                const Text(
                  '확인할 일을 모아 보여 줍니다. 확실하지 않은 것은 비워 둔 채 '
                  '원본과 대조하세요. 중복 후보는 자동으로 합치지 않고, '
                  '원본으로 확인한 뒤에만 합칠 수 있습니다.',
                  style: TextStyle(color: HanjiColors.mukSoft, height: 1.5),
                ),
                if (_hasUndo) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _undoMerge,
                    icon: const Icon(Icons.undo),
                    label: const Text('직전 합치기 되돌리기'),
                  ),
                ],
                const SizedBox(height: 20),
                Text('할 일 ${tasks.length}건',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (tasks.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.check_circle_outline,
                          color: HanjiColors.ju),
                      title: Text('할 일이 없습니다'),
                      subtitle: Text('확인 필요·정보 부족 항목이 없습니다.'),
                    ),
                  )
                else
                  for (final t in tasks)
                    Card(
                      child: ListTile(
                        leading: Icon(_iconFor(t.kind),
                            color: t.priority == 0
                                ? HanjiColors.ju
                                : HanjiColors.mukSoft),
                        title: Text('${t.personLabel} — ${t.title}'),
                        subtitle: Text(t.detail),
                        trailing: const Icon(Icons.chevron_right,
                            color: HanjiColors.mukSoft),
                        onTap: () => _openPerson(t.personId),
                      ),
                    ),
                const SizedBox(height: 24),
                Text('중복 후보 ${duplicates.length}쌍',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (duplicates.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.people_outline,
                          color: HanjiColors.mukSoft),
                      title: Text('중복 후보가 없습니다'),
                      subtitle: Text(
                          '이름과 세대·출생·배우자 등이 함께 같은 쌍이 없습니다. '
                          '이름만 같은 동명이인은 후보로 올리지 않습니다.'),
                    ),
                  )
                else
                  for (final d in duplicates)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${personLabel(d.a)}  ↔  ${personLabel(d.b)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 6),
                            Text('근거: ${d.reasons.join(', ')}',
                                style: const TextStyle(
                                    color: HanjiColors.mukSoft)),
                            const SizedBox(height: 10),
                            _personRow(d.a),
                            const SizedBox(height: 6),
                            _personRow(d.b),
                            const SizedBox(height: 8),
                            const Text(
                              '같은 인물인지 원본으로 확인한 뒤에만 합치세요. '
                              '남길 기록을 고르면 빈 항목은 채워지고, 서로 다른 '
                              '값은 확인 필요로 남습니다.',
                              style: TextStyle(
                                  color: HanjiColors.mukSoft, fontSize: 12),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton.tonal(
                                  onPressed: () => _confirmMerge(d.a, d.b),
                                  child: Text('${personLabel(d.a)} 남기고 합치기'),
                                ),
                                FilledButton.tonal(
                                  onPressed: () => _confirmMerge(d.b, d.a),
                                  child: Text('${personLabel(d.b)} 남기고 합치기'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
    );
  }

  Widget _personRow(Person p) {
    return Row(
      children: [
        Expanded(
          child: Text('${personLabel(p)}\n${_summary(p)}',
              style: const TextStyle(height: 1.4)),
        ),
        TextButton(
          onPressed: () => _openPerson(p.id),
          child: const Text('카드 열기'),
        ),
      ],
    );
  }
}
