import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb, compute;
import '../models/source_evidence.dart';
import 'hanja_recognizer.dart';
import 'mixed_column.dart';
import 'image_store.dart';
import 'ocr_regions.dart';
import 'ocr_column_text.dart';
import 'jokbo_parser.dart';
import 'genealogy.dart';
import 'browser_ocr_stub.dart' if (dart.library.js_interop) 'browser_ocr.dart';
import 'vertical_reading_order.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// One re-read of a heading: marker plus name, and the engine that read it
/// ('line' or 'vertical').
typedef HeadingReading = ({String text, String engine});

/// Google ML Kit 기반 한자 OCR (온디바이스 · 무료)
class OcrService {
  static final TextRecognizer _recognizer =
      TextRecognizer(script: TextRecognitionScript.chinese);

  /// 이미지 경로에서 한자 텍스트 추출.
  /// 세로쓰기 족보의 경우, 블록 → 줄 → 단어 순으로 위→아래/우→좌 정렬.
  static Future<OcrResult> recognize(String imagePath, {
    bool singleColumn = false,
    bool fullPage = false,
    bool horizontalLine = false,
  }) async {
    if (kIsWeb) {
      return OcrResult(text: await recognizeInBrowser(imagePath, singleColumn: singleColumn), rawBlocks: []);
    }
    final input = InputImage.fromFilePath(imagePath);
    final result = await _recognizer.processImage(input);

    // 세로쓰기: 오른쪽 열부터, 같은 열에서는 위에서 아래로 읽는다.
    // 고정 30px 행 기준은 이미지 크기에 따라 순서를 뒤섞을 수 있다.
    final lines = [for (final block in result.blocks) ...block.lines];
    final order = horizontalLine
        ? (List<int>.generate(lines.length, (i) => i)
          ..sort((a, b) => lines[a].boundingBox.left
              .compareTo(lines[b].boundingBox.left)))
        : verticalReadingOrder(
            lines.map((line) => line.boundingBox).toList(),
            splitRows: fullPage,
          );
    final orderedBlocks = [for (final index in order) lines[index]];

    final buf = StringBuffer();
    for (final b in orderedBlocks) {
      buf.writeln(b.text);
    }

    return OcrResult(text: buf.toString(), rawBlocks: result.blocks);
  }

  /// A manually selected glyph is a review candidate, never a saved person.
  static Future<String> recognizeGlyph(String imagePath) async {
    if (kIsWeb) return recognizeGlyphInBrowser(imagePath);
    return (await recognize(imagePath, singleColumn: true)).text;
  }

