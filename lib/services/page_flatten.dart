import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 책을 찍은 사진은 책장이 기울거나 휘고 한쪽에 그늘이 진다. 족보의 괘선과 테두리는
/// 원래 곧은 줄이므로, 휘어 보이는 만큼 거꾸로 펴서 판독용 그림을 만든다.
///
/// 줄이 이미 곧은 그림은 그대로 돌려준다. 글자를 지우거나 만들지 않고 자리만 옮기며,
/// 원본 파일은 바꾸지 않는다.
img.Image flattenGenealogyPage(img.Image image) => flattenGenealogyPageWithMap(image).image;

/// 편 그림과 함께, 그 안의 자리가 원래 사진의 어디였는지 되짚는 표를 돌려준다.
/// 펴지 않았으면 표는 null이다.
({img.Image image, PageMap? map}) flattenGenealogyPageWithMap(img.Image image) {
  if (image.width < 150 || image.height < 150) return (image: image, map: null);
  final small = _Gray.shrink(image);
  final across = _prune(_trace(small), small.width, small.height);
  if (across.length < 2) return (image: image, map: null);
  final turned = small.transposed();
  final down = _prune(_trace(turned), turned.width, turned.height);
  // 겹줄 테두리에서 한 줄만 잘못 따라간 경우를 거르려고 두 번째로 큰 값을 본다.
  final bends = [for (final line in [...across, ...down]) line.bend]..sort();
  if (bends.length < 2 || bends[bends.length - 2] < 5) return (image: image, map: null);
  // 판독은 폭 1800 안팎의 그림으로 한다. 요즘 휴대폰의 큰 사진을 그대로 펴면 오래 걸린다.
  final copy = image.width <= 2200 ? image
      : img.copyResize(image, width: 2200, interpolation: img.Interpolation.average);
  return _remap(_evenLight(copy, small), small, across, down);
}

/// 편 그림의 자리(0~1)를 원래 사진의 자리(0~1)로 옮긴다.
class PageMap {
  PageMap._(this._columns, this._rows, this._stepX, this._stepY, this._x, this._y);
  final int _columns, _rows;
  final double _stepX, _stepY;
  final Float64List _x, _y;

  (double, double) toSource(double x, double y) {
    final gx = x / _stepX, gy = y / _stepY;
    final column = gx.floor().clamp(0, _columns - 2), row = gy.floor().clamp(0, _rows - 2);
    final fx = gx - column, fy = gy - row, at = row * _columns + column;
    double mix(Float64List grid) =>
        (grid[at] * (1 - fx) + grid[at + 1] * fx) * (1 - fy) +
        (grid[at + _columns] * (1 - fx) + grid[at + _columns + 1] * fx) * fy;
    return (mix(_x).clamp(0, 1).toDouble(), mix(_y).clamp(0, 1).toDouble());
  }

  /// 네모난 자리의 둘레를 옮긴 뒤 모두 감싸는 네모.
  List<double> boxToSource(List<double> box) {
    final points = [for (var i = 0; i <= 4; i++) ...[
      toSource(box[0] + (box[2] - box[0]) * i / 4, box[1]),
      toSource(box[0] + (box[2] - box[0]) * i / 4, box[3]),
      toSource(box[0], box[1] + (box[3] - box[1]) * i / 4),
      toSource(box[2], box[1] + (box[3] - box[1]) * i / 4),
    ]];
    return [
      points.map((p) => p.$1).reduce(math.min), points.map((p) => p.$2).reduce(math.min),
      points.map((p) => p.$1).reduce(math.max), points.map((p) => p.$2).reduce(math.max),
    ];
  }
}

/// 폭 1000으로 줄이고 그늘을 없앤 회색 그림.
class _Gray {
  _Gray(this.width, this.height, this.values, this.paper);
  final int width, height;
  final Float32List values;

  /// 칸마다 잰 종이 색(빨강·초록·파랑)과 칸 수.
  final _Paper paper;

