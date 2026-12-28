import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// 가로 구획선으로 나누어 다른 세대의 열이 서로 섞이지 않게 한다.
/// shortcut: 직선 구획이 없는 문서는 전체 이미지 OCR과 수동 영역 선택을 사용한다.
List<Uint8List> genealogyOcrRegions(Uint8List bytes) =>
    genealogyOcrRows(bytes).map((row) => row.body).toList();

typedef GenealogyOcrRow = ({Uint8List body, Uint8List? generationMargin});

List<GenealogyOcrRow> genealogyOcrRows(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('이미지를 해독할 수 없습니다.');
  final image = img.bakeOrientation(decoded);
  final left = (image.width * .08).round();
  final right = (image.width * .94).round();
  final tolerance = (image.height * .005).round().clamp(2, 20);
  final rows = <int>[];
  int? ruleStart;
  var ruleEnd = 0;
  for (var y = (image.height * .03).round(); y < image.height * .98; y++) {
    var dark = 0;
    var samples = 0;
    for (var x = left; x < right; x += 3) {
      for (var dy = (y - tolerance).clamp(0, image.height - 1);
          dy <= (y + tolerance).clamp(0, image.height - 1); dy++) {
        if (img.getLuminance(image.getPixel(x, dy)) < 205) {
          dark++;
          break;
        }
      }
      samples++;
    }
    if (samples > 0 && dark / samples > .72) {
      if (ruleStart != null && y - ruleEnd > tolerance * 2 + 2) {
        rows.add((ruleStart + ruleEnd) ~/ 2);
        ruleStart = null;
      }
      ruleStart ??= y;
      ruleEnd = y;
    }
  }
  if (ruleStart != null) rows.add((ruleStart + ruleEnd) ~/ 2);
  if (rows.length < 3 || rows.length > 16) return [];
  final regions = <GenealogyOcrRow>[];
  for (var i = 0; i < rows.length - 1; i++) {
    // 허용 폭의 아래 끝에서 자르면 선 바로 아래 子/女 표제가 잘린다.
    final top = rows[i] + 2;
    final height = rows[i + 1] - top - 2;
    if (height < image.height * .045) continue;
    final frame = _rightFrame(image, top, height);
    var crop = img.copyCrop(image, x: left, y: top,
        width: right - left, height: height);
    if (crop.width < 1800) {
      crop = img.copyResize(crop, width: 1800,
          interpolation: img.Interpolation.linear);
    }
    regions.add((
      body: Uint8List.fromList(img.encodePng(crop)),
      generationMargin: frame == null ? null : _generationMargin(image, frame, top, height),
    ));
  }
  return regions;
}

/// A ruled frame separates the 世 label from the person columns.
int? _rightFrame(img.Image image, int top, int height) {
  for (var x = (image.width * .97).floor(); x >= image.width * .8; x--) {
    var dark = 0;
    for (var y = top; y < top + height; y++) {
      if (img.getLuminance(image.getPixel(x, y)) < 180) dark++;
    }
    if (dark >= height * .75) return x;
  }
  return null;
}

Uint8List? _generationMargin(img.Image image, int frame, int top, int height) {
  final left = frame + 3;
  if (image.width - left < 8) return null;
  final margin = img.copyCrop(image, x: left, y: top,
      width: image.width - left, height: height);
  final resized = height < 720 ? img.copyResize(margin, height: 720,
      interpolation: img.Interpolation.linear) : margin;
  for (final pixel in resized) {
    final value = img.getLuminance(pixel) < 205 ? 0 : 255;
    pixel.setRgb(value, value, value);
  }
  return Uint8List.fromList(img.encodePng(img.copyExpandCanvas(resized,
      newWidth: resized.width + 32, newHeight: resized.height + 32,
      position: img.ExpandCanvasPosition.center,
      backgroundColor: img.ColorRgb8(255, 255, 255))));
}

