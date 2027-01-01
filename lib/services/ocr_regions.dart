import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

import 'page_flatten.dart';

/// 가로 구획선으로 나누어 다른 세대의 열이 서로 섞이지 않게 한다.
/// shortcut: 직선 구획이 없는 문서는 전체 이미지 OCR과 수동 영역 선택을 사용한다.
List<Uint8List> genealogyOcrRegions(Uint8List bytes) =>
    genealogyOcrRows(bytes).map((row) => row.body).toList();

/// 누렇게 바랜 종이는 바탕까지 글자로 잡혀 구획선을 찾지 못한다. 가장 흔한 밝기를
/// 종이로 보고, 어두운 종이일 때만 종이 색이 흰색이 되도록 밝기를 고르게 올린다.
bool _whitenPaper(img.Image image) {
  final counts = List<int>.filled(256, 0);
  for (final pixel in image) {
    counts[img.getLuminance(pixel).round().clamp(0, 255)]++;
  }
  var paper = 255;
  for (var level = 120; level < 256; level++) {
    if (counts[level] > counts[paper]) paper = level;
  }
  if (paper >= 228) return false;
  var red = 0.0, green = 0.0, blue = 0.0;
  var count = 0;
  for (final pixel in image) {
    if ((img.getLuminance(pixel) - paper).abs() > 6) continue;
    red += pixel.r;
    green += pixel.g;
    blue += pixel.b;
    count++;
  }
  if (count == 0 || red == 0 || green == 0 || blue == 0) return false;
  num lift(num value, double sum) => (value * 250 * count / sum).clamp(0, 255);
  for (final pixel in image) {
    pixel.setRgb(lift(pixel.r, red), lift(pixel.g, green), lift(pixel.b, blue));
  }
  return true;
}

/// [area]는 이 구획 본문이 원본 사진에서 차지하는 자리를 되짚는 값이다.
typedef GenealogyOcrRow = ({Uint8List body, Uint8List? generationMargin, OcrRowArea area});

/// 구획 본문 안의 자리(0~1)를 원본 사진의 자리(0~1)로 옮긴다.
class OcrRowArea {
  const OcrRowArea(this._box, this._map);
  final List<double> _box;
  final PageMap? _map;

  /// 구획 폭의 [left]~[right]를 차지하는 열의 자리: 왼쪽, 위, 오른쪽, 아래.
  List<double> columns(double left, double right) {
    final width = _box[2] - _box[0];
    final box = [_box[0] + left * width, _box[1], _box[0] + right * width, _box[3]];
    return _map?.boxToSource(box) ?? box;
  }
}

List<GenealogyOcrRow> genealogyOcrRows(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('이미지를 해독할 수 없습니다.');
  final flat = flattenGenealogyPageWithMap(img.bakeOrientation(decoded));
  final image = flat.image;
  final yellowed = _whitenPaper(image);
  var left = (image.width * .08).round();
  final right = (image.width * .94).round();
  // 한 쪽을 세로로 길게 잘라 낸 사진에서는 높이로만 정하면 글자 한 줄을 넘는다.
  final page = image.height < image.width * 1.6 ? image.height : image.width * 1.6;
  final tolerance = (page * .005).round().clamp(2, 20);
  // [from]~[to] 사이에서 글자 줄이 아니라 끝까지 이어진 가로선의 가운데 높이.
  List<int> rules(int from, int to) {
    final found = <int>[];
    int? ruleStart;
    var ruleEnd = 0;
    for (var y = from; y < to; y++) {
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
          found.add((ruleStart + ruleEnd) ~/ 2);
          ruleStart = null;
        }
        ruleStart ??= y;
        ruleEnd = y;
      }
    }
    if (ruleStart != null) found.add((ruleStart + ruleEnd) ~/ 2);
    return found;
  }
  final upper = (image.height * .03).round(), lower = (image.height * .98).ceil();
  final rows = rules(upper, lower);
  if (rows.length >= 2) {
    // 여백 없이 자른 사진은 맨 위·아래 테두리가 사진 끝에 붙는다. 그 사이가 다른
    // 세대 칸만큼 넓을 때만 첫 칸·끝 칸으로 본다.
    final heights = [for (var i = 1; i < rows.length; i++) rows[i] - rows[i - 1]]..sort();
    final usual = heights[heights.length ~/ 2];
    bool fits(int height) => height >= usual * .6 && height <= usual * 1.7;
    final above = rules(0, upper), below = rules(lower, image.height);
    final cutAbove = above.isNotEmpty && fits(rows.first - above.last);
    final cutBelow = below.isNotEmpty && fits(below.first - rows.last);
    if (cutAbove) rows.insert(0, above.last);
    if (cutBelow) rows.add(below.first);
    // 위아래에 여백이 없으면 왼쪽도 글자까지 바짝 잘린 사진이다.
    if (cutAbove && cutBelow) left = 0;
  }
  if (rows.length < 3 || rows.length > 16) return [];
  // 구획선은 원본에서 찾았다. 붉은 구획선을 쓰는 족보도 있기 때문이다.
  // 바랜 종이는 얼룩에도 붉은 기가 있어 더 뚜렷한 색만 해설로 본다.
  _eraseColouredNotes(image, yellowed ? 40 : 20);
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
      area: OcrRowArea([left / image.width, top / image.height,
          right / image.width, (top + height) / image.height], flat.map),
    ));
  }
  return regions;
}