  /// 원본과 전처리본을 모두 시도해 한자 정보가 더 많은 결과를 선택한다.
  /// shortcut: 검출량 비교는 정확도 측정이 아니므로 저장 전 원문 검토가 필요하다.
  static Future<OcrResult> recognizeBest(
    String processedPath, {
    String? originalPath,
    void Function(String)? onProgress,
  }) async {
    OcrResult? processed;
    try {
      processed = await recognize(processedPath, fullPage: true);
    } catch (_) {
      // 손상된 전처리본이어도 원본 인식은 계속 시도한다.
    }
    if (originalPath == null || originalPath == processedPath) {
      if (processed == null) throw StateError('OCR 입력을 읽을 수 없습니다');
      return processed;
    }

    OcrResult? original;
    try {
      original = await recognize(originalPath, fullPage: true);
    } catch (_) {
      // 원본 형식이 ML Kit에서 거부되면 전처리 결과를 사용한다.
    }
    final wholePage = processed == null ? original : original == null
        ? processed : retainWholePageAlternatives(processed, original);
    late final List<GenealogyOcrRow> regions;
    try {
      regions = await compute(genealogyOcrRows,
          await readImageBytes(originalPath));
    } catch (_) {
      return useSegmentedOrWhole(wholePage, [], []);
    }
    if (regions.length < 2) return useSegmentedOrWhole(wholePage, [], []);
    HanjaRecognizer.startPage();
    final recognizer = await HanjaRecognizer.load();
    final korean = recognizer == null ? null : await HanjaRecognizer.loadKorean();
    final texts = <String>[];
    final rawColumns = <String>[];
    final generationLabels = <String?>[];
    final headingAlternatives = <String>[];
    final evidence = <SourceEvidence?>[];
    // Retry views are small images; each retry reads up to four of them.
    var nameRetriesLeft = 24;
    final unreadRows = await readRowsInOrder(regions.length, (i) async {
      final row = regions[i];
      onProgress?.call('세대 구획 ${i + 1}/${regions.length} 한자 인식 중...');
      final cuts = await compute(genealogyOcrColumnCuts, row.body);
      final columns = cuts.images;
      var entries = <String>[];
      var sources = <SourceEvidence>[];
      // 표제 열마다 모델이 낸 글자와 밀린 후보. 이름만 늘어놓은 보기가 앞에 온다.
      final columnReadings = <int, List<List<List<String>>>>{};
      if (columns.isNotEmpty) {
        final layouts = await compute(genealogyOcrColumnLayouts, columns);
        final settledHeadings = <int>{};
        final smallReadings = <int, String>{};
        final columnTexts = await readColumnsOrNull(columns.length, (j) async {
          onProgress?.call('구획 ${i + 1}/${regions.length} · 세로 열 ${j + 1}/${columns.length} 인식 중...');
          var reading = await recognizer?.read(columns[j], vertical: true);
          if (reading != null && reading.glyphs.isEmpty) {
            // 한 글자만 있는 열은 눕히면 못 읽는 일이 있어 바로 세워 읽는다.
            final glyph = await compute(genealogyOcrSingleGlyph, columns[j]);
            if (glyph != null) reading = await recognizer!.read(glyph, vertical: false);
          }
          if (reading != null) (columnReadings[j] ??= []).add(reading.choices);
          // 이름 아래 작은 글이 두 줄이면 한 줄로 읽을 때 엉킨다. 이름과 줄을 떼어 읽는다.
          if (recognizer != null) {
            final views = await compute(genealogyOcrNoteViews, columns[j]);
            final parted = views == null ? null : await readNamedColumn(views,
                (view, vertical) => recognizer.read(view, vertical: vertical));
            if (parted != null) {
              (columnReadings[j] ??= []).insert(0, parted.choices);
              settledHeadings.add(j);
              if (parted.guess != parted.heading &&
                  !headingAlternatives.contains(parted.guess)) {
                headingAlternatives.add(parted.guess);
              }
              if (parted.doubtful.isNotEmpty) {
                rawColumns.add('[구획 ${i + 1} · 열 ${j + 1} 판독 확신 낮은 글자] ${parted.doubtful.join(' ')}');
              }
              return parted.text;
            }
          }
          // 바로 오른쪽 열이 이 열의 음을 작게 단 줄이면 자신 없는 글자를 음과 견준다.
          final printed = smallReadings[j - 1];
          if (reading != null && printed != null) {
            reading = reading.checkedBySounds(
                printed.replaceAll(RegExp(r'[^가-힣]'), ''));
          }
          if (korean != null && !layouts[j].heading &&
              (reading == null || !reading.reliable ||
                  await MixedColumn.hasMoreCells(columns[j], reading.text))) {
            var mixed = await MixedColumn.read(columns[j],
                await HanjaRecognizer.loadPlain() ?? recognizer!, korean);
            if (mixed != null && mixed.koreanCells == 0) {
              // 한글이 없는 열은 더 가르친 모델이 낫다.
              mixed = await MixedColumn.read(columns[j], recognizer!, korean) ?? mixed;
            }
            if (mixed != null) smallReadings[j] = mixed.text;
            final settled = reading?.reliable ?? false;
            // 웹의 Tesseract는 이런 열을 엉뚱한 한자로 채운다. ML Kit과는 견주어 보지
            // 못했으므로 Android에서는 확실한 열만 바꾼다.
            if (mixed != null && (mixed.reliable
                ? mixed.koreanCells > 0 || !settled
                : kIsWeb && !settled && mixed.usable)) {
              if (mixed.doubtful.isNotEmpty) {
                rawColumns.add('[구획 ${i + 1} · 열 ${j + 1} 판독 확신 낮은 글자] ${mixed.doubtful.join(' ')}');
              }
              // 이름 아래 작은 글이 두 줄로 나란할 때만 이름과 나눈다.
              return splitHeadingNote(mixed.cautious,
                  await compute(genealogyOcrNoteStart, columns[j]), beside: true);
            }
          }
          if (reading != null) {
            final heading = layouts[j].heading
                ? await readHeading(columns[j],
                    (view) async {
                      final strip = await recognizer!.read(view, vertical: false);
                      if (strip != null) {
                        (columnReadings[j] ??= []).insert(0, strip.choices);
                      }
                      return strip;
                    }) : null;
            var text = columnFromReading(reading, heading);
            if (text != null) {
              if (heading == null && layouts[j].heading) {
                text = await _separateNote(text, columns[j]);
              }
              if (heading != null) {
                settledHeadings.add(j);
                if (heading.guess != heading.text &&
                    !headingAlternatives.contains(heading.guess)) {
                  headingAlternatives.add(heading.guess);
                }
              }
              final doubtful = [...?heading?.doubtful,
                  if (reading.reliable) ...reading.doubtful];
              if (doubtful.isNotEmpty) {
                rawColumns.add('[구획 ${i + 1} · 열 ${j + 1} 판독 확신 낮은 글자] ${doubtful.join(' ')}');
              }
              return text;
            }
          }
          final text = (await recognize(await storeImageBytes(columns[j], extension: 'png'),
              singleColumn: true)).text;
          return layouts[j].heading ? await _separateNote(text, columns[j]) : text;
        });
        if (columnTexts != null && hasReadableText(columnTexts)) {
          rawColumns.add(columnTexts.join('\n'));
          // 한자 옆에 작게 단 한글 음은 원문 기록에는 남기고 본문에서만 뺀다.
          for (final MapEntry(key: j, value: small) in smallReadings.entries) {
            if (j + 1 < columnTexts.length &&
                (MixedColumn.isReadingOf(small, columnTexts[j + 1]) ||
                    MixedColumn.mostlyHangul(small, columnTexts[j + 1]) &&
                        await compute(genealogyOcrIsBeside,
                            (small: columns[j], body: columns[j + 1])))) {
              columnTexts[j] = '';
            }
          }
          final retryIndices = selectHeadingRetries(columnTexts, layouts,
              limit: rowRetryQuota(nameRetriesLeft, regions.length - i - 1),
              settled: settledHeadings);
          for (final j in retryIndices) {
            nameRetriesLeft--;
            try {
              final updated = await retryHeading(columnTexts[j], columns[j],
                  (image, line) async {
                    final path = await storeImageBytes(image, extension: 'png');
                    return line ? recognizeLine(path) : (await recognize(path,
                        singleColumn: true)).text;
                  },
                  web: kIsWeb,
                  onRaw: (text) => rawColumns.add('[구획 ${i + 1} · 열 ${j + 1} 인명 재판독] $text'),
                  onAlternative: (text) {
                    if (!headingAlternatives.contains(text)) headingAlternatives.add(text);
                  });
              if (updated != null) columnTexts[j] = updated;
            } catch (_) {
              // A retry failure does not discard the first pass.
            }
          }
          final assembled = assembleOcrEntryColumns(columnTexts,
              headings: layouts.map((layout) => layout.heading).toList(),
              startsLow: layouts.map((layout) => layout.startsLow).toList());
          entries = [for (final entry in assembled) entry.text];
          sources = [for (final entry in assembled) SourceEvidence(
            area: row.area.columns(
                entry.columns.map((j) => cuts.spans[j].$1).reduce(math.min),
                entry.columns.map((j) => cuts.spans[j].$2).reduce(math.max)),
            readings: [for (final j in entry.columns) ...?columnReadings[j]],
          )];
        }
      }
      if (JokboParser.parseRegions(entries).isEmpty) {
        final wholeRow = (await recognize(await storeImageBytes(row.body, extension: 'png'),
            singleColumn: wholePage == null)).text;
        // Keep readable column evidence when neither path finds a person.
        if (entries.isEmpty || JokboParser.parseRegions([wholeRow]).isNotEmpty) {
          entries = [wholeRow];
          sources = [SourceEvidence(area: row.area.columns(0, 1))];
        } else if (wholeRow.trim().isNotEmpty) {
          rawColumns.add(wholeRow);
        }
      }
      String? label;
      final margin = row.generationMargin;
      if (margin != null && hasReadableText(entries)) {
        try {
          // 세대 표시(二十四世)로 분명히 읽힌 때만 새 엔진의 판독을 쓴다.
          final reading = await recognizer?.read(margin, vertical: true);
          final marginText = reading != null && reading.reliable &&
                  JokboParser.readGenerationLabel(reading.text) != null
              ? reading.text
              : (await recognize(await storeImageBytes(margin, extension: 'png'),
                  singleColumn: true)).text.trim();
          if (marginText.isNotEmpty) {
            rawColumns.add('[구획 ${i + 1} 세대 여백] $marginText');
            label = marginText;
          }
        } catch (_) {
          // A failed margin must not discard the recognized people.
        }
      }
      texts.addAll(entries);
      evidence.addAll(sources);
      generationLabels.addAll(List<String?>.filled(entries.length, label));
    });
    return useSegmentedOrWhole(wholePage, texts, rawColumns,
        generationLabels: generationLabels,
        headingAlternatives: headingAlternatives, evidence: evidence)
      ..unreadRows = unreadRows;
  }

