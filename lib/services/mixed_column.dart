import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import 'hanja_dict.dart';
import 'hanja_recognizer.dart';
import 'printed_hanja_forms.dart';

/// 열 안의 글자 한 칸. 괄호는 모양으로 알아내므로 [bracket]에 바로 담는다.
class ColumnCell {
  final int left, top, right, bottom;
  final String? bracket;
  const ColumnCell(this.left, this.top, this.right, this.bottom, [this.bracket]);

  int get width => right - left;
  int get height => bottom - top;
}

/// 글자를 바로 세워 가로로 늘어놓은 보기. [spans]는 칸마다 차지하는 가로 범위
/// (0~1)이며 괄호 칸은 null이다.
typedef ColumnLine = ({
  Uint8List image,
  List<ColumnCell> cells,
  List<(double, double)?> spans,
  List<int> boxed,
});

/// 한글과 한자가 섞인 세로 열을 읽는다.
///
/// 한자 모델의 글자표에는 한글이 없고 한글 모델에는 한자가 없다. 열을 글자 칸으로
/// 나누고 같은 보기를 두 모델로 읽은 뒤, 칸마다 확률이 높은 쪽을 고른다.
class MixedColumn {
  /// 칸마다의 판독과 확률. 읽지 못한 칸은 □, 확률 0이다.
  final List<HanjaGlyph> glyphs;
  const MixedColumn(this.glyphs);

  static final _hangul = RegExp(r'[가-힣]');
  static final _hanja = RegExp(r'[\u3400-\u9FFF\uF900-\uFAFF]');
  static final _digit = RegExp(r'^[0-9]$');

  String get text => glyphs.map((glyph) => glyph.text).join();
  double get average => glyphs.isEmpty ? 0
      : glyphs.fold<double>(0, (sum, glyph) => sum + glyph.score) / glyphs.length;

  /// 확실한 한글·숫자 칸. 한자 모델만으로는 빠지는 글자다.
  int get koreanCells => glyphs.where((glyph) => glyph.score >= .7 &&
      RegExp(r'[가-힣0-9]').hasMatch(glyph.text)).length;

  bool get reliable {
    if (glyphs.length < 2) return false;
    final weak = glyphs.where((glyph) => glyph.score < .3).length;
    return koreanCells > 0 ? average >= .8 && weak <= glyphs.length / 6
        : average >= .9 && weak == 0;
  }

  /// 확실하지는 않아도 절반 넘게 읽힌 열. 못 읽은 칸은 [cautious]에서 □로 남는다.
  bool get usable => glyphs.length >= 2 && average >= .55;
  String get cautious => glyphs
      .map((glyph) => glyph.score < .3 ? '□' : glyph.text).join();

  List<String> get doubtful =>
      [for (final glyph in glyphs) if (glyph.score < .6) glyph.text];

  /// 한자 모델이 확실하다고 한 열에서도 한글은 소리 없이 빠진다. 글자 칸이 읽은
  /// 글자보다 많으면 두 모델로 다시 읽을 열이다.
  static Future<bool> hasMoreCells(Uint8List column, String text) async {
    final line = await compute(layoutLine, column);
    if (line == null) return false;
    final read = text.replaceAll(RegExp(r'[（）()\s]'), '')
        .replaceAll(RegExp(r'[0-9]+'), '0').length;
    return line.cells.where((cell) => cell.bracket == null).length > read;
  }

  /// [hangul]이 바로 옆 한자 열의 음을 작게 단 줄이면 true. 본문이 아니므로 기록에
  /// 섞지 않는다. 작은 글자는 잘못 읽히거나 빠지므로 차례대로 맞는 음이 한자 수의
  /// 60% 이상이면 같은 줄로 본다.
  static bool isReadingOf(String hangul, String hanja) {
    final small = _hangul.allMatches(hangul).map((match) => match[0]!).toList();
    final body = _hanja.allMatches(hanja).map((match) => match[0]!).toList();
    // 본문이 한글과 한자를 섞어 쓴 족보(좌강(左岡)계좌 → (癸坐))는 음을 단 것이 아니다.
    if (body.length < 2 || _hangul.hasMatch(hanja) ||
        RegExp(r'[()0-9]').hasMatch(hangul) ||
        (small.length - body.length).abs() > (body.length < 5 ? 1 : 2) ||
        _hanja.allMatches(hangul).length > (body.length < 5 ? 0 : 1)) {
      return false;
    }
    var row = List<int>.filled(small.length + 1, 0);
    for (final character in body) {
      final readings = HanjaDict.instance.readingsAll(character);
      final next = List<int>.filled(small.length + 1, 0);
      for (var at = 0; at < small.length; at++) {
        next[at + 1] = readings.contains(small[at])
            ? row[at] + 1 : math.max(row[at + 1], next[at]);
      }
      row = next;
    }
    return row.last >= math.max(2, body.length * .6);
  }

