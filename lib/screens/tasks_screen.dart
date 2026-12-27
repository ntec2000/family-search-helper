import 'package:flutter/material.dart';
import '../models/person.dart';
import '../services/db_service.dart';
import '../services/person_tasks.dart';
import '../theme/traditional_theme.dart';
import 'person_card_screen.dart';

/// v3.3 — 할 일 목록·중복 후보 화면.
/// 확인 필요·정보 부족 인물을 모아 보여 주고, 같은 인물일 수 있는 쌍을
/// 근거와 함께 제시한다. 자동으로 병합하거나 지우지 않는다.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Person> _persons = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await DbService.instance.listPersons();
    if (mounted) {
      setState(() {
        _persons = list;
        _loading = false;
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
                  '원본과 대조하세요. 중복 후보는 자동으로 합치지 않습니다.',
                  style: TextStyle(color: HanjiColors.mukSoft, height: 1.5),
                ),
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
                              '같은 인물인지 원본으로 확인한 뒤, 한쪽 카드에 '
                              '정보를 옮기고 다른 쪽을 지우세요. 자동 병합은 하지 않습니다.',
                              style: TextStyle(
                                  color: HanjiColors.mukSoft, fontSize: 12),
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