/// 해설을 붙인 족보 쪽에서 빨강·보라로 덧그린 테두리·화살표·설명 글을 지운다.
///
/// 색 글자만으로는 지우지 않는다. 검은 글자를 둘러싼 색 테두리가 둘 이상 있고 색
/// 잉크가 검은 잉크보다 적을 때만 해설이 붙은 쪽으로 본다. 파란 글자로 이름을 찍은
/// 족보가 있으므로 파랑은 건드리지 않는다. 인식용 사본만 바꾸고 원본은 그대로 둔다.
void _eraseColouredNotes(img.Image image, int redness) {
  final width = image.width, height = image.height;
  final marked = Uint8List(width * height);
  final dark = Uint8List(width * height);
  var coloured = 0, black = 0;
  for (final pixel in image) {
    final at = pixel.y * width + pixel.x;
    if (pixel.r - pixel.g > redness && pixel.r >= pixel.b - 40) {
      marked[at] = 1;
      coloured++;
    } else if (img.getLuminance(pixel) < 130) {
      dark[at] = 1;
      black++;
    }
  }
  if (coloured == 0 || coloured > black ||
      !_hasColouredNotes(marked, dark, width, height)) {
    return;
  }
  for (final pixel in image) {
    final x = pixel.x, y = pixel.y;
    // 번진 가장자리도 지우되 바로 옆의 검은 획은 남긴다.
    if (marked[y * width + x] == 1 ||
        pixel.r - pixel.g > redness * .4 && _near(marked, width, height, x, y)) {
      pixel.setRgb(255, 255, 255);
    }
  }
}

bool _near(Uint8List marked, int width, int height, int x, int y) {
  for (var ny = y - 1; ny <= y + 1; ny++) {
    if (ny < 0 || ny >= height) continue;
    for (var nx = x - 1; nx <= x + 1; nx++) {
      if (nx >= 0 && nx < width && marked[ny * width + nx] == 1) return true;
    }
  }
  return false;
}