  /// 음이 많이 틀리게 읽힌 줄도, 놓인 모양이 음을 단 줄과 같고 한글이 대부분이면
  /// 본문이 아니다. 한글을 섞어 쓴 본문과 숫자·괄호가 있는 줄은 제외한다.
  static bool mostlyHangul(String small, String body) {
    final letters = _hangul.allMatches(small).length;
    final others = _hanja.allMatches(small).length;
    return letters > 0 && letters >= others * 1.5 &&
        !RegExp(r'[()0-9]').hasMatch(small) && !_hangul.hasMatch(body) &&
        letters + others <= _hanja.allMatches(body).length + 2;
  }

  static Future<MixedColumn?> read(Uint8List column,
      HanjaRecognizer hanja, HanjaRecognizer korean) =>
      readWith(column, hanja.candidates, korean.candidates);

  static Future<MixedColumn?> readWith(Uint8List column,
      Future<List<GlyphCandidate>?> Function(Uint8List) hanja,
      Future<List<GlyphCandidate>?> Function(Uint8List) korean) async {
    final line = await compute(layoutLine, column);
    if (line == null) return null;
    Future<List<CellEvidence>?> read(ColumnLine view) async {
      final first = await hanja(view.image);
      final second = await korean(view.image);
      return first == null || second == null ? null : collect(view, first, second);
    }
    final evidence = await read(line);
    if (evidence == null) return null;
    // 墓·卒처럼 네모 안에 찍은 글자는 테두리까지 한 글자(圈·圖)로 읽힌다.
    // 國·固처럼 그대로 잘 읽힌 글자는 다시 읽지 않는다.
    final unread = [for (final index in line.boxed)
      if (evidence[index].hanja.$2 < .7 && evidence[index].hangul.$2 < .5) index];
    if (unread.isNotEmpty) {
      final opened = await compute(layoutUnboxed, (column: column, cells: unread));
      final again = opened == null ? null : await read(opened);
      if (again != null) {
        for (final index in unread) {
          evidence[index] = again[index];
        }
      }
    }
    return MixedColumn(decide(evidence));
  }

  // ---- 칸 나누기 ----

  static List<List<bool>> _ink(img.Image image) => [
    for (var y = 0; y < image.height; y++)
      [for (var x = 0; x < image.width; x++)
        img.getLuminance(image.getPixel(x, y)) < 190],
  ];

  /// 열 위·아래 끝의 구획선은 글자가 아니다.
  static void _dropRules(List<List<bool>> ink, img.Image image) {
    final height = image.height, width = image.width;
    if (width <= 32 || height < 60) return;
    for (final range in [(8, 24), (height - 24, height - 8)]) {
      for (var y = range.$1; y < range.$2; y++) {
        var dark = 0;
        for (var x = 12; x < width - 12; x++) {
          if (ink[y][x]) dark++;
        }
        if (dark < (width - 24) * .9) continue;
        for (var row = math.max(0, y - 2); row < math.min(height, y + 3); row++) {
          ink[row].fillRange(0, width, false);
          for (var x = 0; x < width; x++) {
            image.setPixelRgb(x, row, 255, 255, 255);
          }
        }
      }
    }
  }