/// 구획의 흰 세로 간격으로 열을 나누고 테두리 바깥의 글자는 분리한다.
List<Uint8List> genealogyOcrColumns(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) throw const FormatException('이미지를 해독할 수 없습니다.');
  final counts = List<int>.filled(image.width, 0);
  final top = (image.height * .03).round();
  final bottom = (image.height * .97).round();
  for (var x = 0; x < image.width; x++) {
    for (var y = top; y < bottom; y++) {
      if (img.getLuminance(image.getPixel(x, y)) < 180) counts[x]++;
    }
  }
  final rules = [for (var x = 0; x < image.width; x++)
    if (counts[x] > (bottom - top) * .75) x];
  final right = rules.where((x) => x > image.width * .8).firstOrNull ?? image.width;
  final spans = <(int, int)>[];
  int? start;
  var last = 0;
  final gap = (image.width * .003).round().clamp(2, 10);
  for (var x = 0; x <= right; x++) {
    if (x < right && counts[x] > image.height * .05) {
      start ??= x;
      last = x;
    } else if (start != null && (x - last > gap || x == right)) {
      if (last - start > gap && !rules.any((r) => r >= start! && r <= last)) {
        spans.add((start, last));
      }
      start = null;
    }
  }
  _joinHeadingFragments(image, spans);
  _joinSplitGlyphColumns(image, spans);
  if (spans.length < 2 || spans.length > 80) return [];
  final columns = <Uint8List>[];
  for (var i = spans.length - 1; i >= 0; i--) {
    final (start, end) = spans[i];
    final left = (start - 14).clamp(i == 0 ? 0 : (spans[i - 1].$2 + start) ~/ 2, start);
    final edge = i == spans.length - 1 ? right : (end + spans[i + 1].$1) ~/ 2;
    // OCR 열의 오른쪽 가장자리 글자를 포함하되 이웃 열을 침범하지 않는다.
    // 폭이 매우 좁은 열에서도 crop 범위가 유효하도록 경계를 보정한다.
    final safeEdge = edge.clamp(end + 1, image.width);
    final columnRight = (end + 14).clamp(end, safeEdge - 1);
    final crop = img.copyCrop(image, x: left, y: 0,
        width: columnRight - left + 1, height: image.height);
    columns.add(Uint8List.fromList(img.encodePng(img.copyExpandCanvas(crop,
        newWidth: crop.width + 24, newHeight: crop.height + 24,
        position: img.ExpandCanvasPosition.center,
        backgroundColor: img.ColorRgb8(255, 255, 255)))));
  }
  return columns;
}


/// One heading column can split in two at the gap inside glyphs such as
/// 炳 (火|丙) or 烈 (歹|刂). Join two adjacent spans only when both are narrow
/// compared with the widest column of the row, together they are no wider
/// than about one column, the gap is small, and at least two glyph-sized ink
/// runs line up across them. Half-width note columns hold small glyphs and
/// do not meet the glyph-size condition.
void _joinSplitGlyphColumns(img.Image image, List<(int, int)> spans) {
  if (spans.length < 3) return;
  final widest = spans.fold<int>(0, (value, span) {
    final width = span.$2 - span.$1 + 1;
    return width > value ? width : value;
  });
  final top = (image.height * .03).ceil();
  final bottom = (image.height * .97).floor();
  List<(int, int)> runs((int, int) span) {
    final output = <(int, int)>[];
    int? start;
    var last = 0;
    for (var y = top; y < bottom; y++) {
      var dark = 0;
      for (var x = span.$1; x <= span.$2 && dark < 2; x++) {
        if (img.getLuminance(image.getPixel(x, y)) < 180) dark++;
      }
      if (dark < 2) continue;
      if (start != null && y - last > 4) {
        output.add((start, last));
        start = null;
      }
      start ??= y;
      last = y;
    }
    if (start != null) output.add((start, last));
    return output;
  }
  bool glyphSized((int, int) run) {
    final height = run.$2 - run.$1 + 1;
    return height >= widest * .5 && height <= widest * 1.3;
  }
  // The largest glyph of the row: split heading glyphs are as tall as the
  // row's large heading glyphs, while note columns hold much smaller ones.
  var largest = 0;
  for (final span in spans) {
    for (final run in runs(span).where(glyphSized)) {
      final height = run.$2 - run.$1 + 1;
      if (height > largest) largest = height;
    }
  }
  for (var i = 0; i + 1 < spans.length; i++) {
    final left = spans[i];
    final right = spans[i + 1];
    final gap = right.$1 - left.$2 - 1;
    if (left.$2 - left.$1 + 1 > widest * .6 ||
        right.$2 - right.$1 + 1 > widest * .6 ||
        right.$2 - left.$1 + 1 > widest * 1.2 ||
        gap > widest * .15) {
      continue;
    }
    final a = runs(left).where(glyphSized).toList();
    final b = runs(right).where(glyphSized).toList();
    var aligned = 0;
    var large = false;
    for (final ra in a) {
      for (final rb in b) {
        final ha = ra.$2 - ra.$1 + 1;
        final hb = rb.$2 - rb.$1 + 1;
        final small = ha < hb ? ha : hb;
        final overlap = (ra.$2 < rb.$2 ? ra.$2 : rb.$2) -
            (ra.$1 > rb.$1 ? ra.$1 : rb.$1) + 1;
        if (overlap < small * .75) continue;
        aligned++;
        if (small >= largest * .75) large = true;
      }
    }
    if (aligned >= 2 && large) {
      spans[i] = (left.$1, right.$2);
      spans.removeAt(i + 1);
    }
  }
}