  static const side = 1000;

  static _Gray shrink(img.Image image) {
    final height = math.max(50, (image.height * side / image.width).round());
    final resized = img.copyResize(image, width: side, height: height,
        interpolation: image.width > side
            ? img.Interpolation.average : img.Interpolation.linear);
    final paper = _Paper.measure(resized);
    final values = Float32List(side * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < side; x++) {
        final pixel = resized.getPixel(x, y);
        final light = paper.at(x / side, y / height);
        final lit = .299 * light.$1 + .587 * light.$2 + .114 * light.$3;
        values[y * side + x] = math.min(255, img.getLuminance(pixel) * 250 / math.max(40, lit));
      }
    }
    return _Gray(side, height, values, paper);
  }

  _Gray transposed() {
    final turned = Float32List(values.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        turned[x * height + y] = values[y * width + x];
      }
    }
    return _Gray(height, width, turned, paper);
  }
}

/// 자리마다 다른 종이 밝기. 칸 안에서 밝은 쪽 20%의 경계를 종이로 본다.
class _Paper {
  _Paper(this.columns, this.rows, this.cells);
  final int columns, rows;
  final List<(double, double, double)> cells;

  static _Paper measure(img.Image image) {
    const cell = 50;
    final columns = math.max(2, (image.width / cell).round());
    final rows = math.max(2, (image.height / cell).round());
    final cells = <(double, double, double)>[];
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final counts = [for (var i = 0; i < 3; i++) Int32List(256)];
        var total = 0;
        for (var y = row * image.height ~/ rows; y < (row + 1) * image.height ~/ rows; y++) {
          for (var x = column * image.width ~/ columns;
              x < (column + 1) * image.width ~/ columns; x++) {
            final pixel = image.getPixel(x, y);
            counts[0][pixel.r.toInt().clamp(0, 255)]++;
            counts[1][pixel.g.toInt().clamp(0, 255)]++;
            counts[2][pixel.b.toInt().clamp(0, 255)]++;
            total++;
          }
        }
        double bright(Int32List count) {
          var above = 0;
          for (var level = 255; level > 0; level--) {
            above += count[level];
            if (above >= total * .2) return level.toDouble();
          }
          return 0;
        }
        cells.add((bright(counts[0]), bright(counts[1]), bright(counts[2])));
      }
    }
    return _Paper(columns, rows, cells);
  }

  /// [x], [y]는 0~1 사이의 자리.
  (double, double, double) at(double x, double y) {
    final px = (x * columns - .5).clamp(0, columns - 1).toDouble();
    final py = (y * rows - .5).clamp(0, rows - 1).toDouble();
    final left = math.min(px.floor(), columns - 2), top = math.min(py.floor(), rows - 2);
    final fx = px - left, fy = py - top;
    final a = cells[top * columns + left], b = cells[top * columns + left + 1];
    final c = cells[(top + 1) * columns + left], d = cells[(top + 1) * columns + left + 1];
    double mix(double a, double b, double c, double d) =>
        (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy;
    return (mix(a.$1, b.$1, c.$1, d.$1), mix(a.$2, b.$2, c.$2, d.$2),
        mix(a.$3, b.$3, c.$3, d.$3));
  }
}

/// 가로로 이어진 줄을 다항식으로 나타낸 것.
class _Line {
  _Line(this._terms, this._width, this.from, this.to);
  final List<double> _terms; // 낮은 차수부터
  final int _width;
  final double from, to;

  late final double middle = at(_width / 2);

  /// 곧은 수평선에서 벗어난 정도.
  double get bend {
    final a = at(from), b = at((from + to) / 2), c = at(to);
    return math.max((a - b).abs(), math.max((b - c).abs(), (a - c).abs()));
  }

