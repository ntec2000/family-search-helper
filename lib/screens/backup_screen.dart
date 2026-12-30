import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../services/backup_db.dart';
import '../services/backup_file.dart';
import '../services/db_service.dart';
import '../theme/traditional_theme.dart';

/// 전체 백업·복원과 마지막 삭제·복원 되돌리기.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  int _count = 0;
  UndoInfo? _undo;
  bool _busy = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final count = await DbService.instance.count();
    final undo = await DbService.instance.undoInfo();
    if (mounted) {
      setState(() {
        _count = count;
        _undo = undo;
      });
    }
  }

  Future<void> _run(Future<String?> Function() action, String failure) async {
    setState(() {
      _busy = true;
      _status = '';
    });
    String? message;
    try {
      message = await action();
    } on FormatException catch (error) {
      message = error.message;
    } catch (_) {
      message = failure;
    }
    await _load();
    if (mounted) {
      setState(() {
        _busy = false;
        _status = message ?? '';
      });
    }
  }

  Future<void> _backup({required bool share}) => _run(() async {
        final db = DbService.instance;
        final people = await db.listPersons(creationOrder: true);
        final backup = await BackupFile.create(people, await db.backupConfig());
        final name = BackupFile.fileName(DateTime.now());
        if (share || kIsWeb) {
          final result = await Share.shareXFiles([
            XFile.fromData(backup.bytes, mimeType: 'application/zip', name: name),
          ], fileNameOverrides: [name]);
          if (result.status == ShareResultStatus.dismissed) {
            return '백업을 취소했습니다.';
          }
        } else {
          final path = await FilePicker.platform
              .saveFile(fileName: name, bytes: backup.bytes);
          if (path == null) return '백업을 취소했습니다.';
        }
        return '인물 ${people.length}명과 원본 파일 ${backup.files}개를 백업 파일로 내보냈습니다.'
            '${backup.missing > 0 ? '\n원본 파일 ${backup.missing}개는 기기에 없어 넣지 못했습니다.' : ''}';
      }, '백업 파일을 만들지 못했습니다. 저장 공간을 확인하고 다시 시도하세요.');

  Future<void> _restore() => _run(() async {
        final picked = await FilePicker.platform.pickFiles(withData: true);
        final Uint8List? bytes = picked?.files.single.bytes;
        if (bytes == null) return null;
        final backup = BackupFile.read(bytes);
        if (!mounted) return null;
        final replace = await _askMode(backup);
        if (replace == null) return '복원을 취소했습니다.';
        final db = DbService.instance;
        final existing = replace
            ? <String>{}
            : {for (final p in await db.listPersons()) p.id};
        final people = await backup.materialize(skipIds: existing);
        final saved =
            await db.applyRestore(people, backup.config, replace: replace);
        final kept = backup.personCount - saved;
        return '인물 $saved명을 복원했습니다.'
            '${kept > 0 ? '\n이미 앱에 있는 $kept명은 지금 기록을 그대로 두었습니다.' : ''}';
      }, '복원하지 못했습니다. 앱의 기록은 바뀌지 않았습니다.');

  /// true: 바꾸기, false: 더하기, null: 취소
  Future<bool?> _askMode(BackupContents backup) => showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('백업에서 복원'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text([
                  if (backup.createdAt != null) '백업한 때: ${_time(backup.createdAt!)}',
                  '백업 속 인물: ${backup.personCount}명 · 원본 파일: ${backup.fileCount}개',
                  if (backup.missingFiles > 0)
                    '백업할 때 없던 원본 파일: ${backup.missingFiles}개',
                  '지금 앱의 인물: $_count명',
                ].join('\n')),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('지금 기록에 더하기'),
                ),
                const Text('앱에 없는 인물만 추가합니다. 이미 있는 인물은 그대로 둡니다.'),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('백업 내용으로 바꾸기'),
                ),
                const Text('지금 기록을 모두 백업 내용으로 바꿉니다. 바꾼 뒤 되돌릴 수 있습니다.'),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소')),
          ],
        ),
      );

  Future<void> _undoLast() => _run(() async {
        await DbService.instance.undoLast();
        return '되돌렸습니다. 지금 인물은 ${await DbService.instance.count()}명입니다.';
      }, '되돌리지 못했습니다. 앱의 기록은 바뀌지 않았습니다.');

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('되돌리기 자료를 지울까요?'),
        content: const Text('기기에 보관한 직전 기록을 완전히 지웁니다. 그 뒤에는 되돌릴 수 없습니다.\n'
            '지금 앱에 보이는 기록은 지우지 않습니다.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('완전히 지우기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await DbService.instance.discardUndo();
      return '되돌리기 자료를 지웠습니다.';
    }, '지우지 못했습니다. 다시 시도하세요.');
  }

  static String _time(DateTime at) =>
      DateFormat('yyyy-MM-dd HH:mm').format(at.toLocal());

  @override
  Widget build(BuildContext context) {
    final undo = _undo;
    return Scaffold(
      appBar: AppBar(title: const Text('백업·복원')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_status.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(_status,
                      style: const TextStyle(
                          color: HanjiColors.ju, fontWeight: FontWeight.w600)),
                ),
              ),
            _section('백업 만들기', '인물 $_count명의 기록과 원본 족보 사진·PDF를 파일 하나에 담습니다. '
                '가족 정보가 들어 있으니 안전한 곳에 보관하세요.', [
              FilledButton.icon(
                onPressed: _busy || _count == 0
                    ? null
                    : () => _backup(share: false),
                icon: const Icon(Icons.save_alt),
                label: const Text('백업 파일 저장'),
              ),
              if (!kIsWeb)
                OutlinedButton.icon(
                  onPressed: _busy || _count == 0
                      ? null
                      : () => _backup(share: true),
                  icon: const Icon(Icons.share),
                  label: const Text('다른 앱으로 보내기'),
                ),
            ]),
            _section('백업에서 복원', '이 앱에서 만든 백업 파일(.zip)을 고릅니다. '
                '지금 기록에 더할지, 바꿀지는 다음 화면에서 정합니다.', [
              OutlinedButton.icon(
                onPressed: _busy ? null : _restore,
                icon: const Icon(Icons.restore),
                label: const Text('백업 파일 고르기'),
              ),
            ]),
            if (undo != null)
              _section(
                  undo.kind == UndoInfo.clear ? '지운 기록 되돌리기' : '직전 상태로 되돌리기',
                  '${_time(undo.at)} ${undo.kind == UndoInfo.clear ? '삭제' : '복원'} 직전의 '
                  '인물 ${undo.count}명을 기기에 보관하고 있습니다. '
                  '${undo.kind == UndoInfo.clear ? '그 뒤에 추가한 인물도 함께 남습니다.' : '지금 상태와 서로 바뀌며, 한 번 더 누르면 다시 돌아옵니다.'}',
                  [
                    FilledButton.icon(
                      onPressed: _busy ? null : _undoLast,
                      icon: const Icon(Icons.undo),
                      label: const Text('되돌리기'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _discard,
                      child: const Text('되돌리기 자료 완전히 지우기'),
                    ),
                  ]),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, String body, List<Widget> actions) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(body),
                for (final action in actions) ...[
                  const SizedBox(height: 10),
                  action,
                ],
              ],
            ),
          ),
        ),
      );
}