  /// 세로쓰기의 괄호는 ⌒·⌣ 모양이다. 굽은 정도로 一이나 ㅡ와 구별한다.
  static String? _bracket(List<List<bool>> ink, ColumnCell cell) {
    final width = cell.width, height = cell.height;
    if (height > width * .33 || height < width * .13) return null;
    final centers = <double>[];
    var thickness = 0;
    int? first;
    var last = 0;
    for (var x = cell.left; x < cell.right; x++) {
      int? top;
      var bottom = 0;
      for (var y = cell.top; y < cell.bottom; y++) {
        if (!ink[y][x]) continue;
        top ??= y;
        bottom = y;
      }
      if (top == null) continue;
      first ??= x;
      last = x;
      centers.add((top + bottom) / 2);
      thickness += bottom - top + 1;
    }
    final count = centers.length;
    if (first == null || count < width * .55 || count < (last - first + 1) * .95 ||
        thickness / count > height * .75) {
      return null;
    }
    double mean(int from, int to) =>
        centers.sublist(from, to).reduce((a, b) => a + b) / (to - from);
    final edge = math.max(1, count ~/ 6);
    final left = mean(0, edge), right = mean(count - edge, count);
    final middle = mean(count ~/ 2 - edge ~/ 2, count ~/ 2 + edge ~/ 2 + 1);
    if (math.min(left, right) - middle > height * .3) return '(';
    if (middle - math.max(left, right) > height * .3) return ')';
    return null;
  }

  static List<ColumnCell> _cells(List<List<bool>> ink) {
    var left = ink.first.length, right = 0;
    for (final row in ink) {
      final first = row.indexOf(true);
      if (first < 0) continue;
      left = math.min(left, first);
      right = math.max(right, row.lastIndexOf(true) + 1);
    }
    if (right <= left) return const [];
    final width = right - left;
    final runs = <ColumnCell>[];
    int? start;
    for (var y = 0; y <= ink.length; y++) {
      final dark = y < ink.length && ink[y].contains(true);
      if (dark) {
        start ??= y;
      } else if (start != null) {
        runs.add(ColumnCell(left, start, right, y));
        start = null;
      }
    }
    final cells = <ColumnCell>[];
    var group = <ColumnCell>[];
    void flush() {
      cells.addAll(_joinPieces(group, width));
      group = [];
    }
    for (final run in runs) {
      final bracket = _bracket(ink, run);
      if (bracket == null) {
        group.add(run);
      } else {
        flush();
        cells.add(ColumnCell(run.left, run.top, run.right, run.bottom, bracket));
      }
    }
    flush();
    return [for (final cell in cells) ..._splitTouching(ink, cell)];
  }

  /// 三·宗·을처럼 가로로 끊긴 조각을 한 글자로 묶는다. 글자 높이가 열 폭의
  /// 약 0.9배라는 것만 쓰고, 묶음 안의 빈틈이 넓을수록 덜 고른다.
  static List<ColumnCell> _joinPieces(List<ColumnCell> pieces, int width) {
    final count = pieces.length;
    if (count == 0) return const [];
    final best = List<double>.filled(count + 1, double.infinity)..[0] = 0;
    final from = List<int>.filled(count + 1, 0);
    for (var end = 1; end <= count; end++) {
      var gaps = 0.0;
      for (var begin = end - 1; begin >= 0; begin--) {
        final height = (pieces[end - 1].bottom - pieces[begin].top) / width;
        if (begin < end - 1) {
          gaps += (pieces[begin + 1].top - pieces[begin].bottom) / width;
          if (height > 1.18) break;
        }
        final cost = best[begin] + (height - .9).abs() + 2 * gaps;
        if (cost < best[end]) {
          best[end] = cost;
          from[end] = begin;
        }
      }
    }
    final result = <ColumnCell>[];
    for (var end = count; end > 0; end = from[end]) {
      final first = pieces[from[end]];
      result.add(ColumnCell(first.left, first.top, first.right, pieces[end - 1].bottom));
    }
    return result.reversed.toList();
  }

  /// 위아래로 붙은 글자는 잉크가 가장 적은 줄에서 나눈다.
  static List<ColumnCell> _splitTouching(List<List<bool>> ink, ColumnCell cell) {
    final parts = (cell.height / cell.width / 1.02).round();
    if (cell.bracket != null || cell.height <= cell.width * 1.35 || parts < 2) {
      return [cell];
    }
    final reach = (cell.width * .2).floor();
    final cuts = [cell.top];
    for (var part = 1; part < parts; part++) {
      final middle = cell.top + cell.height * part ~/ parts;
      var chosen = middle;
      var lowest = double.infinity;
      for (var y = math.max(cuts.last + 3, middle - reach);
          y < math.min(cell.bottom, middle + reach); y++) {
        final cost = ink[y].where((dark) => dark).length + (y - middle).abs() * .05;
        if (cost < lowest) {
          lowest = cost;
          chosen = y;
        }
      }
      cuts.add(chosen);
    }
    cuts.add(cell.bottom);
    return [for (var part = 0; part < parts; part++)
      ColumnCell(cell.left, cuts[part], cell.right, cuts[part + 1])];
  }

