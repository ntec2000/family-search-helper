import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/person.dart';
import 'image_store.dart';

typedef ReadBytes = Future<Uint8List> Function(String path);
typedef StoreBytes = Future<String> Function(Uint8List bytes, String extension);

/// 백업 파일을 읽은 결과. 사진은 아직 기기에 저장하지 않은 상태다.
class BackupContents {
  BackupContents._(
      this._rows, this.config, this._files, this.createdAt, this.missingFiles);
  final List<Map<String, dynamic>> _rows;
  final Map<String, String> config;
  final Map<String, Uint8List> _files;
  final DateTime? createdAt;

  /// 백업할 때 이미 읽을 수 없던 원본 파일 수.
  final int missingFiles;

  int get personCount => _rows.length;
  int get fileCount => _files.length;

  /// 원본 사진·PDF를 저장하고 새 위치를 넣은 인물 목록을 돌려준다.
  /// [skipIds]의 인물과 그 사진은 건너뛴다.
  Future<List<Person>> materialize(
      {Set<String> skipIds = const {}, StoreBytes? store}) async {
    final save = store ??
        (bytes, extension) =>
            storeImageBytes(bytes, temporary: false, extension: extension);
    final saved = <String, String>{};
    final persons = <Person>[];
    for (final source in _rows) {
      if (skipIds.contains(source['id'])) continue;
      final row = Map<String, dynamic>.of(source);
      for (final column in BackupFile._fileColumns) {
        final name = row[column] as String?;
        final bytes = _files[name];
        row[column] = name == null || bytes == null
            ? null
            : saved[name] ??= await save(bytes, name.split('.').last);
      }
      persons.add(Person.fromMap(row));
    }
    return persons;
  }
}

/// 전체 백업 파일(.zip): 인물 기록(data.json)과 원본 사진·PDF.
class BackupFile {
  BackupFile._();
  static const _format = 'family-search-helper-backup';
  static const _version = 1;
  static const _fileColumns = ['source_image_path', 'source_document_path'];

  static String fileName(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'jokbo-backup-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}.zip';
  }

  static String _extension(String path) {
    if (path.startsWith('data:')) {
      final type = path.substring(5, path.indexOf(RegExp('[;,]')));
      final sub = type.split('/').last;
      return sub == 'jpeg' ? 'jpg' : RegExp(r'^[a-z0-9]+$').hasMatch(sub) ? sub : 'bin';
    }
    return RegExp(r'\.([A-Za-z0-9]{1,5})$').firstMatch(path)?.group(1)!
            .toLowerCase() ?? 'jpg';
  }

  static Future<({Uint8List bytes, int files, int missing})> create(
      List<Person> persons, Map<String, String> config,
      {ReadBytes? read}) async {
    final readBytes = read ?? readImageBytes;
    final archive = Archive();
    final names = <String, String?>{};
    final rows = <Map<String, dynamic>>[];
    for (final person in persons) {
      final row = person.toMap();
      for (final column in _fileColumns) {
        final path = (row[column] as String?) ?? '';
        if (path.isEmpty) continue;
        if (!names.containsKey(path)) {
          try {
            final bytes = await readBytes(path);
            final name = 'files/${names.length + 1}.${_extension(path)}';
            archive.addFile(ArchiveFile.noCompress(name, bytes.length, bytes));
            names[path] = name;
          } catch (_) {
            names[path] = null; // 이미 지워진 원본. 개수를 화면에 알린다.
          }
        }
        row[column] = names[path];
      }
      rows.add(row);
    }
    final missing = names.values.where((n) => n == null).length;
    final json = utf8.encode(jsonEncode({
      'format': _format,
      'version': _version,
      'createdAt': DateTime.now().toIso8601String(),
      'missingFiles': missing,
      'persons': rows,
      'config': config,
    }));
    archive.addFile(ArchiveFile.bytes('data.json', json));
    return (
      bytes: Uint8List.fromList(ZipEncoder().encode(archive)),
      files: names.length - missing,
      missing: missing,
    );
  }

  /// 형식이 다르거나 손상된 파일이면 [FormatException]. 앱의 기록은 바꾸지 않는다.
  static BackupContents read(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      final data = archive.findFile('data.json');
      if (data == null) throw const FormatException('이 앱의 백업 파일이 아닙니다.');
      final map = jsonDecode(utf8.decode(data.content)) as Map<String, dynamic>;
      if (map['format'] != _format) {
        throw const FormatException('이 앱의 백업 파일이 아닙니다.');
      }
      if ((map['version'] as int) > _version) {
        throw const FormatException('더 새로운 앱에서 만든 백업입니다. 앱을 먼저 업데이트하세요.');
      }
      final rows = [
        for (final row in map['persons'] as List)
          Map<String, dynamic>.from(row as Map),
      ];
      final ids = <String>{};
      for (final row in rows) {
        final person = Person.fromMap(row); // 모든 항목을 미리 읽어 본다.
        if (person.id.trim().isEmpty || !ids.add(person.id)) {
          throw const FormatException('백업 파일에 빈 인물 ID나 중복 ID가 있습니다.');
        }
      }
      return BackupContents._(
        rows,
        Map<String, String>.from(map['config'] as Map? ?? const {}),
        {
          for (final file in archive.files)
            if (file.isFile && file.name.startsWith('files/'))
              file.name: file.content,
        },
        DateTime.tryParse(map['createdAt'] as String? ?? ''),
        map['missingFiles'] as int? ?? 0,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('백업 파일이 손상되었거나 형식이 다릅니다.');
    }
  }
}