/// 검은 글자를 에워싼 색 테두리가 둘 이상이거나, ①②처럼 크기가 비슷한 동그라미가
/// 넷 이상이면 해설이다. 도장 하나나 색 글자는 어느 쪽에도 들지 않는다.
bool _hasColouredNotes(Uint8List marked, Uint8List dark, int width, int height) {
  // 옅은 사진에서는 가는 선이 한두 점씩 끊긴다.
  final joined = Uint8List(marked.length);
  for (var at = 0; at < marked.length; at++) {
    if (_near(marked, width, height, at % width, at ~/ width)) joined[at] = 1;
  }
  final seen = Uint8List(marked.length);
  final queue = <int>[];
  final smallest = width * .03;
  var frames = 0;
  final circles = <int>[];
  for (var from = 0; from < joined.length; from++) {
    if (joined[from] == 0 || seen[from] == 1) continue;
    queue
      ..clear()
      ..add(from);
    seen[from] = 1;
    var left = width, right = 0, top = height, bottom = 0;
    for (var at = 0; at < queue.length; at++) {
      final x = queue[at] % width, y = queue[at] ~/ width;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
      for (final (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]) {
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
        final next = ny * width + nx;
        if (joined[next] == 1 && seen[next] == 0) {
          seen[next] = 1;
          queue.add(next);
        }
      }
    }
    final boxWidth = right - left + 1, boxHeight = bottom - top + 1;
    if (boxWidth < smallest || boxHeight < smallest) continue;
    var inside = 0, letters = 0;
    final marginX = boxWidth ~/ 5, marginY = boxHeight ~/ 5;
    for (var y = top + marginY; y <= bottom - marginY; y++) {
      for (var x = left + marginX; x <= right - marginX; x++) {
        inside += marked[y * width + x];
        letters += dark[y * width + x];
      }
    }
    final area = (boxWidth - marginX * 2) * (boxHeight - marginY * 2);
    final band = (boxWidth < boxHeight ? boxWidth : boxHeight) * .12;
    double side(int length, int Function(int along, int depth) point) {
      var covered = 0;
      for (var along = 0; along < length; along++) {
        for (var depth = 0; depth <= band; depth++) {
          if (joined[point(along, depth)] == 1) {
            covered++;
            break;
          }
        }
      }
      return covered / length;
    }
    if (side(boxWidth, (x, d) => (top + d) * width + left + x) > .6 &&
        side(boxWidth, (x, d) => (bottom - d) * width + left + x) > .6 &&
        side(boxHeight, (y, d) => (top + y) * width + left + d) > .6 &&
        side(boxHeight, (y, d) => (top + y) * width + right - d) > .6) {
      if (inside <= area * .05 && letters >= area * .04) {
        frames++;
      } else if (boxWidth < width * .2 && boxHeight >= boxWidth * .8 &&
          boxHeight <= boxWidth * 1.25 &&
          // 동그라미는 네 귀퉁이가 비어 있다. 國·四 같은 색 글자는 차 있다.
          [top * width + left, top * width + right,
            bottom * width + left, bottom * width + right]
              .every((corner) => joined[corner] == 0)) {
        circles.add(boxWidth);
      }
    }
  }
  circles.sort();
  return frames >= 2 || circles.length >= 4 &&
      circles[circles.length - 1 - circles.length ~/ 4] <= circles[circles.length ~/ 4] * 1.3;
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
  final label = _closeUpLabel(resized);
  if (label == null) return null;
  return Uint8List.fromList(img.encodePng(img.copyExpandCanvas(label,
      newWidth: label.width + 32, newHeight: label.height + 32,
      position: img.ExpandCanvasPosition.center,
      backgroundColor: img.ColorRgb8(255, 255, 255))));
}

/// 여백에 띄엄띄엄 찍힌 세대 표시를 붙여 한 낱말로 읽히게 한다.
///
/// 비어 있거나, 책 바깥 바닥이 함께 찍혀 검은 면이 넓으면 표시가 없는 것으로 본다.
img.Image? _closeUpLabel(img.Image margin) {
  bool ink(int x, int y) => img.getLuminance(margin.getPixel(x, y)) < 128;
  // 본문 쪽에서 처음 나오는 글줄만 쓴다. 그 바깥은 책 가장자리나 바닥의 그늘이다.
  final least = (margin.height * .03).round();
  final gap = (margin.height * .012).round();
  var left = -1, right = -1;
  for (var x = 0; x < margin.width; x++) {
    var any = false;
    for (var y = 0; y < margin.height && !any; y++) {
      any = ink(x, y);
    }
    if (any) {
      if (left < 0) left = x;
      right = x;
    } else if (left >= 0 && x - right > gap) {
      if (right - left + 1 >= least) break;
      left = right = -1;
    }
  }
  if (left < 0 || right - left + 1 < least) return null;
  var dark = 0;
  final rows = List<bool>.filled(margin.height, false);
  for (var y = 0; y < margin.height; y++) {
    for (var x = left; x <= right; x++) {
      if (!ink(x, y)) continue;
      dark++;
      rows[y] = true;
    }
  }
  if (dark > (right - left + 1) * margin.height * .4) return null;
  final width = right - left + 1;
  final most = (width * .25).round().clamp(4, 200);
  final kept = <int>[];
  var blank = most;
  for (var y = 0; y < margin.height; y++) {
    blank = rows[y] ? 0 : blank + 1;
    if (blank <= most) kept.add(y);
  }
  final label = img.Image(width: width, height: kept.length);
  for (var y = 0; y < kept.length; y++) {
    for (var x = 0; x < width; x++) {
      final value = ink(left + x, kept[y]) ? 0 : 255;
      label.setPixelRgb(x, y, value, value, value);
    }
  }
  return label;
}

/// 구획의 흰 세로 간격으로 열을 나누고 테두리 바깥의 글자는 분리한다.
List<Uint8List> genealogyOcrColumns(Uint8List bytes) => genealogyOcrColumnCuts(bytes).images;