  /// 네 변이 모두 이어진 테두리 안쪽. 테두리가 없으면 null.
  static ColumnCell? _inside(List<List<bool>> ink, ColumnCell cell) {
    var left = cell.right, right = cell.left, top = cell.bottom, bottom = cell.top;
    for (var y = cell.top; y < cell.bottom; y++) {
      for (var x = cell.left; x < cell.right; x++) {
        if (!ink[y][x]) continue;
        left = math.min(left, x);
        right = math.max(right, x + 1);
        top = math.min(top, y);
        bottom = math.max(bottom, y + 1);
      }
    }
    final width = right - left, height = bottom - top;
    if (width < 12 || height < 12 || height < width * .75 || height > width * 1.35) {
      return null;
    }
    final band = math.max(2, (width * .12).floor());
    double filled(int length, bool Function(int at, int depth) dark) {
      var count = 0;
      for (var at = 0; at < length; at++) {
        for (var depth = 0; depth < band; depth++) {
          if (dark(at, depth)) {
            count++;
            break;
          }
        }
      }
      return count / length;
    }
    final sides = [
      filled(width, (at, depth) => ink[top + depth][left + at]),
      filled(width, (at, depth) => ink[bottom - 1 - depth][left + at]),
      filled(height, (at, depth) => ink[top + at][left + depth]),
      filled(height, (at, depth) => ink[top + at][right - 1 - depth]),
    ];
    if (sides.any((side) => side < .8)) return null;
    final frame = (width * .13).round();
    return ColumnCell(left + frame, top + frame, right - frame, bottom - frame);
  }

  // ---- 가로 보기 ----

  static ColumnLine? layoutLine(Uint8List column) => _layout(column, const {});

  static ColumnLine? layoutUnboxed(({Uint8List column, List<int> cells}) request) =>
      _layout(request.column, request.cells.toSet());

  static ColumnLine? _layout(Uint8List bytes, Set<int> unbox) {
    final image = img.decodeImage(bytes);
    if (image == null) return null;
    final ink = _ink(image);
    _dropRules(ink, image);
    final cells = _cells(ink);
    final letters = cells.where((cell) => cell.bracket == null).length;
    if (letters == 0 || cells.length > 60) return null;
    final width = cells.first.width;
    final gap = math.max(3, (width * .15).floor());
    final height = math.max(8, (width * 1.2).floor());
    final total = gap * 4 + letters * (width + gap);
    final line = img.Image(width: total, height: height);
    img.fill(line, color: img.ColorRgb8(255, 255, 255));
    final spans = <(double, double)?>[];
    final boxed = <int>[];
    var x = gap * 2;
    for (var index = 0; index < cells.length; index++) {
      final cell = cells[index];
      if (cell.bracket != null) {
        spans.add(null);
        continue;
      }
      final inside = _inside(ink, cell);
      if (inside != null) boxed.add(index);
      final source = unbox.contains(index) ? inside ?? cell : cell;
      var glyph = img.copyCrop(image, x: source.left, y: source.top,
          width: source.width, height: source.height);
      if (!identical(source, cell)) {
        glyph = img.copyResize(glyph, width: (cell.width * .9).round(),
            height: (cell.height * .9).round(), interpolation: img.Interpolation.linear);
      }
      if (glyph.height > height) {
        glyph = img.copyResize(glyph, height: height,
            width: math.max(1, glyph.width * height ~/ glyph.height),
            interpolation: img.Interpolation.average);
      }
      img.compositeImage(line, glyph, dstX: x, dstY: (height - glyph.height) ~/ 2);
      spans.add(((x - gap / 2) / total, (x + width + gap / 2) / total));
      x += width + gap;
    }
    return (image: Uint8List.fromList(img.encodePng(line)),
        cells: cells, spans: spans, boxed: boxed);
  }

  // ---- 두 판독 견주기 ----