  /// 줄이 실제로 보인 범위 밖은 끝의 기울기로 이어 간다.
  double at(double x) {
    final u = x / _width - .5;
    final held = u.clamp(from / _width - .5, to / _width - .5).toDouble();
    var value = 0.0, slope = 0.0;
    for (var i = _terms.length - 1; i >= 0; i--) {
      slope = slope * held + value;
      value = value * held + _terms[i];
    }
    return value + slope * (u - held);
  }

  static _Line fit(List<(double, double)> points, int width) {
    final from = points.first.$1, to = points.last.$1;
    final cover = (to - from) / width;
    final degree = cover > .6 ? 3 : cover > .4 ? 2 : 1;
    var used = points;
    var terms = _solve(used, width, degree);
    for (var round = 0; round < 3; round++) {
      final line = _Line(terms, width, from, to);
      final misses = [for (final p in points) (line.at(p.$1) - p.$2).abs()];
      final sorted = [...misses]..sort();
      final limit = math.max(1.5, sorted[sorted.length ~/ 2] * 2.5);
      final kept = [for (var i = 0; i < points.length; i++)
        if (misses[i] <= limit) points[i]];
      if (kept.length <= degree + 1) break;
      used = kept;
      terms = _solve(used, width, degree);
    }
    return _Line(terms, width, from, to);
  }

  static List<double> _solve(List<(double, double)> points, int width, int degree) {
    final n = degree + 1;
    final m = [for (var i = 0; i < n; i++) List<double>.filled(n + 1, 0)];
    for (final (x, y) in points) {
      final u = x / width - .5;
      final powers = [for (var i = 0; i < n; i++) math.pow(u, i).toDouble()];
      for (var i = 0; i < n; i++) {
        for (var j = 0; j < n; j++) {
          m[i][j] += powers[i] * powers[j];
        }
        m[i][n] += powers[i] * y;
      }
    }
    for (var i = 0; i < n; i++) {
      var best = i;
      for (var j = i + 1; j < n; j++) {
        if (m[j][i].abs() > m[best][i].abs()) best = j;
      }
      final row = m[best];
      m[best] = m[i];
      m[i] = row;
      if (row[i].abs() < 1e-12) return [m[0][n]];
      for (var j = 0; j < n; j++) {
        if (j == i) continue;
        final factor = m[j][i] / row[i];
        for (var k = i; k <= n; k++) {
          m[j][k] -= factor * row[k];
        }
      }
    }
    return [for (var i = 0; i < n; i++) m[i][n] / m[i][i]];
  }
}

