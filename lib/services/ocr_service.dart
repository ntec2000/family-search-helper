import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb, compute;
import 'image_store.dart';
import 'ocr_regions.dart';
import 'ocr_column_text.dart';
import 'jokbo_parser.dart';
import 'genealogy.dart';
import 'browser_ocr_stub.dart' if (dart.library.js_interop) 'browser_ocr.dart';
import 'vertical_reading_order.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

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
    final texts = <String>[];
    final rawColumns = <String>[];
    final generationLabels = <String?>[];
    final headingAlternatives = <String>[];
    // Retry views are small single-column images, so web uses the same budget.
    var nameRetriesLeft = 10;
    await readRowsInOrder(regions.length, (i) async {
      final row = regions[i];
      onProgress?.call('세대 구획 ${i + 1}/${regions.length} 한자 인식 중...');
      final columns = await compute(genealogyOcrColumns, row.body);
      var entries = <String>[];
      if (columns.isNotEmpty) {
        final columnTexts = await readColumnsOrNull(columns.length, (j) async {
          onProgress?.call('구획 ${i + 1}/${regions.length} · 세로 열 ${j + 1}/${columns.length} 인식 중...');
          return (await recognize(await storeImageBytes(columns[j], extension: 'png'),
              singleColumn: true)).text;
        });
        if (columnTexts != null && hasReadableText(columnTexts)) {
          rawColumns.add(columnTexts.join('\n'));
          final layouts = await compute(genealogyOcrColumnLayouts, columns);
          final retryIndices = selectHeadingRetries(columnTexts, layouts,
              limit: rowRetryQuota(nameRetriesLeft, regions.length - i - 1));
          for (final j in retryIndices) {
            nameRetriesLeft--;
            try {
              // First try a view that keeps the small marker row (子 二) as
              // separate glyphs, so the reading can be checked glyph for glyph.
              final marked = await compute(
                  kIsWeb ? genealogyOcrHeadingColumn : genealogyOcrHeadingStrip,
                  columns[j]);
              if (marked != null) {
                final retry = await recognize(
                    await storeImageBytes(marked.image, extension: 'png'),
                    singleColumn: kIsWeb, horizontalLine: !kIsWeb);
                if (retry.text.trim().isNotEmpty) {
                  rawColumns.add('[구획 ${i + 1} · 열 ${j + 1} 인명 재판독] ${retry.text.trim()}');
                }
                final review = structuredHeadingCandidate(
                    retry.text, marked.markers, marked.names);
                if (review != null && !headingAlternatives.contains(review)) {
                  headingAlternatives.add(review);
                }
                // A multi-glyph name must read the same without the marker row;
                // a disagreement stays a review alternative only.
                var agreed = review != null;
                if (review != null && marked.namesImage != null) {
                  final names = await recognize(
                      await storeImageBytes(marked.namesImage!, extension: 'png'),
                      singleColumn: kIsWeb, horizontalLine: !kIsWeb);
                  agreed = namesAgree(review, names.text);
                }
                final candidate = !agreed ? null :
                    applyStructuredHeading(columnTexts[j], review) ??
                    dropReadingSuffix(columnTexts[j], review!);
                if (candidate != null) columnTexts[j] = candidate;
                continue;
              }
              // Web Tesseract uses a vertical model, so restack the large
              // glyphs as a column; ML Kit reads them as a horizontal line.
              final strip = await compute(
                  kIsWeb ? genealogyOcrNameColumn : genealogyOcrNameStrip, columns[j]);
              final Uint8List crop = strip ??
                  await compute<Uint8List, Uint8List>(genealogyOcrNameCrop, columns[j]);
              final retry = await recognize(
                  await storeImageBytes(crop, extension: 'png'),
                  singleColumn: kIsWeb || strip == null,
                  horizontalLine: !kIsWeb && strip != null);
              if (retry.text.trim().isNotEmpty) {
                rawColumns.add('[구획 ${i + 1} · 열 ${j + 1} 인명 재판독] ${retry.text.trim()}');
              }
              final review = retryHeadingCandidate(columnTexts[j], retry.text);
              if (review != null && !headingAlternatives.contains(review)) {
                headingAlternatives.add(review);
              }
              final candidate = recoverBareName(columnTexts[j], review ?? retry.text) ??
                  (review == null ? null : dropReadingSuffix(columnTexts[j], review));
              if (candidate != null) columnTexts[j] = candidate;
            } catch (_) {
              // A retry failure does not discard the first pass.
            }
          }
          entries = assembleOcrEntries(columnTexts,
              headings: layouts.map((layout) => layout.heading).toList(),
              startsLow: layouts.map((layout) => layout.startsLow).toList());
        }
      }
      if (JokboParser.parseRegions(entries).isEmpty) {
        final wholeRow = (await recognize(await storeImageBytes(row.body, extension: 'png'),
            singleColumn: wholePage == null)).text;
        // Keep readable column evidence when neither path finds a person.
        if (entries.isEmpty || JokboParser.parseRegions([wholeRow]).isNotEmpty) {
          entries = [wholeRow];
        } else if (wholeRow.trim().isNotEmpty) {
          rawColumns.add(wholeRow);
        }
      }
      String? label;
      final margin = row.generationMargin;
      if (margin != null && hasReadableText(entries)) {
        try {
          final marginText = (await recognize(
              await storeImageBytes(margin, extension: 'png'),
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
      generationLabels.addAll(List<String?>.filled(entries.length, label));
    });
    return useSegmentedOrWhole(wholePage, texts, rawColumns,
        generationLabels: generationLabels,
        headingAlternatives: headingAlternatives);
  }

  /// A failed generation row must not discard completed rows or skip later rows.
  /// The caller retains each successful row and falls back to whole-page OCR
  /// only when no row contains readable text.
  static Future<void> readRowsInOrder(
      int count, Future<void> Function(int) readRow) async {
    for (var i = 0; i < count; i++) {
      try {
        await readRow(i);
      } catch (_) {
        // Continue in source order; never reuse another row's text or label.
      }
    }
  }

  static final _barePersonMarker = RegExp(r'^[子女男]$');
  static const _flatGlyphs = '一二三工上下士土王丁干小';
  static final _shortPersonName = RegExp(r'^[子女男][一-鿿]{1,3}$');
  static final _detailMarker = RegExp(r'[子女男字號墓配生卒父祖系繼坐向忌]');

  /// Reserve attempts for later rows; a single row may use at most three.
  static int rowRetryQuota(int remainingBudget, int laterRows) {
    if (remainingBudget <= 0) return 0;
    final reserve = laterRows.clamp(0, remainingBudget - 1);
    return (remainingBudget - reserve).clamp(1, 3);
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
    return null;
  }

  static bool shouldRetryHeading(String raw,
      {required bool heading, required bool startsLow}) =>
      headingRetryPriority(raw, heading: heading, startsLow: startsLow) != null;

  /// Stable priority order within a row, retaining source order for ties.
  static List<int> selectHeadingRetries(List<String> columns,
      List<GenealogyColumnLayout> layouts, {required int limit}) {
    if (columns.length != layouts.length) {
      throw ArgumentError('열과 표제 경계 수가 다릅니다.');
    }
    if (limit <= 0) return [];
    final candidates = <({int index, int priority})>[];
    for (var i = 0; i < columns.length; i++) {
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
  static String? reviewHeadingCandidate(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[子女男][一-鿿]{1,4}$').hasMatch(compact) ||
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

  /// Reads a marker-row heading view glyph for glyph: the reading must hold
  /// exactly [markers] + [names] Han characters, start with 子/女/男, and any
  /// other marker-row glyph must be a numeral (birth-order ordinal). Returns
  /// the marker plus the name, or null. It never guesses a missing glyph.
  static String? structuredHeadingCandidate(String retry, int markers, int names) {
    if (markers < 1 || names < 1) return null;
    final compact = retry.replaceAll(RegExp(r'[^一-鿿]'), '');
    if (compact.length != markers + names) return null;
    final row = compact.substring(0, markers);
    if (!RegExp(r'^[子女男][一二三四五六七八九十]*$').hasMatch(row)) return null;
    return reviewHeadingCandidate('${row[0]}${compact.substring(markers)}');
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
      List<String> headingAlternatives = const []}) {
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
        regionTexts: regions, generationLabels: generationLabels);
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
  OcrResult({required this.text, required this.rawBlocks,
      this.alternatives = const [], this.wholePageAlternatives = const [], this.regionTexts = const [], this.generationLabels});
}