  static List<CellEvidence> collect(ColumnLine line,
      List<GlyphCandidate> hanja, List<GlyphCandidate> korean) {
    (String, double) best(Iterable<GlyphCandidate> found, RegExp kind) {
      var result = ('', 0.0);
      for (final candidate in found) {
        if (candidate.score > result.$2 && kind.hasMatch(candidate.text)) {
          result = (candidate.text, candidate.score);
        }
      }
      return result;
    }
    // 약자와 인쇄 자형은 같은 글자이므로 갈린 확률을 합쳐 인쇄 자형으로 본다.
    (String, double) bestHanja(Iterable<GlyphCandidate> found) {
      final top = best(found, _hanja);
      final printed = printedHanjaForms[top.$1];
      if (printed == null) {
        var score = top.$2;
        for (final entry in printedHanjaForms.entries) {
          if (entry.value != top.$1) continue;
          final other = best(found.where((candidate) => candidate.text == entry.key), _hanja);
          if (other.$2 >= .03) score = math.min(1, score + other.$2);
        }
        return (top.$1, score);
      }
      final other = best(found.where((candidate) => candidate.text == printed), _hanja);
      return other.$2 < .03 ? top : (printed, math.min(1, top.$2 + other.$2));
    }
    (String, double) digits(Iterable<GlyphCandidate> found) {
      final read = found.where((candidate) =>
          candidate.first && _digit.hasMatch(candidate.text)).toList();
      return read.isEmpty ? ('', 0.0) : (read.map((digit) => digit.text).join(),
          read.map((digit) => digit.score).reduce(math.min));
    }
    return [
      for (var index = 0; index < line.cells.length; index++)
        if (line.spans[index] case final span?) () {
          bool inside(GlyphCandidate candidate) =>
              candidate.at >= span.$1 && candidate.at < span.$2;
          final first = hanja.where(inside), second = korean.where(inside);
          final number = digits(second);
          return CellEvidence(hanja: bestHanja(first),
              hangul: best(second, _hangul),
              digits: number.$2 > 0 ? number : digits(first));
        }()
        else CellEvidence(bracket: line.cells[index].bracket),
    ];
  }

  /// 한글을 비슷한 한자로 읽는 일이 잦다(동→号, 고→卫, 씨→列). 우리 한자 사전에
  /// 없는 글자는 절반만 믿고, 옆 칸이 확실한 한글이면 약한 한자보다 한글을 따른다.
  static List<HanjaGlyph> decide(List<CellEvidence> cells) {
    double weight(String text) =>
        text != '号' && HanjaDict.instance.contains(text) ? 1 : .5;
    final korean = [for (final cell in cells)
      cell.bracket == null && cell.hangul.$2 >= .8 &&
          cell.hangul.$2 > cell.hanja.$2 * weight(cell.hanja.$1)];
    final result = <HanjaGlyph>[];
    for (var index = 0; index < cells.length; index++) {
      final cell = cells[index];
      if (cell.bracket != null) {
        result.add((text: cell.bracket!, score: 1));
        continue;
      }
      final hanja = cell.hanja.$2 * weight(cell.hanja.$1);
      var hangul = cell.hangul.$2;
      final beside = index > 0 && korean[index - 1] ||
          index + 1 < cells.length && korean[index + 1];
      if (beside && cell.hanja.$2 < .8) hangul *= cell.hanja.$2 < .6 ? 8 : 2;
      final digits = cell.digits.$2;
      final highest = math.max(hanja, math.max(hangul, digits));
      if (highest == 0) {
        result.add((text: '□', score: 0));
      } else if (digits == highest) {
        result.add((text: cell.digits.$1, score: digits));
      } else if (hangul >= hanja) {
        korean[index] = true;
        result.add((text: cell.hangul.$1, score: cell.hangul.$2));
      } else {
        // 짐작에 가까운 한자는 적지 않는다.
        result.add(cell.hanja.$2 < .1 ? (text: '□', score: 0.0)
            : (text: cell.hanja.$1, score: cell.hanja.$2));
      }
    }
    return result;
  }
}

/// 한 칸에 대해 두 모델이 낸 가장 높은 후보.
class CellEvidence {
  final (String, double) hanja, hangul, digits;
  final String? bracket;
  const CellEvidence({this.hanja = ('', 0), this.hangul = ('', 0),
      this.digits = ('', 0), this.bracket});
}