/// 얇고 긴 가로줄을 왼쪽에서 오른쪽으로 따라간다. 글자 획은 짧아서, 종이 가장자리는
/// 한쪽만 밝아서 걸리지 않는다.
List<_Line> _trace(_Gray gray) {
  final width = gray.width, height = gray.height, values = gray.values;
  final reach = math.max(3, (width * .006).round());
  final chunk = math.max(12, (width * .02).round());
  final chunks = width ~/ chunk;
  final thin = Uint8List(width * height);
  for (var y = reach; y < height - reach; y++) {
    for (var x = 0; x < width; x++) {
      final at = y * width + x;
      final around = math.min(values[at - reach * width], values[at + reach * width]);
      if (around - values[at] <= 28) continue;
      thin[at] = 1;
      thin[at - width] = 1;
      thin[at + width] = 1;
    }
  }
  final pieces = [for (var c = 0; c < chunks; c++) <_Piece>[]];
  final best = Int32List(height);
  final slopes = Float64List(height);
  final ties = Int32List(height);
  for (var c = 0; c < chunks; c++) {
    best.fillRange(0, height, 0);
    slopes.fillRange(0, height, 0);
    ties.fillRange(0, height, 0);
    for (var step = -6; step <= 6; step++) {
      final slope = step * .02;
      final shifts = [for (var k = 0; k < chunk; k++) (slope * (k - chunk / 2)).round()];
      for (var y = 0; y < height; y++) {
        var hits = 0;
        for (var k = 0; k < chunk; k++) {
          final at = y + shifts[k];
          if (at >= 0 && at < height) hits += thin[at * width + c * chunk + k];
        }
        // 굵은 줄은 여러 기울기에서 똑같이 잘 맞으므로 그 가운데를 고른다.
        if (hits > best[y]) {
          best[y] = hits;
          slopes[y] = slope;
          ties[y] = 1;
        } else if (hits == best[y]) {
          slopes[y] += slope;
          ties[y]++;
        }
      }
    }
    for (var y = 0; y < height; y++) {
      if (best[y] < chunk * .8) continue;
      final start = y;
      while (y + 1 < height && best[y + 1] >= chunk * .8) {
        y++;
      }
      if (y - start > reach * 2) continue;
      pieces[c].add(_Piece((start + y) / 2, slopes[(start + y) ~/ 2] / ties[(start + y) ~/ 2]));
    }
  }
  final lines = <_Line>[];
  for (var from = 0; from < chunks; from++) {
    for (final first in pieces[from]) {
      if (first.used) continue;
      final path = [(from, first)];
      while (true) {
        final (column, piece) = path.last;
        final (earlier, before) = path[math.max(0, path.length - 5)];
        final rise = path.length > 2
            ? (piece.y - before.y) / (column - earlier) : first.slope * chunk;
        _Piece? next;
        var ahead = 0;
        for (var gap = 1; gap <= 4 && next == null && column + gap < chunks; gap++) {
          final expected = piece.y + rise * gap;
          for (final candidate in pieces[column + gap]) {
            final miss = (candidate.y - expected).abs();
            if (candidate.used || miss > 1.5 + .04 * chunk * gap) continue;
            if (next == null || miss < (next.y - expected).abs()) next = candidate;
          }
          ahead = gap;
        }
        if (next == null) break;
        path.add((column + ahead, next));
      }
      final span = path.last.$1 - from + 1;
      if (span < chunks * .35 || path.length < span * .6) continue;
      for (final (_, piece) in path) {
        piece.used = true;
      }
      lines.add(_Line.fit([
        for (final (column, piece) in path) ((column + .5) * chunk, piece.y)], width));
    }
  }
  return lines;
}

class _Piece {
  _Piece(this.y, this.slope);
  final double y, slope;
  bool used = false;
}

/// 위에서 아래로 늘어놓고, 서로 엇갈리거나 붙은 줄은 긴 것만 남긴다.
List<_Line> _prune(List<_Line> lines, int width, int height) {
  const apart = 25.0;
  double gap(_Line upper, _Line lower) => [for (var i = 0; i <= 8; i++)
      lower.at(width * i / 8) - upper.at(width * i / 8)].reduce(math.min);
  final kept = <_Line>[];
  for (final line in [...lines]..sort((a, b) => a.middle.compareTo(b.middle))) {
    if (kept.isEmpty || gap(kept.last, line) >= apart) {
      kept.add(line);
    } else if (line.to - line.from > kept.last.to - kept.last.from &&
        (kept.length < 2 || gap(kept[kept.length - 2], line) >= apart)) {
      kept.last = line;
    }
  }
  return kept;
}

/// 곧게 편 그림의 [target] 높이가 원래 사진에서는 어느 높이였는지.
double _source(List<_Line> lines, double target, double along) {
  if (target <= lines.first.middle) {
    return lines.first.at(along) + target - lines.first.middle;
  }
  if (target >= lines.last.middle) {
    return lines.last.at(along) + target - lines.last.middle;
  }
  var below = 1;
  while (lines[below].middle < target) {
    below++;
  }
  final a = lines[below - 1], b = lines[below];
  final part = (target - a.middle) / (b.middle - a.middle);
  return a.at(along) * (1 - part) + b.at(along) * part;
}