  /// A failed generation row must not discard completed rows or skip later rows.
  /// The caller retains each successful row and falls back to whole-page OCR
  /// only when no row contains readable text. Returns the numbers (from 1) of
  /// the rows that failed, so the reviewer can be told what is missing.
  static Future<List<int>> readRowsInOrder(
      int count, Future<void> Function(int) readRow) async {
    final failed = <int>[];
    for (var i = 0; i < count; i++) {
      try {
        await readRow(i);
      } catch (_) {
        // Continue in source order; never reuse another row's text or label.
        failed.add(i + 1);
      }
    }
    return failed;
  }

  static final _adoptedHeading = RegExp(r'^[系繼]子');
  static final _barePersonMarker = RegExp(r'^[子女男]$');
  static const _flatGlyphs = '一二三工上下士土王丁干小';
  static final _shortPersonName = RegExp(r'^[子女男][一-鿿]{1,3}$');
  static final _detailMarker = RegExp(r'[子女男字號墓配生卒父祖系繼坐向忌]');

  /// Reserve attempts for later rows; a single row may use at most six.
  static int rowRetryQuota(int remainingBudget, int laterRows) {
    if (remainingBudget <= 0) return 0;
    final reserve = laterRows.clamp(0, remainingBudget - 1);
    return (remainingBudget - reserve).clamp(1, 6);
  }

  /// Lower values identify missing or structurally suspicious headings.
  /// This only schedules recognition; it never changes the source reading.
  static int? headingRetryPriority(String raw,
      {required bool heading, required bool startsLow}) {
    if (startsLow || raw.trim().isEmpty) return null;
    var normalized = joinFragmentedHeadingLines(raw)
        .replaceFirst(RegExp(r'^[\s|｜·,，:：;；~～_＿=＝『』「」]+'), '');
    normalized = normalized.replaceFirstMapped(
        RegExp(r'^([子女男])\s*([一二三四五六七八九十]+)\s+([一-鿿]{1,3})(?=\s|$)'),
        (match) => _detailMarker.hasMatch(match[3]!)
            ? match[0]! : '${match[1]}${match[2]}${match[3]}');
    final match = RegExp(r'^([子女男])\s*([一-鿿]{0,4})')
        .firstMatch(normalized);
    if (match == null) {
      if (RegExp(r'[卷巻譜谱派]|之[終终]').hasMatch(normalized) ||
          RegExp(r'^[0-9一二三四五六七八九十百+＋\s]+[世代]?$')
              .hasMatch(normalized)) {
        return null;
      }
      return heading ? 2 : null;
    }
    final name = match.group(2)!
        .replaceFirst(RegExp(r'^[一二三四五六七八九十]+'), '');
    if (_detailMarker.hasMatch(name)) return null;
    if (name.isEmpty) return 0;
    final female = match.group(1) == '女';
    if (female && (name.length == 1 ||
        !Genealogy.surnamesHanja.contains(name.substring(0, 1)))) {
      return 1;
    }
    if (!female && name.length >= 3) return 1;
    if (female && name.length >= 3) return 3;
    if (heading && name.length == 1) return 4;
    // A well-formed heading can still hold a misread glyph; re-read it last,
    // when budget remains. Two agreeing re-reads are needed to change it.
    if (heading) return 5;
    return null;
  }

  static bool shouldRetryHeading(String raw,
      {required bool heading, required bool startsLow}) =>
      headingRetryPriority(raw, heading: heading, startsLow: startsLow) != null;