typedef _InkRun = ({int top, int bottom, int inkRows});

/// Join only tall, narrow pieces sharing a large glyph's vertical band.
/// Ordinary note columns and two complete adjacent headings stay separate.
void _joinHeadingFragments(img.Image image, List<(int, int)> spans) {
  List<_InkRun> runs((int, int) span) {
    final width = span.$2 - span.$1 + 1;
    final minimum = (image.height * .14).ceil();
    final output = <_InkRun>[];
    int? top;
    var last = 0;
    var runInkRows = 0;
    var totalInkRows = 0;
    void finish() {
      if (top != null && last - top! + 1 >= minimum &&
          last - top! + 1 <= image.height * .45 &&
          last - top! + 1 >= width * 1.25) {
        output.add((top: top!, bottom: last, inkRows: runInkRows));
      }
      top = null;
      runInkRows = 0;
    }
    for (var y = (image.height * .03).ceil();
        y < image.height * .97; y++) {
      var dark = 0;
      for (var x = span.$1; x <= span.$2; x++) {
        if (img.getLuminance(image.getPixel(x, y)) < 180) dark++;
      }
      if (dark >= (width * .08).ceil().clamp(2, width)) {
        if (top != null && y - last > 4) finish();
        top ??= y;
        last = y;
        runInkRows++;
        totalInkRows++;
      }
    }
    finish();
    // Multiple equally sized runs usually indicate separate note columns.
    return output.length == 1 && output.single.inkRows >= totalInkRows * .5
        ? output : <_InkRun>[];
  }

  for (var i = 0; i + 1 < spans.length; i++) {
    final left = spans[i];
    final right = spans[i + 1];
    final gap = right.$1 - left.$2 - 1;
    final combinedWidth = right.$2 - left.$1 + 1;
    var join = false;
    for (final a in runs(left)) {
      for (final b in runs(right)) {
        final ah = a.bottom - a.top + 1;
        final bh = b.bottom - b.top + 1;
        final small = ah < bh ? ah : bh;
        final large = ah > bh ? ah : bh;
        final overlap = (a.bottom < b.bottom ? a.bottom : b.bottom) -
            (a.top > b.top ? a.top : b.top) + 1;
        if (overlap >= small * .75 && large <= small * 1.6 &&
            gap <= small * .4 && combinedWidth <= large * 1.45) {
          join = true;
        }
      }
    }
    if (join) {
      spans[i] = (left.$1, right.$2);
      spans.removeAt(i + 1);
      // A joined full glyph is no longer a narrow fragment; recheck safely.
      i--;
    }
  }
}

typedef GenealogyColumnLayout = ({bool heading, bool startsLow});

/// 빈 윗부분이 충분히 큰 열은 독립 표제보다 이어지는 기록일 가능성이 높다.
List<GenealogyColumnLayout> genealogyOcrColumnLayouts(List<Uint8List> columns) {
  return columns.map((bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) throw const FormatException('열 이미지를 해독할 수 없습니다.');
    // 열 이미지 생성 시 더한 상하좌우 여백을 제외한다.
    final width = image.width - 24;
    final height = image.height - 24;
    final earlyEnd = 12 + (height * .32).floor();
    var earlyInk = 0;
    var lateInk = 0;
    for (var y = 12; y < image.height - 12; y++) {
      var dark = 0;
      for (var x = 12; x < image.width - 12; x++) {
        if (img.getLuminance(image.getPixel(x, y)) < 180) dark++;
      }
      if (dark < (width * .08).ceil()) continue;
      if (y < earlyEnd) {
        earlyInk++;
      } else {
        lateInk++;
      }
    }
    final startsLow = earlyInk == 0 && lateInk >= 3;
    return (heading: !startsLow && width > height * .19, startsLow: startsLow);
  }).toList();
}

List<bool> genealogyOcrColumnHeadings(List<Uint8List> columns) =>
    genealogyOcrColumnLayouts(columns).map((layout) => layout.heading).toList();