/// 열 그림과 함께 구획 폭에서 차지하는 범위(0~1)를 돌려준다.
({List<Uint8List> images, List<(double, double)> spans}) genealogyOcrColumnCuts(Uint8List bytes) {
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
  _splitSmallReadings(image, spans);
  _joinCrossedGaps(image, spans);
  if (spans.length < 2 || spans.length > 80) return (images: [], spans: []);
  final columns = <Uint8List>[];
  final places = <(double, double)>[];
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
    places.add((left / image.width, (columnRight + 1) / image.width));
    columns.add(Uint8List.fromList(img.encodePng(img.copyExpandCanvas(crop,
        newWidth: crop.width + 24, newHeight: crop.height + 24,
        position: img.ExpandCanvasPosition.center,
        backgroundColor: img.ColorRgb8(255, 255, 255)))));
  }
  return (images: columns, spans: places);
}


/// 글자가 몇 자뿐인 열은 획이 드문 자리에서 둘셋으로 갈라진다(子의 가로획만 지나는 곳).
///
/// 획이 틈을 끊김 없이 건너고, 건너는 글자가 열 폭만큼 크며, 합친 폭이 그 칸의 다른
/// 열과 비슷할 때만 다시 묶는다. 나란한 작은 글 두 줄은 글자가 폭의 절반이라 묶이지 않는다.
void _joinCrossedGaps(img.Image image, List<(int, int)> spans) {
  if (spans.length < 3) return;
  bool ink(int x, int y) => img.getLuminance(image.getPixel(x, y)) < 180;
  final widest = spans.fold<int>(0, (value, span) =>
      math.max(value, span.$2 - span.$1 + 1));
  final top = (image.height * .03).ceil(), bottom = (image.height * .97).floor();
  // 가는 획은 작은 사진에서 옅어지므로 이어짐은 조금 밝은 잉크까지 본다.
  bool faint(int x, int y) => img.getLuminance(image.getPixel(x, y)) < 210;
  // 왼쪽 열 끝에서 오른쪽 열 처음까지 이어진 획이 닿는 높이들.
  List<int> crossing((int, int) left, (int, int) right) {
    if (right.$1 - left.$2 > widest * .3) return const [];
    var reached = [for (var y = top; y < bottom; y++) if (faint(left.$2, y)) y];
    for (var x = left.$2 + 1; x <= right.$1 && reached.isNotEmpty; x++) {
      reached = {for (final y in reached)
        for (final next in [y - 1, y, y + 1])
          if (next >= top && next < bottom && faint(x, next)) next}.toList();
    }
    return reached;
  }
  // 합친 열에서 폭만큼 큰 글자가 차지하는 높이 범위들.
  List<(int, int)> largeGlyphs(int left, int right) {
    final width = right - left + 1;
    final found = <(int, int)>[];
    int? start;
    for (var y = top; y <= bottom; y++) {
      var count = 0;
      for (var x = left; y < bottom && x <= right && count < 2; x++) {
        if (ink(x, y)) count++;
      }
      if (count >= 2) {
        start ??= y;
      } else if (start != null) {
        if (y - start >= width * .75 && y - start <= width * 1.25) found.add((start, y - 1));
        start = null;
      }
    }
    return found;
  }
  // 한자마다 옆에 음을 단 칸에서는 음과 한자가 닿기도 하므로 묶지 않는다.
  final bands = [for (final span in spans) _bands(image, span.$1, span.$2)];
  var readings = 0;
  for (var i = 0; i + 1 < spans.length; i++) {
    if (bands[i].length > 5 && bands[i + 1].length > 3 &&
        _besideGlyphs(bands[i], bands[i + 1])) {
      readings++;
    }
  }
  if (readings >= 3) return;
  for (var i = 0; i + 1 < spans.length; i++) {
    for (var j = math.min(i + 3, spans.length - 1); j > i; j--) {
      final left = spans[i].$1, right = spans[j].$2;
      final width = right - left + 1;
      if (width > widest * 1.15 || width < widest * .7) continue;
      final crossed = [for (var k = i; k < j; k++) crossing(spans[k], spans[k + 1])];
      if (crossed.any((heights) => heights.isEmpty)) continue;
      // 한자 옆에 한글 음을 단 열도 한두 군데는 획이 닿는다. 큰 글자의 절반은 건너야 한다.
      final glyphs = largeGlyphs(left, right);
      if (glyphs.isEmpty || !crossed.every((heights) => glyphs.where((glyph) =>
          heights.any((y) => y >= glyph.$1 && y <= glyph.$2)).length * 2 >= glyphs.length)) {
        continue;
      }
      spans[i] = (left, right);
      spans.removeRange(i + 1, j + 1);
      break;
    }
  }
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
        if (small >= largest * .7) large = true;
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

typedef _Band = ({int top, int bottom, int left, int right});

/// [from]~[to] 사이의 잉크가 이어진 가로 띠. 글자 하나이거나 그 조각이다.
List<_Band> _bands(img.Image image, int from, int to, {int margin = 0}) {
  final output = <_Band>[];
  int? top;
  var last = 0, left = to, right = from;
  void finish() {
    if (top != null) {
      output.add((top: top!, bottom: last, left: left, right: right));
    }
    top = null;
    left = to;
    right = from;
  }
  for (var y = margin; y < image.height - margin; y++) {
    var found = false;
    for (var x = from; x <= to; x++) {
      if (img.getLuminance(image.getPixel(x, y)) >= 180) continue;
      found = true;
      if (x < left) left = x;
      if (x > right) right = x;
    }
    if (!found) {
      finish();
      continue;
    }
    top ??= y;
    last = y;
  }
  finish();
  // 한두 점짜리 얼룩은 글자가 아니다.
  return output.where((band) => band.bottom - band.top >= 2 ||
      band.right - band.left >= 6).toList();
}

/// 한자마다 오른쪽에 작은 한글 음을 단 족보에서는 음이 한자에 붙어 한 열로 묶인다.
/// 왼쪽은 온전한 한자 폭이고 오른쪽은 더 작으며, 그 사이의 틈이 열 전체에 걸쳐
/// 이어질 때만 둘로 나눈다. 明·洲처럼 좌우로 나뉜 글자는 왼쪽이 글자 높이보다 훨씬
/// 좁으므로 나누지 않는다.
void _splitSmallReadings(img.Image image, List<(int, int)> spans) {
  final top = (image.height * .03).ceil();
  final bottom = (image.height * .97).floor();
  for (var i = spans.length - 1; i >= 0; i--) {
    final (start, end) = spans[i];
    final width = end - start + 1;
    if (width < 24) continue;
    final ink = List<int>.filled(width, 0);
    var rows = 0;
    for (var y = top; y < bottom; y++) {
      var found = false;
      for (var x = 0; x < width; x++) {
        if (img.getLuminance(image.getPixel(start + x, y)) < 180) {
          ink[x]++;
          found = true;
        }
      }
      if (found) rows++;
    }
    // 가장 넓게 비어 있는 틈의 한가운데에서 자른다.
    int? cut;
    var clearest = double.infinity;
    for (var x = (width * .5).ceil(); x < width * .78; x++) {
      final cost = ink[x - 1] * .5 + ink[x] + (x + 1 < width ? ink[x + 1] * .5 : 0);
      if (cost < clearest) {
        clearest = cost;
        cut = x;
      }
    }
    if (cut == null || ink[cut] > rows * .14) continue;
    final split = start + cut;
    final body = _bands(image, start, split - 1);
    final small = _bands(image, split + 1, end);
    if (body.length < 2 || small.length < 2 || !_besideGlyphs(body, small)) continue;
    spans[i] = (start, split - 1);
    spans.insert(i + 1, (split + 1, end));
  }
}

/// [small]이 [body]의 글자마다 옆에 작게 단 줄의 모양인가.
bool _besideGlyphs(List<_Band> body, List<_Band> small) {
  int span(List<_Band> bands) {
    var left = bands.first.left, right = bands.first.right;
    for (final band in bands) {
      if (band.left < left) left = band.left;
      if (band.right > right) right = band.right;
    }
    return right - left + 1;
  }
  int rows(List<_Band> bands) => bands.fold(0, (sum, band) =>
      sum + band.bottom - band.top + 1);
  final wide = span(body), narrow = span(small);
  if (narrow < wide * .25 || narrow > wide * .85) return false;
  final heights = [for (final band in body)
    if (band.bottom - band.top + 1 > wide * .5) band.bottom - band.top + 1]..sort();
  if (heights.isEmpty || heights[heights.length * 2 ~/ 5] > wide * 1.35) return false;
  if (rows(small) > rows(body) * .95) return false;
  final slack = wide * .15;
  final beside = small.where((band) {
    final middle = (band.top + band.bottom) / 2;
    return body.any((glyph) =>
        middle >= glyph.top - slack && middle <= glyph.bottom + slack);
  }).length;
  return beside >= small.length * .8;
}

/// 같은 구획에서 자른 두 열 가운데 [small]이 바로 왼쪽 [body]의 음을 작게 단 줄처럼
/// 놓였는가. 모양만 보므로 본문에서 빼려면 읽은 글자도 한글인지 함께 확인해야 한다.
bool genealogyOcrIsBeside(({Uint8List small, Uint8List body}) columns) {
  final small = img.decodeImage(columns.small);
  final body = img.decodeImage(columns.body);
  if (small == null || body == null || small.width <= 26 || body.width <= 26 ||
      small.height != body.height) {
    return false;
  }
  List<_Band> bands(img.Image image) =>
      _bands(image, 12, image.width - 13, margin: 20);
  final first = bands(small), second = bands(body);
  return first.isNotEmpty && second.isNotEmpty && _besideGlyphs(second, first);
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
///
/// [fromTop]이면 맨 위에서 건너뛴 작은 글자가 있을 때 null이다. 그때는 표시(女 등)가
/// 이름보다 작게 찍혀 글자 수에 들지 않는다.
List<img.Image>? _headingGlyphs(Uint8List bytes, {bool fromTop = false}) {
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
      if (fromTop) return null;
      continue;
    }
    final width = run.right - run.left + 1;
    // 이름 글자끼리보다 훨씬 멀리 떨어진 글자는 쪽 표시(見下 六三七) 같은 딴 줄이다.
    if (selected.length >= 2) {
      final gapBelow = run.top - selected.last.bottom;
      final gapWithin = selected.last.top - selected[selected.length - 2].bottom;
      // 李　集처럼 이름을 벌려 적은 것과는 두 줄로 나란한지로 가린다.
      if (gapBelow > largest * .6 && gapBelow > gapWithin * 1.5 &&
          _twoColumns(image, run)) {
        break;
      }
    }
    // 위아래로 붙은 작은 한글 음은 이름 글자만큼 높아도 폭이 훨씬 좁다.
    if (selected.length >= 2 && width < height * .6 &&
        width < selected.fold<int>(0, (widest, glyph) =>
            glyph.right - glyph.left + 1 > widest
                ? glyph.right - glyph.left + 1 : widest) * .55) {
      break;
    }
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

/// 덩어리 한가운데가 위에서 아래까지 비어, 작은 글 두 줄이 나란한 모양인지.
bool _twoColumns(img.Image image, _Glyph run) {
  final width = run.right - run.left + 1;
  final most = (run.bottom - run.top + 1) * .02;
  int inkAt(int x) {
    var ink = 0;
    for (var y = run.top; y <= run.bottom; y++) {
      if (img.getLuminance(image.getPixel(x, y)) < 180) ink++;
    }
    return ink;
  }
  for (var x = run.left + (width * .3).round(); x < run.left + width * .7; x++) {
    if (inkAt(x) <= most && inkAt(x + 1) <= most) return true;
  }
  return false;
}

/// A glyph built from stacked parts with a gap between them (吉 = 士 over 口)
/// can come out as two short ink runs. Join two adjacent short runs when,
/// together, they are no taller than the tallest run and about as wide as it:
/// one ordinary glyph. A stacked pair of small printed readings is much
/// narrower and stays apart.
void _joinStackedParts(List<_Glyph> runs) {
  _joinStrokes(runs);
  if (runs.length < 3) return;
  _Glyph tallestOf(Iterable<_Glyph> glyphs) => glyphs.reduce((a, b) =>
      b.bottom - b.top > a.bottom - a.top ? b : a);
  final overall = tallestOf(runs);
  for (var i = 0; i + 1 < runs.length; i++) {
    // 이름 아래의 두 줄 주석은 한 덩어리로 붙어 이름 글자보다 높을 수 있다. 앞에 이미
    // 이름 글자가 있으면 그것을 기준으로 삼는다.
    final reference = i >= 2 ? tallestOf(runs.take(i)) : overall;
    final height = reference.bottom - reference.top + 1;
    final width = reference.right - reference.left + 1;
    final a = runs[i];
    final b = runs[i + 1];
    final ha = a.bottom - a.top + 1;
    final hb = b.bottom - b.top + 1;
    // 煦처럼 윗부분만으로도 꽤 높은 글자가 있다. 한쪽이라도 온전한 글자 높이면 둔다.
    final (small, big) = ha < hb ? (ha, hb) : (hb, ha);
    if (small >= height * .65 || small < height * .2 || big >= height * .8) continue;
    final joined = b.bottom - a.top + 1;
    final left = a.left < b.left ? a.left : b.left;
    final right = a.right > b.right ? a.right : b.right;
    // 한자는 거의 네모꼴이다. 위아래로 놓인 작은 두 글자는 묶으면 길쭉해진다.
    if (joined > (right - left + 1) * 1.3) continue;
    if (joined > height * 1.25 || joined < height * .75 ||
        b.top - a.bottom - 1 > height * .2 ||
        right - left + 1 < width * .7) {
      continue;
    }
    runs[i] = (top: a.top, bottom: b.bottom, left: left, right: right);
    runs.removeAt(i + 1);
  }
}

/// 이름에 든 二·三은 떨어진 가로획이다. 납작하고 넓은 획이 고르게 이어질 때만 묶고,
/// 큰 글자와 같은 크기로 다루도록 위아래로 여백을 준다.
void _joinStrokes(List<_Glyph> runs) {
  if (runs.length < 2) return;
  var largest = 0, widest = 0;
  for (final run in runs) {
    final height = run.bottom - run.top + 1, width = run.right - run.left + 1;
    if (height > largest) largest = height;
    if (width > widest) widest = width;
  }
  bool stroke(_Glyph run) {
    final height = run.bottom - run.top + 1, width = run.right - run.left + 1;
    return height <= largest * .3 && width >= widest * .4 && width >= height * 1.8;
  }
  for (var i = 0; i < runs.length; i++) {
    var end = i;
    while (end < runs.length && end - i < 3 && stroke(runs[end]) &&
        (end == i || runs[end].top - runs[end - 1].bottom <= largest * .4)) {
      end++;
    }
    if (end - i < 2) continue;
    var joined = runs[i];
    for (final run in runs.sublist(i, end)) {
      joined = (top: joined.top, bottom: run.bottom,
          left: run.left < joined.left ? run.left : joined.left,
          right: run.right > joined.right ? run.right : joined.right);
    }
    final height = joined.bottom - joined.top + 1;
    if (height > largest * 1.1 || joined.right - joined.left + 1 < widest * .6) continue;
    final spare = ((largest * .75).ceil() - height).clamp(0, largest);
    final above = i == 0 ? 0 : runs[i - 1].bottom + 1;
    runs[i] = (top: (joined.top - spare ~/ 2).clamp(above, joined.top),
        bottom: joined.bottom + spare - spare ~/ 2,
        left: joined.left, right: joined.right);
    runs.removeRange(i + 1, end);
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

/// 이름 아래에 두 줄로 나란히 적은 작은 글(자·호, 見三之十三)이 있으면 그 앞의 표시와
/// 이름이 차지하는 글자 수. 그런 글이 없으면 null이다.
int? genealogyOcrNoteStart(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  final note = image == null ? null : _noteBelowName(image);
  return note == null || note.split == null ? null : note.glyphs;
}

/// 이름 아래에 작게 적은 글을 이름과 떼어 따로 읽을 수 있게 나눈 보기.
/// [head]는 표시와 이름, [notes]는 오른쪽 줄부터 늘어놓은 작은 글이다. 系子처럼 표시를
/// 나란히 적었으면 [marker]에 오른쪽 글자부터 따로 담고 [head]에는 이름만 남긴다.
typedef GenealogyNoteViews = ({
  Uint8List head, int glyphs, List<Uint8List> marker, List<Uint8List> notes,
});

GenealogyNoteViews? genealogyOcrNoteViews(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  final note = image == null ? null : _noteBelowName(image, single: true);
  if (image == null || note == null) return null;
  // 먹이 있는 곳만 남기고 둘레에 흰 여백을 둔다.
  Uint8List? crop(int left, int top, int right, int bottom) {
    var l = right, r = left - 1, t = bottom, b = top - 1;
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        if (img.getLuminance(image.getPixel(x, y)) >= 180) continue;
        if (x < l) l = x;
        if (x > r) r = x;
        if (y < t) t = y;
        if (y > b) b = y;
      }
    }
    if (r - l < 3 || b - t < 3) return null;
    final view = img.Image(width: r - l + 25, height: b - t + 25);
    img.fill(view, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(view,
        img.copyCrop(image, x: l, y: t, width: r - l + 1, height: b - t + 1),
        dstX: 12, dstY: 12);
    return Uint8List.fromList(img.encodePng(view));
  }

  final right = image.width - 15;
  final pair = note.pair;
  final head = crop(14, pair == null ? note.top : note.nameTop, right, note.nameBottom);
  final marker = pair == null ? <Uint8List?>[] : [
    crop(pair, note.top, right, note.markerBottom),
    crop(14, note.top, pair, note.markerBottom),
  ];
  final split = note.split;
  final notes = split == null ? [crop(14, note.noteTop, right, note.noteBottom)] : [
    crop(split, note.noteTop, right, note.noteBottom),
    crop(14, note.noteTop, split, note.noteBottom),
  ];
  if (head == null || marker.contains(null) || notes.contains(null)) return null;
  return (
    head: head,
    glyphs: note.glyphs - marker.length,
    marker: marker.cast<Uint8List>(),
    notes: notes.cast<Uint8List>(),
  );
}

/// 이름 아래 작은 글의 자리. [single]이면 한 줄로만 적은 좁은 글도 찾으며 그때
/// split은 null이다.
({int glyphs, int top, int markerBottom, int nameTop, int nameBottom,
    int noteTop, int noteBottom, int? split, int? pair})? _noteBelowName(
    img.Image image, {bool single = false}) {
  if (image.width <= 48 || image.height <= 48) return null;
  final width = image.width - 24;
  bool dark(int x, int y) => img.getLuminance(image.getPixel(x, y)) < 180;
  // 위아래로 이어진 먹 덩어리.
  final runs = <({int top, int bottom})>[];
  int? top;
  var last = 0;
  for (var y = 14; y < image.height - 14; y++) {
    var ink = 0;
    for (var x = 14; x < image.width - 14; x++) {
      if (dark(x, y)) ink++;
    }
    if (ink < 2) continue;
    if (top != null && y - last > 4) {
      if (last - top >= 5) runs.add((top: top, bottom: last));
      top = null;
    }
    top ??= y;
    last = y;
  }
  if (top != null && last - top >= 5) runs.add((top: top, bottom: last));
  if (runs.length < 3) return null;
  int height(({int top, int bottom}) run) => run.bottom - run.top + 1;
  final largest = runs.map(height).reduce((a, b) => a > b ? a : b);
  List<int> inkAcross(int from, int to) {
    final columns = List<int>.filled(image.width, 0);
    for (var x = 14; x < image.width - 14; x++) {
      for (var y = from; y <= to; y++) {
        if (dark(x, y)) columns[x]++;
      }
    }
    return columns;
  }

  // 한가운데가 세로로 비어 있고 양쪽에 모두 글자가 있으면 그 빈 곳의 가로 자리.
  int? twoAcross(int from, int to) {
    final columns = inkAcross(from, to);
    final most = (to - from + 1) * .02;
    for (var x = 12 + (width * .35).round(); x < 12 + width * .65; x++) {
      if (columns[x] > most || columns[x + 1] > most) continue;
      int inked(int a, int b) =>
          columns.sublist(a, b).where((count) => count > most).length;
      if (inked(14, x) >= width * .22 &&
          inked(x + 2, image.width - 14) >= width * .22) {
        var end = x + 1;
        while (end + 1 < image.width - 14 && columns[end + 1] <= most) {
          end++;
        }
        return (x + end) ~/ 2;
      }
    }
    return null;
  }
  var at = runs.length;
  while (at > 0 && height(runs[at - 1]) < largest * .65) {
    at--;
  }
  // 표시와 이름이 앞에 있고, 뒤의 작은 글이 두 글자 높이는 되어야 한다.
  if (at < 2 || at > 5 || at == runs.length ||
      runs.last.bottom - runs[at].top < largest * .8) {
    return null;
  }
  final split = twoAcross(runs[at].top, runs.last.bottom);
  if (split == null) {
    if (!single) return null;
    final inked = inkAcross(runs[at].top, runs.last.bottom);
    final first = inked.indexWhere((count) => count > 0);
    final last = inked.lastIndexWhere((count) => count > 0);
    if (last - first + 1 > width * .62) return null;
  }
  for (final run in runs.sublist(1, at)) {
    if (height(run) < largest * .65) return null;
  }
  // 系子는 두 글자를 나란히 적는다.
  final pair = height(runs.first) < largest * .65
      ? twoAcross(runs.first.top, runs.first.bottom) : null;
  return (
    glyphs: at + (pair == null ? 0 : 1),
    top: runs.first.top, markerBottom: runs.first.bottom,
    nameTop: runs[1].top, nameBottom: runs[at - 1].bottom,
    noteTop: runs[at].top, noteBottom: runs.last.bottom,
    split: split, pair: pair,
  );
}

/// 표제 열 맨 위의 표시와 이름이 차지하는 글자 수. 알 수 없으면 null이다.
int? genealogyOcrHeadingLength(Uint8List bytes) {
  final marked = _markedHeadingGlyphs(bytes);
  if (marked != null) return marked.markers.length + marked.names.length;
  return _headingGlyphs(bytes, fromTop: true)?.length;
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