  /// Stable priority order within a row, retaining source order for ties.
  static List<int> selectHeadingRetries(List<String> columns,
      List<GenealogyColumnLayout> layouts,
      {required int limit, Set<int> settled = const {}}) {
    if (columns.length != layouts.length) {
      throw ArgumentError('열과 표제 경계 수가 다릅니다.');
    }
    if (limit <= 0) return [];
    final candidates = <({int index, int priority})>[];
    for (var i = 0; i < columns.length; i++) {
      if (settled.contains(i)) continue;
      final priority = headingRetryPriority(columns[i],
          heading: layouts[i].heading, startsLow: layouts[i].startsLow);
      if (priority != null) candidates.add((index: i, priority: priority));
    }
    candidates.sort((a, b) {
      final priority = a.priority.compareTo(b.priority);
      return priority != 0 ? priority : a.index.compareTo(b.index);
    });
    return candidates.take(limit).map((candidate) => candidate.index).toList();
  }

  /// Heading retries supply names only; never import nearby life events.
  /// 표제 열의 큰 글자를 한 줄로 늘어놓은 보기로 이름을 읽는다. 글자 수가 보기의
  /// 글자 칸 수와 같을 때만 쓴다.
  static Future<({String text, String guess, List<String> doubtful})?> readHeading(
      Uint8List column, Future<HanjaReading?> Function(Uint8List view) read) async {
    final marked = genealogyOcrHeadingStrip(column);
    final tail = marked == null ? genealogyOcrNameStripTail(column) : null;
    final names = marked == null ? genealogyOcrNameStrip(column) : null;
    final view = marked?.image ?? names;
    if (view == null) return null;
    final first = await read(view);
    if (first == null) return null;
    // 큰 글자 수를 아는데 한 글자만 읽지 못했으면 그 자리를 □로 남긴다.
    final cells = marked != null ? marked.markers + marked.names : tail?.glyphs;
    final reading = cells == null ? first : first.withMissingCell(cells);
    final glyphs = reading.glyphs;
    // 형식을 확인하는 동안만 □ 자리에 한자 한 글자를 넣어 둔다.
    final whole = reading.text.replaceAll('□', '某');
    final markers = marked?.markers ?? 1;
    final text = marked != null
        ? structuredHeadingCandidate(whole, marked.markers, marked.names)
        : tail != null && glyphs.length != tail.glyphs
            ? null : reviewHeadingCandidate(whole);
    // 표시는 子·女·婿 한 글자이거나 系子 두 글자다.
    final lead = text == null ? 0 : _adoptedHeading.hasMatch(text) ? 2 : 1;
    if (text == null || text.length != glyphs.length - markers + lead ||
        glyphs.take(markers).any((glyph) => glyph.score < .8)) {
      return null;
    }
    // 확실하지 않은 글자 하나는 짐작한 글자 대신 □로 남겨 사람이 채우게 한다.
    final name = glyphs.sublist(markers);
    if (name.where((glyph) => glyph.score < .8).length > 1) return null;
    return (
      text: text.substring(0, lead) + [for (final glyph in name)
          glyph.score < .8 ? '□' : glyph.text].join(),
      guess: text.substring(0, lead) + name.map((glyph) => glyph.text).join(),
      doubtful: [for (final glyph in name) if (glyph.score < .9 && glyph.text != '□') glyph.text],
    );
  }

  /// 이름과 그 아래 작은 글을 따로 읽어 `子希仁 見上十三`처럼 잇는다. 작은 글은 오른쪽
  /// 줄부터 읽는다. 표시와 글자 수가 맞지 않거나, 작은 글이 한글 독음이라 한자로
  /// 읽히지 않으면 null이며 그때는 열 전체를 읽는 길을 쓴다.
  static Future<({String text, String heading, String guess, List<String> doubtful,
      List<List<String>> choices})?> readNamedColumn(GenealogyNoteViews views,
      Future<HanjaReading?> Function(Uint8List view, bool vertical) read) async {
    final marker = <HanjaGlyph>[];
    for (final view in views.marker) {
      final glyphs = (await read(view, false))?.glyphs;
      if (glyphs == null || glyphs.length != 1) return null;
      marker.add(glyphs.single);
    }
    final upright = views.glyphs > 1;
    final head = await read(views.head, upright);
    if (head == null || head.glyphs.length != views.glyphs) return null;
    final name = [...head.glyphs];
    if (marker.isEmpty) marker.add(name.removeAt(0));
    final lead = marker.map((glyph) => glyph.text).join();
    if (name.isEmpty || !RegExp(r'^(?:[系繼]子|[子女男婿壻])$').hasMatch(lead) ||
        marker.any((glyph) => glyph.score < .8) ||
        name.any((glyph) => !RegExp(r'^[一-鿿]$').hasMatch(glyph.text)) ||
        name.where((glyph) => glyph.score < .8).length > 1) {
      return null;
    }
    final notes = <HanjaGlyph>[];
    var sure = false;
    for (final view in views.notes) {
      final reading = await read(view, true);
      final glyphs = reading?.glyphs ?? const <HanjaGlyph>[];
      if (glyphs.isEmpty) {
        // 읽지 못한 줄이 있었다는 표시를 남긴다.
        notes.add((text: '□', score: 0));
        continue;
      }
      if (glyphs.where((glyph) => glyph.score >= .8).length > 1 &&
          RegExp(r'^[一-鿿]+$').hasMatch(reading!.text)) {
        sure = true;
      }
      notes.addAll(glyphs);
    }
    if (!sure) return null;
    String cautious(List<HanjaGlyph> glyphs) =>
        [for (final glyph in glyphs) glyph.score < .8 ? '□' : glyph.text].join();
    final heading = lead + cautious(name);
    return (
      text: '$heading ${cautious(notes)}',
      heading: heading,
      guess: lead + name.map((glyph) => glyph.text).join(),
      doubtful: [for (final glyph in [...name, ...notes])
        if (glyph.score < .9 && glyph.text != '□') glyph.text],
      choices: head.choices,
    );
  }