/// Magnify only the top of a vertical column, where the person marker appears.
Uint8List genealogyOcrNameCrop(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) throw const FormatException('열 이미지를 해독할 수 없습니다.');
  final height = (12 + (image.width - 24) * 4).clamp(1, image.height);
  final crop = img.copyCrop(image, x: 0, y: 0, width: image.width, height: height);
  final enlarged = img.copyResize(crop, width: crop.width * 2,
      interpolation: img.Interpolation.linear);
  return Uint8List.fromList(img.encodePng(enlarged));
}

typedef _Glyph = ({int top, int bottom, int left, int right});

/// Large heading glyphs at the top of a column (marker plus name).
/// Smaller printed Korean readings are excluded by relative glyph height.
List<img.Image>? _headingGlyphs(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) throw const FormatException('열 이미지를 해독할 수 없습니다.');
  if (image.width <= 24 || image.height <= 24) return null;
  final runs = <_Glyph>[];
  final gap = (image.height * .008).round().clamp(2, 5);
  int? top;
  var last = 0;
  var left = image.width;
  var right = 0;
  void finish() {
    if (top != null && last - top! + 1 >= 6 &&
        last - top! + 1 <= image.height * .5) {
      runs.add((top: top!, bottom: last, left: left, right: right));
    }
    top = null;
    left = image.width;
    right = 0;
  }
  for (var y = 12; y < image.height - 12; y++) {
    var count = 0;
    var rowLeft = image.width;
    var rowRight = 0;
    for (var x = 12; x < image.width - 12; x++) {
      if (img.getLuminance(image.getPixel(x, y)) >= 180) continue;
      count++;
      if (x < rowLeft) rowLeft = x;
      if (x > rowRight) rowRight = x;
    }
    if (count < 2) continue;
    if (top != null && y - last > gap + 1) finish();
    top ??= y;
    last = y;
    if (rowLeft < left) left = rowLeft;
    if (rowRight > right) right = rowRight;
  }
  finish();
  _joinStackedParts(runs);
  if (runs.length < 2) return null;
  final largest = runs.fold<int>(0, (value, run) {
    final height = run.bottom - run.top + 1;
    return height > value ? height : value;
  });
  final selected = <_Glyph>[];
  for (final run in runs) {
    final height = run.bottom - run.top + 1;
    if (height < largest * .65) {
      if (selected.isNotEmpty) break;
      continue;
    }
    final width = run.right - run.left + 1;
    if (width < height * .3 || width > height * 1.7) return null;
    selected.add(run);
    // Marker plus up to four name glyphs; never silently truncate more.
    if (selected.length > 5) return null;
  }
  if (selected.length < 2) return null;
  return [for (final run in selected)
    img.copyCrop(image, x: run.left, y: run.top,
        width: run.right - run.left + 1, height: run.bottom - run.top + 1)];
}

/// A glyph built from stacked parts with a gap between them (吉 = 士 over 口)
/// can come out as two short ink runs. Join two adjacent short runs when,
/// together, they are no taller than the tallest run and about as wide as it:
/// one ordinary glyph. A stacked pair of small printed readings is much
/// narrower and stays apart.
void _joinStackedParts(List<_Glyph> runs) {
  if (runs.length < 3) return;
  var tallest = runs.first;
  for (final run in runs) {
    if (run.bottom - run.top > tallest.bottom - tallest.top) tallest = run;
  }
  final height = tallest.bottom - tallest.top + 1;
  final width = tallest.right - tallest.left + 1;
  for (var i = 0; i + 1 < runs.length; i++) {
    final a = runs[i];
    final b = runs[i + 1];
    final ha = a.bottom - a.top + 1;
    final hb = b.bottom - b.top + 1;
    if (ha >= height * .65 || hb >= height * .65) continue;
    final joined = b.bottom - a.top + 1;
    final left = a.left < b.left ? a.left : b.left;
    final right = a.right > b.right ? a.right : b.right;
    if (joined > height * 1.1 || joined < height * .75 ||
        b.top - a.bottom - 1 > height * .2 ||
        right - left + 1 < width * .7) {
      continue;
    }
    runs[i] = (top: a.top, bottom: b.bottom, left: left, right: right);
    runs.removeAt(i + 1);
  }
}

img.Image _fit64(img.Image glyph) {
  final scale = 64 / (glyph.width > glyph.height ? glyph.width : glyph.height);
  return img.copyResize(glyph,
      width: (glyph.width * scale).round().clamp(1, 64),
      height: (glyph.height * scale).round().clamp(1, 64),
      interpolation: img.Interpolation.linear);
}

