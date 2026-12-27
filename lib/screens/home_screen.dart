import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../models/person.dart';
import '../services/db_service.dart';
import '../services/person_tasks.dart';
import '../theme/traditional_theme.dart';
import '../widgets/surname_input_dialog.dart';
import 'capture_screen.dart';
import 'person_card_screen.dart';
import 'lunar_converter_screen.dart';
import 'export_screen.dart';
import 'settings_screen.dart';
import 'family_tree_screen.dart';
import 'familysearch_login_screen.dart';
import 'hanja_tools_screen.dart';
import 'tasks_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // v2.6 — 네이티브 완전 종료용 채널 (MainActivity 와 일치)
  static const _appChannel =
      MethodChannel('com.peterchoi.familysearchhelper/app');
  List<Person> _persons = [];
  String _search = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final list = await DbService.instance.listPersons(search: _search);
    if (mounted) setState(() => _persons = list);
  }

  /// #11 — 검색 버튼/엔터로만 검색 실행
  void _runSearch() {
    _search = _searchCtrl.text.trim();
    _reload();
  }

  /// v2.6 — 메인화면 새로고침: 등록된 인물 데이터를 모두 비우고,
  /// 열려 있는 모든 하위 화면을 닫아 "처음 입력받는" 초기 상태로 되돌린다.
  Future<void> _refresh() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('초기 화면으로 새로고침'),
        content: const Text(
            '등록된 인물 정보를 모두 삭제하고 처음 상태로 되돌립니다.\n계속하시겠습니까?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('모두 지우고 새로고침')),
        ],
      ),
    );
    if (ok != true) return;
    // 등록된 인물 전부 클리어
    await DbService.instance.clearAll();
    if (!mounted) return;
    // 다른 화면이 스택에 쌓여 있으면 모두 제거하여 홈으로 되돌린다.
    Navigator.of(context).popUntil((r) => r.isFirst);
    _searchCtrl.clear();
    _search = '';
    await _reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('모든 데이터를 비우고 초기 화면으로 새로고침했습니다')),
      );
    }
  }

  /// v2.2 — 인물 직접 추가. 빈 인물을 만들고 인물카드(동일 입력항목)로 이동.
  Future<void> _addPerson() async {
    final now = DateTime.now();
    final person = Person(
      id: 'manual_${now.millisecondsSinceEpoch}',
      createdAt: now,
      updatedAt: now,
    );
    await DbService.instance.upsertPerson(person);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => PersonCardScreen(personId: person.id)),
    );
    _reload();
  }

  /// v2.7 — [족보작성] 진입 흐름.
  /// 1) 성씨(한글) 입력 → [입력] → 한자 후보 선택(선택 화면)
  /// 2) 완료하면 한글 성 + 한자 성을 기본 성씨로 삼아
  /// 3) 이미지 입력 화면(촬영/갤러리)으로 이동 → 인식 → 이름 추출 규칙대로 나열
  Future<void> _startCompose() async {
    // (한자성, 한글성) — 건너뛰면 null
    final surname = await showSurnameInputDialog(context);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CaptureScreen(
          surnameHanja: surname?.$1,
          surnameHangul: surname?.$2,
        ),
      ),
    );
    _reload();
  }

  /// #2 — 앱 종료: 화면만 사라지는 것이 아니라 프로세스를 완전히 종료한다.
  Future<void> _confirmExit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('앱 종료'),
        content: const Text('가족역사기록 도우미를 종료하시겠습니까?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('종료')),
        ],
      ),
    );
    if (ok == true) {
      // 백그라운드 잔존 없이 프로세스/태스크 자체를 완전히 종료한다.
      try {
        await _appChannel.invokeMethod('exitApp');
      } catch (_) {
        // 네이티브 채널 실패 시 폴백
        await SystemChannels.platform.invokeMethod('SystemNavigator.pop');
      }
      exit(0);
    }
  }

  /// v2.5 — 앱 공유 기능. 앱 소개와 설치 안내를 공유 시트로 전달한다.
  Future<void> _shareApp() async {
    const msg =
        '가족역사기록 도우미 (Family Search Helper)\n'
        '족보(族譜)의 한자를 인식하여 가족역사 정보를 추출하고 FamilySearch에 입력하도록 돕는 앱입니다.\n'
        '개발: Peter S. Choi · 문의: ntec21c@gmail.com\n'
        '배포처(APK): https://github.com/ntec2000/family-search-helper/releases';
    await Share.share(msg, subject: '가족역사기록 도우미 (Family Search Helper)');
  }

  void _openMenu(String route) {
    Widget? page;
    switch (route) {
      case 'tree': page = const FamilyTreeScreen(); break;
      case 'tasks': page = const TasksScreen(); break;
      case 'lunar': page = const LunarConverterScreen(); break;
      case 'hanja': page = const HanjaToolsScreen(); break;
      case 'export': page = const ExportScreen(); break;
      case 'familysearch': page = const FamilySearchLoginScreen(); break;
      case 'settings': page = const SettingsScreen(); break;
      case 'share': _shareApp(); return;
      case 'exit': _confirmExit(); return;
    }
    if (page != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => page!))
          .then((_) => _reload());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('가족역사기록 도우미'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: '인물 추가',
            onPressed: _addPerson,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '새로고침',
            onPressed: _refresh,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: _openMenu,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'tasks', child: Row(children: [Icon(Icons.checklist, color: HanjiColors.ju), SizedBox(width: 12), Text('할 일·중복 후보')])),
              PopupMenuItem(value: 'tree', child: Row(children: [Icon(Icons.account_tree, color: HanjiColors.muk), SizedBox(width: 12), Text('가계도')])),
              PopupMenuItem(value: 'hanja', child: Row(children: [Icon(Icons.translate, color: HanjiColors.muk), SizedBox(width: 12), Text('한자 도구')])),
              PopupMenuItem(value: 'lunar', child: Row(children: [Icon(Icons.calendar_month, color: HanjiColors.muk), SizedBox(width: 12), Text('만세력')])),
              PopupMenuItem(value: 'export', child: Row(children: [Icon(Icons.ios_share, color: HanjiColors.muk), SizedBox(width: 12), Text('내보내기')])),
              PopupMenuItem(value: 'share', child: Row(children: [Icon(Icons.share, color: HanjiColors.muk), SizedBox(width: 12), Text('앱 공유')])),
              PopupMenuDivider(),
              PopupMenuItem(value: 'familysearch', child: Row(children: [Icon(Icons.church_outlined, color: HanjiColors.ju), SizedBox(width: 12), Text('FamilySearch 연동')])),
              PopupMenuItem(value: 'settings', child: Row(children: [Icon(Icons.settings_outlined, color: HanjiColors.muk), SizedBox(width: 12), Text('설정')])),
              PopupMenuDivider(),
              PopupMenuItem(value: 'exit', child: Row(children: [Icon(Icons.exit_to_app, color: HanjiColors.ju), SizedBox(width: 12), Text('앱 종료')])),
            ],
          ),
        ],
      ),
      body: SafeArea(child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '이름(한글/한자)으로 검색',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: '검색',
                  onPressed: _runSearch,
                ),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => _runSearch(),
            ),
          ),
          _Banner(count: _persons.length, taskCount: _search.isEmpty ? buildPersonTasks(_persons).length : null),
          Expanded(
            child: _persons.isEmpty
                ? const _EmptyState()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    itemCount: _persons.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _PersonTile(
                      person: _persons[i],
                      onTap: () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    PersonCardScreen(personId: _persons[i].id)));
                        _reload();
                      },
                    ),
                  ),
          ),
        ],
      )),
      // v2.7 — 이미지 입력 전에는 [갤러리/촬영]을 노출하지 않고,
      //        [족보작성] 하나만 보여준다. 누르면 성씨 입력 → 한자 선택 →
      //        이미지 입력 화면으로 진행한다.
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'compose',
        onPressed: _startCompose,
        icon: const Icon(Icons.menu_book),
        label: const Text('족보작성'),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final int count;
  final int? taskCount;
  const _Banner({required this.count, this.taskCount});
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: HanjiColors.hanjiLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: HanjiColors.hanjiDark, width: 1),
      ),
      child: Row(children: [
        const Icon(Icons.family_restroom, color: HanjiColors.ju, size: 20),
        const SizedBox(width: 8),
        Text(
            taskCount == null
                ? '등록된 인물 $count명'
                : '등록된 인물 $count명 · 할 일 $taskCount건',
            style: const TextStyle(color: HanjiColors.muk, fontSize: 14)),
        const Spacer(),
        const Text('族譜 → FamilySearch',
            style: TextStyle(color: HanjiColors.mukSoft, fontSize: 12, letterSpacing: 1)),
      ]),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.menu_book_outlined, size: 80, color: HanjiColors.mukSoft),
            SizedBox(height: 16),
            Text('族譜', style: TextStyle(fontSize: 36, color: HanjiColors.muk, letterSpacing: 8)),
            SizedBox(height: 8),
            Text('아래 [족보작성] 버튼을 눌러 성씨를 입력한 뒤\n족보 사진을 촬영하거나 갤러리에서 선택하여\n한자 인식을 시작하세요',
                textAlign: TextAlign.center,
                style: TextStyle(color: HanjiColors.mukSoft, height: 1.6)),
          ],
        ),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  final Person person;
  final VoidCallback onTap;
  const _PersonTile({required this.person, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor:
              person.gender == 'M' ? HanjiColors.muk : HanjiColors.ju,
          foregroundColor: HanjiColors.hanji,
          child: Text(person.nameHanja.isNotEmpty ? person.nameHanja[0] : '?',
              style: const TextStyle(fontSize: 18)),
        ),
        title: Row(children: [
          Text(person.nameHangul,
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Text(person.nameHanja,
              style: const TextStyle(color: HanjiColors.mukSoft)),
        ]),
        subtitle: Text(
          [
            if (person.birthDateLunar != null) '生 ${person.birthDateLunar}',
            if (person.deathDateLunar != null) '卒 ${person.deathDateLunar}',
          ].join('  ·  '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right, color: HanjiColors.mukSoft),
      ),
    );
  }
}