  /// 새 엔진의 열 판독과 표제 판독을 합친다. 둘 다 확실하지 않으면 null이며
  /// 기존 엔진으로 읽는다.
  static String? columnFromReading(HanjaReading reading,
      ({String text, String guess, List<String> doubtful})? heading) {
    if (heading == null) return reading.reliable ? reading.text : null;
    // 이름 옆의 작은 한글 독음이나 권·쪽 표시는 낮은 확률의 글자로 읽힌다.
    final sure = [for (final glyph in reading.glyphs)
      if (glyph.score >= .8) glyph.text].join();
    final after = sure.replaceFirst(RegExp(r'^(?:子[系繼]|[系繼]子|[子女男婿壻])?[一二三四五六七八九十]*'), '');
    if (!_detailMarker.hasMatch(after)) return heading.text;
    // 이름과 기록이 한 열에 이어진 경우에는 열 전체가 확실할 때만 쓴다.
    return reading.reliable && reading.text.startsWith(heading.text)
        ? '${heading.text} ${reading.text.substring(heading.text.length)}' : null;
  }

  /// 이름 아래에 작게 적은 자·호나 쪽 표시(見上十三)가 이름 끝에 붙어 읽힌다. 큰 글자
  /// 수 [length]를 알 때 그 뒤를 띄어 이름과 나눈다. 글자를 지우거나 바꾸지 않는다.
  /// [beside]는 두 줄로 나란한 작은 글이 확인되어 [length]가 확실하다는 뜻이다.
  static String splitHeadingNote(String text, int? length, {bool beside = false}) {
    if (length == null || length < 2) return text;
    final head = RegExp(r'^\s*(?:子[系繼]|[系繼]子|[子女男婿壻])[一-鿿□]+').firstMatch(text)?[0];
    final name = head?.trimLeft();
    if (head == null || name == null || name.length <= length ||
        // 一·三 같은 납작한 글자는 큰 글자로 세지 못했을 수 있다.
        (!beside && _flatGlyphs.contains(name[length])) ||
        _detailMarker.hasMatch(name.substring(RegExp(r'^[系繼]子|^子[系繼]').hasMatch(name) ? 2 : 1, length))) {
      return text;
    }
    return '${name.substring(0, length)} ${name.substring(length)}${text.substring(head.length)}';
  }

  static Future<String> _separateNote(String text, Uint8List column) async {
    final beside = await compute(genealogyOcrNoteStart, column);
    return splitHeadingNote(text, beside ?? await compute(genealogyOcrHeadingLength, column),
        beside: beside != null);
  }