/// 글자가 하나뿐인 열에서 그 글자만 잘라 낸다. 글자가 더 있으면 null.
Uint8List? genealogyOcrSingleGlyph(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null || image.width <= 24 || image.height <= 24) return null;
  var left = image.width, right = -1, top = image.height, bottom = -1;
  // 위아래 끝의 구획선은 빼고 찾는다.
  for (var y = 18; y < image.height - 18; y++) {
    for (var x = 12; x < image.width - 12; x++) {
      if (img.getLuminance(image.getPixel(x, y)) >= 150) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  final width = right - left + 1;
  final height = bottom - top + 1;
  if (width < 12 || height < 12 || height > width * 1.5) return null;
  return _stackStrip([img.copyCrop(image, x: left, y: top, width: width, height: height)]);
}

/// Reflow large heading glyphs into one horizontal line without rotating them.
/// This is a second OCR view, never a replacement for the source image.
Uint8List? genealogyOcrNameStrip(Uint8List bytes) {
  final glyphs = _headingGlyphs(bytes);
  return glyphs == null ? null : _stackStrip(glyphs);
}

/// The large heading glyphs after the first one (the 子/女 marker when it is
/// printed large) as one line, with the total glyph count, so a reading of
/// the full strip can be checked against a reading of the name alone.
({Uint8List image, int glyphs})? genealogyOcrNameStripTail(Uint8List bytes) {
  final glyphs = _headingGlyphs(bytes);
  if (glyphs == null || glyphs.length < 3) return null;
  return (image: _stackStrip(glyphs.sublist(1)), glyphs: glyphs.length);
}

Uint8List _stackStrip(List<img.Image> glyphs) {
  final strip = img.Image(width: glyphs.length * 80 + 24, height: 88);
  img.fill(strip, color: img.ColorRgb8(255, 255, 255));
  for (var i = 0; i < glyphs.length; i++) {
    final resized = _fit64(glyphs[i]);
    img.compositeImage(strip, resized,
        dstX: 12 + i * 80 + (64 - resized.width) ~/ 2,
        dstY: 12 + (64 - resized.height) ~/ 2);
  }
  return Uint8List.fromList(img.encodePng(strip));
}

/// The same large heading glyphs restacked as one clean vertical column, for
/// engines with a vertical-text model (web Tesseract chi_tra_vert). Small
/// readings beside the name are left out. A review view, never a replacement.
Uint8List? genealogyOcrNameColumn(Uint8List bytes) {
  final glyphs = _headingGlyphs(bytes);
  return glyphs == null ? null : _stackColumn(glyphs);
}

Uint8List _stackColumn(List<img.Image> glyphs) {
  final column = img.Image(width: 100, height: glyphs.length * 84 + 24);
  img.fill(column, color: img.ColorRgb8(255, 255, 255));
  for (var i = 0; i < glyphs.length; i++) {
    final resized = _fit64(glyphs[i]);
    img.compositeImage(column, resized,
        dstX: 18 + (64 - resized.width) ~/ 2,
        dstY: 12 + i * 84 + 8 + (64 - resized.height) ~/ 2);
  }
  return Uint8List.fromList(img.encodePng(column));
}

/// A heading view that keeps the small marker row (e.g. 「子 四」 printed side by
/// side above the name) as separate glyphs, followed by the large name glyphs.
/// [markers] and [names] give how many glyphs of each kind the view holds, so
/// an OCR reading can be checked glyph for glyph. Review view only.
typedef GenealogyHeadingView = ({Uint8List image, int markers, int names,
    Uint8List? namesImage});

({List<img.Image> markers, List<img.Image> names})? _markedHeadingGlyphs(
    Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) throw const FormatException('열 이미지를 해독할 수 없습니다.');
  if (image.width <= 24 || image.height <= 24) return null;
  bool ink(int x, int y) => img.getLuminance(image.getPixel(x, y)) < 180;
  final runs = <_Glyph>[];
  final gap = (image.height * .008).round().clamp(2, 5);
  int? top;
  var last = 0;
  var left = image.width;
  var right = 0;
  void finish() {
    if (top != null && last - top! + 1 >= 6 &&
        last - top! + 1 <= image.height * .5) {
      runs.add((top: top!, bottom: last, left: left, right: right));
    }
    top = null;
    left = image.width;
    right = 0;
  }
  for (var y = 12; y < image.height - 12; y++) {
    var count = 0;
    var rowLeft = image.width;
    var rowRight = 0;
    for (var x = 12; x < image.width - 12; x++) {
      if (!ink(x, y)) continue;
      count++;
      if (x < rowLeft) rowLeft = x;
      if (x > rowRight) rowRight = x;
    }
    if (count < 2) continue;
    if (top != null && y - last > gap + 1) finish();
    top ??= y;
    last = y;
    if (rowLeft < left) left = rowLeft;
    if (rowRight > right) right = rowRight;
  }
  finish();
  _joinStackedParts(runs);
  if (runs.length < 2) return null;
  final largest = runs.fold<int>(0, (value, run) {
    final height = run.bottom - run.top + 1;
    return height > value ? height : value;
  });
  bool large(_Glyph run) => run.bottom - run.top + 1 >= largest * .65;
  // The marker row must be the first ink at the top, small, and directly
  // followed by the large name glyphs.
  if (large(runs.first) || !large(runs[1])) return null;
  final row = runs.first;
  final rowHeight = row.bottom - row.top + 1;
  if (rowHeight < largest * .3) return null;
  final names = <_Glyph>[];
  for (final run in runs.skip(1)) {
    if (!large(run)) break;
    final height = run.bottom - run.top + 1;
    final width = run.right - run.left + 1;
    if (width < height * .3 || width > height * 1.7) return null;
    names.add(run);
    if (names.length > 4) return null;
  }
  // A printed Korean reading stacked under the name can be as tall as a
  // name glyph but is far narrower; stop at the first such run.
  final widest = names.fold<int>(0, (value, run) {
    final width = run.right - run.left + 1;
    return width > value ? width : value;
  });
  final kept = names.takeWhile((run) => run.right - run.left + 1 >= widest * .6)
      .toList();
  names
    ..clear()
    ..addAll(kept);
  if (names.isEmpty) return null;
  // Han glyphs are roughly square. A much narrower glyph is a fragment, such
  // as a glyph cut by the column boundary, or a small note.
  for (final run in names) {
    if (run.right - run.left + 1 < (run.bottom - run.top + 1) * .75) return null;
  }
  // Split the marker row horizontally into glyphs.
  final markers = <_Glyph>[];
  final xGap = (rowHeight * .15).round().clamp(2, 6);
  int? start;
  var end = 0;
  void close() {
    if (start != null && end - start! + 1 >= 3) {
      var gTop = row.bottom;
      var gBottom = row.top;
      for (var y = row.top; y <= row.bottom; y++) {
        for (var x = start!; x <= end; x++) {
          if (!ink(x, y)) continue;
          if (y < gTop) gTop = y;
          if (y > gBottom) gBottom = y;
          break;
        }
      }
      markers.add((top: gTop, bottom: gBottom, left: start!, right: end));
    }
    start = null;
  }
  for (var x = row.left; x <= row.right; x++) {
    var hit = false;
    for (var y = row.top; y <= row.bottom && !hit; y++) {
      hit = ink(x, y);
    }
    if (!hit) continue;
    if (start != null && x - end > xGap) close();
    start ??= x;
    end = x;
  }
  close();
  if (markers.isEmpty || markers.length > 3) return null;
  for (final glyph in markers) {
    final width = glyph.right - glyph.left + 1;
    // A glyph much wider than the row is tall is a rule line, not a marker.
    if (width > rowHeight * 1.7) return null;
  }
  img.Image crop(_Glyph g) => img.copyCrop(image, x: g.left, y: g.top,
      width: g.right - g.left + 1, height: g.bottom - g.top + 1);
  return (markers: markers.map(crop).toList(), names: names.map(crop).toList());
}

/// Marker-row glyphs then name glyphs, stacked as one vertical column.
GenealogyHeadingView? genealogyOcrHeadingColumn(Uint8List bytes) {
  final parts = _markedHeadingGlyphs(bytes);
  if (parts == null) return null;
  return (image: _stackColumn([...parts.markers, ...parts.names]),
      markers: parts.markers.length, names: parts.names.length,
      namesImage: parts.names.length < 2 ? null : _stackColumn(parts.names));
}

/// The same glyphs laid out as one horizontal line, for ML Kit.
GenealogyHeadingView? genealogyOcrHeadingStrip(Uint8List bytes) {
  final parts = _markedHeadingGlyphs(bytes);
  if (parts == null) return null;
  return (image: _stackStrip([...parts.markers, ...parts.names]),
      markers: parts.markers.length, names: parts.names.length,
      namesImage: parts.names.length < 2 ? null : _stackStrip(parts.names));
}