({img.Image image, PageMap map}) _remap(img.Image image, _Gray small, List<_Line> across, List<_Line> down) {
  const step = 16;
  final columns = small.width ~/ step + 2, rows = small.height ~/ step + 2;
  final sourceX = Float64List(columns * rows), sourceY = Float64List(columns * rows);
  // 세로 테두리가 없으면 가로줄의 기울기만큼 함께 돌아갔다고 본다.
  final tilt = across.fold<double>(0, (sum, line) =>
      sum + (line.at(line.to) - line.at(line.from)) / (line.to - line.from)) / across.length;
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      final goalX = column * step.toDouble(), goalY = row * step.toDouble();
      var x = goalX, y = goalY;
      for (var round = 0; round < 6; round++) {
        y = _source(across, goalY, x);
        x = down.isEmpty ? goalX - tilt * (y - small.height / 2) : _source(down, goalX, y);
      }
      sourceX[row * columns + column] = x;
      sourceY[row * columns + column] = y;
    }
  }
  final scale = small.width / image.width;
  final result = img.Image(width: image.width, height: image.height);
  final width = image.width, height = image.height;
  final source = image.convert(numChannels: 3).getBytes(order: img.ChannelOrder.rgb);
  final weights = Float64List(8);
  // 글자 가장자리가 뭉개지지 않게 둘레 열여섯 점으로 채운다(Catmull-Rom).
  void weigh(double t, int at) {
    weights[at] = ((-.5 * t + 1) * t - .5) * t;
    weights[at + 1] = (1.5 * t - 2.5) * t * t + 1;
    weights[at + 2] = ((-1.5 * t + 2) * t + .5) * t;
    weights[at + 3] = (.5 * t - .5) * t * t;
  }
  for (final pixel in result) {
    final gx = pixel.x * scale / step, gy = pixel.y * scale / step;
    final column = math.min(gx.floor(), columns - 2), row = math.min(gy.floor(), rows - 2);
    final fx = gx - column, fy = gy - row, at = row * columns + column;
    double mix(Float64List grid) =>
        (grid[at] * (1 - fx) + grid[at + 1] * fx) * (1 - fy) +
        (grid[at + columns] * (1 - fx) + grid[at + columns + 1] * fx) * fy;
    final x = (mix(sourceX) / scale).clamp(0, width - 1).toDouble();
    final y = (mix(sourceY) / scale).clamp(0, height - 1).toDouble();
    final x0 = x.floor(), y0 = y.floor();
    weigh(x - x0, 0);
    weigh(y - y0, 4);
    var r = 0.0, g = 0.0, b = 0.0;
    for (var j = 0; j < 4; j++) {
      final line = (y0 + j - 1).clamp(0, height - 1) * width;
      for (var i = 0; i < 4; i++) {
        final from = (line + (x0 + i - 1).clamp(0, width - 1)) * 3;
        final weight = weights[i] * weights[4 + j];
        r += source[from] * weight;
        g += source[from + 1] * weight;
        b += source[from + 2] * weight;
      }
    }
    pixel.setRgb(r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255));
  }
  return (image: result, map: PageMap._(columns, rows, step / small.width, step / small.height,
      Float64List.fromList([for (final x in sourceX) x / small.width]),
      Float64List.fromList([for (final y in sourceY) y / small.height])));
}

/// 그늘진 자리도 종이가 같은 흰색이 되게 자리마다 밝기를 올린다.
img.Image _evenLight(img.Image image, _Gray small) {
  final result = img.Image(width: image.width, height: image.height);
  for (final pixel in result) {
    final source = image.getPixel(pixel.x, pixel.y);
    final paper = small.paper.at(pixel.x / image.width, pixel.y / image.height);
    pixel.setRgb(
        (source.r * 250 / math.max(50, paper.$1)).clamp(0, 255),
        (source.g * 250 / math.max(50, paper.$2)).clamp(0, 255),
        (source.b * 250 / math.max(50, paper.$3)).clamp(0, 255));
  }
  return result;
}