  static String? reviewHeadingCandidate(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), '');
    // 婿 뒤에는 성까지 갖춘 사위 이름이 온다.
    if (!RegExp(r'^(?:[子女男][一-鿿]{1,4}|[婿壻][一-鿿]{2,4})$').hasMatch(compact) ||
        _detailMarker.hasMatch(compact.substring(1))) {
      return null;
    }
    return compact;
  }

  /// The retry view keeps only large glyphs, so a small 子/女/男 marker beside
  /// a large name can drop out. Borrow the marker only from the first pass of
  /// the same column; never invent one.
  static String? retryHeadingCandidate(String first, String retry) {
    final direct = reviewHeadingCandidate(retry);
    if (direct != null) return direct;
    final compact = retry.replaceAll(RegExp(r'\s+'), '');
    final marker = RegExp(r'^\s*([子女男])').firstMatch(first)?.group(1);
    if (marker == null || !RegExp(r'^[一-鿿]{1,4}$').hasMatch(compact)) return null;
    return reviewHeadingCandidate('$marker$compact');
  }

  /// One line of text read with a horizontal model: Tesseract chi_tra on the
  /// web, ML Kit on Android.
  static Future<String> recognizeLine(String imagePath) async {
    if (kIsWeb) return recognizeLineInBrowser(imagePath);
    return (await recognize(imagePath, horizontalLine: true)).text;
  }

  /// Re-reads one heading column from several views and returns the column
  /// text to use, or null to keep the first pass.
  ///
  /// On the web each view is read by two different models: the vertical
  /// chi_tra_vert on a column layout and the horizontal chi_tra on a line
  /// layout. The same model can repeat the same mistake on the same glyphs,
  /// so a reading is used only when the two models (or one model and the
  /// first pass) read it identically, see [chooseHeadingReading]. On Android
  /// ML Kit reads the line layouts. Every reading is reported through [onRaw],
  /// and every valid one through [onAlternative] for the reviewer.
  static Future<String?> retryHeading(String first, Uint8List column,
      Future<String> Function(Uint8List image, bool line) read,
      {required bool web,
      void Function(String)? onRaw,
      void Function(String)? onAlternative}) async {
    final readings = <HeadingReading>[];
    Future<String> take(Uint8List image, bool line) async {
      final text = await read(image, line);
      if (text.trim().isNotEmpty) onRaw?.call(text.trim());
      return text;
    }
    void add(String? text, String engine) {
      if (text == null) return;
      readings.add((text: text, engine: engine));
      onAlternative?.call(text);
    }
    // Line layouts: ML Kit on Android, chi_tra on the web.
    const line = 'line';
    const vertical = 'vertical';
    // The name the first pass read at the column top, with or without its
    // marker; a vertical-model read of the raw column.
    final firstReading = RegExp(r'^[\s|｜·,，:：;；~～_＿=＝『』「」]*[子女男]?\s*([一-鿿]{1,4})')
        .firstMatch(first)?.group(1);
    bool settled() => chooseHeadingReading(readings,
            first: firstReading, crossEngine: web) != null;

    String? finish() {
      final chosen = chooseHeadingReading(readings,
          first: firstReading, crossEngine: web);
      if (chosen == null) return null;
      return recoverBareName(first, chosen) ??
          applyStructuredHeading(first, chosen) ??
          replaceAgreedName(first, chosen) ??
          dropReadingSuffix(first, chosen);
    }

    final strip = await compute(genealogyOcrHeadingStrip, column);
    if (strip != null) {
      final columnView = web ? await compute(genealogyOcrHeadingColumn, column) : null;
      add(structuredHeadingCandidate(await take(strip.image, true),
          strip.markers, strip.names), line);
      if (columnView != null) {
        add(structuredHeadingCandidate(await take(columnView.image, false),
            columnView.markers, columnView.names), vertical);
      }
      // The name glyphs alone, without the marker row.
      final marker = readings.isEmpty ? null : readings.first.text[0];
      if (!settled() && marker != null && strip.namesImage != null) {
        add(structuredHeadingCandidate(
            '$marker${await take(strip.namesImage!, true)}', 1, strip.names), line);
        if (!settled() && columnView?.namesImage != null) {
          add(structuredHeadingCandidate(
              '$marker${await take(columnView!.namesImage!, false)}', 1,
              columnView.names), vertical);
        }
      }
      return finish();
    }

    final nameStrip = await compute(genealogyOcrNameStrip, column);
    if (nameStrip == null) {
      // No clean large-glyph view: one vertical read of the column top.
      final crop = await compute<Uint8List, Uint8List>(genealogyOcrNameCrop, column);
      final retry = await take(crop, false);
      final review = retryHeadingCandidate(first, retry);
      if (review != null) onAlternative?.call(review);
      return recoverBareName(first, review ?? retry) ??
          (review == null ? null : dropReadingSuffix(first, review));
    }
    final lineText = await take(nameStrip, true);
    final lineReading = retryHeadingCandidate(first, lineText);
    add(lineReading, line);
    if (web && lineReading != null) {
      // A second line view of the name glyphs without the large marker, used
      // only when the first line reading has one character per glyph.
      final tail = await compute(genealogyOcrNameStripTail, column);
      if (tail != null &&
          lineText.replaceAll(RegExp(r'[^一-鿿]'), '').length == tail.glyphs) {
        add(structuredHeadingCandidate(
            '${lineReading[0]}${await take(tail.image, true)}', 1,
            tail.glyphs - 1), line);
      }
    }
    if (web) {
      final nameColumn = await compute(genealogyOcrNameColumn, column);
      if (nameColumn != null) {
        add(retryHeadingCandidate(first, await take(nameColumn, false)), vertical);
      }
    }
    final chosen = finish();
    if (chosen != null) return chosen;
    // One reading may still restore a bare marker or drop a 1-2 character
    // reading suffix: both checks compare it with the first pass itself.
    for (final reading in readings) {
      final single = recoverBareName(first, reading.text) ??
          dropReadingSuffix(first, reading.text);
      if (single != null) return single;
    }
    return null;
  }

  /// The reading that independent reads agree on, or null.
  ///
  /// With [crossEngine] (web), a reading counts only when it was read
  /// identically by both engines, or its name equals [first], the name the
  /// first pass read (itself a vertical-model read of the raw column), and
  /// the line model read it. Without it (Android,
  /// one engine), two views must agree exactly, or, when there are just two,
  /// on at least half the name glyphs. Ties keep the earlier reading.
  static String? chooseHeadingReading(List<HeadingReading> readings,
      {String? first, bool crossEngine = false}) {
    if (crossEngine) {
      for (final reading in readings) {
        final engines = {
          for (final other in readings)
            if (other.text == reading.text) other.engine,
        };
        if (engines.length >= 2 ||
            (first != null && first == reading.text.substring(1) &&
                reading.engine == 'line')) {
          return reading.text;
        }
      }
      // Second rule: the line model read the same name in two different
      // views (marker row kept and names alone), and a vertical-model read
      // agrees on at least half of its glyphs. On the sample pages the line
      // model read name glyphs that the vertical model misread (炳 as 對/媚)
      // and the reverse did not hold for repeated line readings; a repeated
      // line reading with no vertical support (丙曬 as 摧曬) is still refused.
      for (final reading in readings) {
        if (reading.engine != 'line') continue;
        final repeats = readings.where((other) =>
            other.engine == 'line' && other.text == reading.text).length;
        if (repeats < 2) continue;
        final supported = readings.any((other) => other.engine == 'vertical' &&
            other.text[0] == reading.text[0] &&
            namesAgree(reading.text, other.text.substring(1)));
        if (supported) return reading.text;
      }
      return null;
    }
    final texts = [for (final reading in readings) reading.text];
    String? best;
    var bestExact = -1;
    var bestPartial = -1;
    for (var a = 0; a < texts.length; a++) {
      var exact = 0;
      var partial = 0;
      for (var b = 0; b < texts.length; b++) {
        if (a == b) continue;
        if (texts[b] == texts[a]) {
          exact++;
        } else if (namesAgree(texts[a], texts[b].substring(1))) {
          partial++;
        }
      }
      if (exact == 0 && (texts.length > 2 || partial == 0)) continue;
      if (exact > bestExact || (exact == bestExact && partial > bestPartial)) {
        best = texts[a];
        bestExact = exact;
        bestPartial = partial;
      }
    }
    return best;
  }

  /// Replaces a first-pass name of the same length with [chosen], which the
  /// caller has already confirmed by independent agreeing reads.
  static String? replaceAgreedName(String first, String chosen) {
    final lines = first.split('\n');
    final head = lines.first;
    final match = RegExp(r'^(\s*)([子女男])(\s*)([一-鿿]+)').firstMatch(head);
    if (match == null || match[2] != chosen[0]) return null;
    final name = chosen.substring(1);
    final read = match[4]!;
    if (read.length != name.length || read == name ||
        _detailMarker.hasMatch(read)) {
      return null;
    }
    lines[0] = '${match[1]}${match[2]}$name${head.substring(match.end)}';
    return lines.join('\n');
  }

  /// Reads a marker-row heading view glyph for glyph: the reading must hold
  /// exactly [markers] + [names] Han characters, start with 子/女/男, and any
  /// other marker-row glyph must be a numeral (birth-order ordinal). Returns
  /// the marker plus the name, or null. It never guesses a missing glyph.
  static String? structuredHeadingCandidate(String retry, int markers, int names) {
    if (markers < 1 || names < 1) return null;
    final compact = retry.replaceAll(RegExp(r'[^一-鿿]'), '');
    if (compact.length != markers + names) return null;
    final row = compact.substring(0, markers);
    // 양자는 系子를 이름 위에 나란히 찍는다. 옛 책은 오른쪽부터 읽으므로 보기에서는
    // 子系 순서로 나온다.
    if (RegExp(r'^(?:子[系繼]|[系繼]子)$').hasMatch(row)) {
      final name = compact.substring(markers);
      return names > 3 || _detailMarker.hasMatch(name) ? null
          : '${row.replaceAll('子', '')}子$name';
    }
    // 字 and 子 differ by one stroke; in the marker row, followed by a
    // birth-order numeral, only 子 can stand there.
    final marker = row[0] == '字' && RegExp(r'^字[一二三四五六七八九十]+$').hasMatch(row)
        ? '子' : row[0];
    if (!RegExp(r'^[子女男][一二三四五六七八九十]*$')
        .hasMatch('$marker${row.substring(1)}')) {
      return null;
    }
    return reviewHeadingCandidate('$marker${compact.substring(markers)}');
  }

  /// The name glyphs read alone must agree with the marker-row reading on the
  /// same number of glyphs and on at least half of them, position by
  /// position. Two views that disagree on most glyphs change nothing.
  static bool namesAgree(String review, String namesRetry) {
    final name = review.substring(1);
    final alone = namesRetry.replaceAll(RegExp(r'[^一-鿿]'), '');
    if (alone.length != name.length) return false;
    var same = 0;
    for (var k = 0; k < name.length; k++) {
      if (name[k] == alone[k]) same++;
    }
    return same * 2 >= name.length;
  }

  /// True when the first pass of a column holds no 子/女/男 + name heading.
  static bool lacksHeadingName(String first) {
    final normalized = first.replaceFirst(RegExp(r'^[\s|｜·,，:：;；~～_＿=＝『』「」]+'), '');
    final match = RegExp(r'^([子女男])\s*[一二三四五六七八九十]*\s*([一-鿿]+)')
        .firstMatch(normalized);
    return match == null || _detailMarker.hasMatch(match[2]!.substring(0, 1));
  }

  /// Use a glyph-checked heading only where the first pass found none. A first
  /// pass without detail markers was a misreading of the same heading glyphs
  /// and is replaced; otherwise the heading is added as its own first line.
  /// The first pass always stays in the raw OCR record.
  static String? applyStructuredHeading(String first, String? candidate) {
    if (candidate == null || !lacksHeadingName(first)) return null;
    if (_adoptedHeading.hasMatch(candidate)) {
      return _detailMarker.hasMatch(first.replaceFirst(
          RegExp(r'^\s*(?:子\s*[系繼]|[系繼]\s*子|子)'), '')) ? '$candidate\n$first' : candidate;
    }
    // The heading's own leading marker is not a detail marker.
    final body = first.replaceFirst(RegExp(r'^[\s|｜·,，:：;；~～_＿=＝『』「」]*[子女男]?'), '');
    // A first pass that already read a name of the same length, agreeing on
    // at least one glyph, keeps its own name; only the marker it missed is
    // taken from the glyph-checked view.
    final lead = RegExp(r'^\s*([一-鿿]+)').firstMatch(body)?.group(1) ?? '';
    final name = candidate.substring(1);
    if (lead.length == name.length) {
      for (var k = 0; k < name.length; k++) {
        if (lead[k] == name[k]) return '${candidate[0]}${body.trimLeft()}';
      }
    }
    if (!_detailMarker.hasMatch(body)) return candidate;
    return '$candidate\n$first';
  }

  /// Only restore missing text. Keep already recognized names unchanged.
  static String? recoverBareName(String first, String retry) {
    final marker = first.trim();
    final candidate = retry.trim().replaceAll(RegExp(r'[ \t]+'), '');
    if (!_barePersonMarker.hasMatch(marker) ||
        !_shortPersonName.hasMatch(candidate) ||
        !candidate.startsWith(marker) ||
        _detailMarker.hasMatch(candidate.substring(1))) {
      return null;
    }
    return candidate;
  }

  /// The first pass sometimes reads a small printed reading beside a name
  /// (e.g. Korean 승렬 next to 承烈) as one or two more Han characters. The retry
  /// view keeps only the large glyphs. Accept it only when it equals the first
  /// pass minus one or two trailing characters; otherwise keep the first pass.
  static String? dropReadingSuffix(String first, String retry) {
    final lines = first.split('\n');
    final head = lines.first.trimRight();
    final match = RegExp(r'^([子女男])\s*([一-鿿]{2,5})(?=\s|$)').firstMatch(head.trimLeft());
    final candidate = retry.replaceAll(RegExp(r'\s+'), '');
    if (match == null || !RegExp(r'^[子女男][一-鿿]{1,4}$').hasMatch(candidate)) {
      return null;
    }
    final firstName = '${match[1]}${match[2]}';
    final extra = firstName.length - candidate.length;
    if (extra < 1 || extra > 2 || candidate.length < 2 ||
        !firstName.startsWith(candidate) ||
        _detailMarker.hasMatch(firstName.substring(1)) ||
        // Flat glyphs can fall below the large-glyph height cut in the retry
        // view; never drop one of them on that basis.
        firstName.substring(candidate.length).split('').any(_flatGlyphs.contains)) {
      return null;
    }
    final leading = head.length - head.trimLeft().length;
    final rest = head.trimLeft().substring(match.end);
    lines[0] = '${head.substring(0, leading)}$candidate$rest';
    return lines.join('\n');
  }

  /// 구획 결과가 전부 비었다면 읽힌 전체 페이지 결과를 잃지 않는다.
  static bool hasReadableText(List<String> texts) =>
      texts.any((text) => text.trim().isNotEmpty);

  /// 일부 열의 예외는 부분 결과를 사용하지 않고 구획 재인식을 요청한다.
  static Future<List<String>?> readColumnsOrNull(
      int count, Future<String> Function(int) readColumn) async {
    final texts = <String>[];
    try {
      for (var i = 0; i < count; i++) {
        texts.add(await readColumn(i));
      }
      return texts;
    } catch (_) {
      return null;
    }
  }

  /// 선택하지 않은 전체 페이지 OCR도 사용자가 원문 비교에 활용할 수 있다.
  static OcrResult retainWholePageAlternatives(OcrResult processed, OcrResult original) {
    final selected = selectCandidate(processed, original);
    final other = identical(selected, processed) ? original : processed;
    return OcrResult(text: selected.text, rawBlocks: selected.rawBlocks,
        alternatives: [
          ...selected.alternatives,
          if (other.text.trim().isNotEmpty && other.text != selected.text) other.text,
          ...other.alternatives,
        ], wholePageAlternatives: [
          ...selected.wholePageAlternatives,
          if (other.text.trim().isNotEmpty && other.text != selected.text) other.text,
          ...other.wholePageAlternatives,
        ], regionTexts: selected.regionTexts, generationLabels: selected.generationLabels);
  }

  static OcrResult useSegmentedOrWhole(OcrResult? wholePage,
      List<String> regions, List<String> rawColumns, {List<String?>? generationLabels,
      List<String> headingAlternatives = const [],
      List<SourceEvidence?>? evidence}) {
    if (!hasReadableText(regions)) {
      if (wholePage != null) {
        if (headingAlternatives.isEmpty) return wholePage;
        return OcrResult(text: wholePage.text, rawBlocks: wholePage.rawBlocks,
            alternatives: [...wholePage.alternatives, ...headingAlternatives],
            wholePageAlternatives: [...wholePage.wholePageAlternatives,
              ...headingAlternatives],
            regionTexts: wholePage.regionTexts,
            generationLabels: wholePage.generationLabels);
      }
      throw StateError('OCR 입력을 읽을 수 없습니다');
    }
    // 구획과 전체 인식은 원문 탭에서 함께 보존한다. 파싱은 구획 결과를 사용한다.
    return OcrResult(text: regions.join('\n'), rawBlocks: wholePage?.rawBlocks ?? [],
        alternatives: [
          if (wholePage != null) ...[wholePage.text, ...wholePage.alternatives],
          ...rawColumns,
          ...headingAlternatives,
        ],
        wholePageAlternatives: [
          if (wholePage != null) ...[wholePage.text, ...wholePage.wholePageAlternatives],
          ...headingAlternatives,
        ],
        regionTexts: regions, generationLabels: generationLabels, evidence: evidence);
  }

  /// 공백이나 검출 블록 수가 늘어도 한자가 적은 후보를 우선하지 않는다.
  static OcrResult selectCandidate(OcrResult processed, OcrResult original) {
    final hanja = RegExp(r'[\u3400-\u9fff\uf900-\ufaff]');
    final processedCount = hanja.allMatches(processed.text).length;
    final originalCount = hanja.allMatches(original.text).length;
    // 족보의 인물·배우자·간지 문맥을 우선하되 원문은 변경하지 않는다.
    int score(String value, int count) {
      final person = RegExp(r'(?:^|\s)[子女男]\s*(?!坐|向|孫|女|男)[一-鿿]{1,3}');
      final spouse = RegExp(r'配\s*[一-鿿]{1,8}氏');
      final birth = RegExp(r'[甲乙丙丁戊己庚辛壬癸]\s*[子丑寅卯辰巳午未申酉戌亥]\s*[生卒]');
      return count + person.allMatches(value).length * 4 +
          spouse.allMatches(value).length * 4 +
          birth.allMatches(value).length * 3;
    }
    return score(original.text, originalCount) >
            score(processed.text, processedCount)
        ? original : processed;
  }

  static Future<void> dispose() async {
    if (!kIsWeb) await _recognizer.close();
  }
}

class OcrResult {
  final String text;
  final List<TextBlock> rawBlocks;
  final List<String> alternatives;
  final List<String> wholePageAlternatives;
  final List<String> regionTexts;
  final List<String?>? generationLabels;

  /// [regionTexts]와 차례가 같은 원본 위치와 후보 글자.
  final List<SourceEvidence?>? evidence;

  /// 읽다가 실패해 빠진 세대 구획의 번호(위에서부터 1). 검수자에게 알린다.
  List<int> unreadRows = const [];
  OcrResult({required this.text, required this.rawBlocks,
      this.alternatives = const [], this.wholePageAlternatives = const [], this.regionTexts = const [], this.generationLabels, this.evidence});
}

