import 'dart:math' as math;

import 'package:family_search_helper/services/page_flatten.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 테두리와 가로 괘선, 글자를 흉내 낸 짧은 획만 있는 쪽.
img.Image _page() {
  final page = img.Image(width: 900, height: 1200);
  img.fill(page, color: img.ColorRgb8(250, 250, 250));
  final ink = img.ColorRgb8(20, 20, 20);
  for (final y in [80, 330, 580, 830, 1100]) {
    img.fillRect(page, x1: 70, y1: y, x2: 830, y2: y + 3, color: ink);
  }
  for (final x in [70, 827]) {
    img.fillRect(page, x1: x, y1: 80, x2: x + 3, y2: 1103, color: ink);
  }
  for (var y = 120; y < 1060; y += 50) {
    for (var x = 120; x < 800; x += 70) {
      img.fillRect(page, x1: x, y1: y, x2: x + 18, y2: y + 3, color: ink);
      img.fillRect(page, x1: x + 8, y1: y, x2: x + 11, y2: y + 20, color: ink);
    }
  }
  return page;
}

/// 가로줄이 [bend]만큼 휘고 오른쪽이 어두운 사진.
img.Image _photo(img.Image page, double bend) {
  final photo = img.Image(width: page.width, height: page.height);
  for (final pixel in photo) {
    final u = pixel.x / page.width;
    final y = pixel.y - bend * math.sin(u * math.pi) - bend * u;
    final light = 1 - .45 * u;
    final source = page.getPixelClamped(pixel.x, y.round());
    pixel.setRgb(source.r * light, source.g * light, source.b * light);
  }
  return photo;
}

/// 괘선 [y] 근처에서 가장 어두운 높이들의 차이.
int _spread(img.Image image, int y) {
  final heights = <int>[];
  for (var x = 150; x < 760; x += 35) {
    var best = y, dark = 999.0;
    for (var at = y - 70; at < y + 70; at++) {
      var sum = 0.0;
      for (var k = -14; k <= 14; k++) {
        sum += img.getLuminance(image.getPixel(x + k, at)) / 29;
      }
      if (sum < dark) {
        dark = sum;
        best = at;
      }
    }
    heights.add(best);
  }
  return heights.reduce(math.max) - heights.reduce(math.min);
}

void main() {
  test('곧은 쪽은 그대로 돌려준다', () {
    final page = _page();
    expect(identical(flattenGenealogyPage(page), page), isTrue);
  });

  test('괘선이 없는 사진은 건드리지 않는다', () {
    final page = img.Image(width: 600, height: 800);
    img.fill(page, color: img.ColorRgb8(240, 240, 240));
    expect(identical(flattenGenealogyPage(page), page), isTrue);
  });

  test('휘고 그늘진 사진의 괘선을 곧게 펴고 종이를 고르게 밝힌다', () {
    final photo = _photo(_page(), 30);
    final before = photo.clone();
    expect(_spread(photo, 600), greaterThan(25));
    final flat = flattenGenealogyPage(photo);
    expect(_spread(flat, 600), lessThanOrEqualTo(4));
    // 글자 없는 여백의 밝기가 왼쪽과 오른쪽에서 비슷해야 한다.
    expect((flat.getPixel(30, 600).r - flat.getPixel(870, 600).r).abs(), lessThan(15));
    // 원본은 바꾸지 않는다.
    expect(photo.getBytes(), before.getBytes());
  });
}
