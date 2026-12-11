import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:family_search_helper/services/ocr_regions.dart';
import 'package:family_search_helper/services/ocr_service.dart';

void main() {
  img.Image blank() => img.fill(img.Image(width: 100, height: 290),
      color: img.ColorRgb8(255, 255, 255));
  void ink(img.Image image, int x1, int y1, int x2, int y2) =>
      img.fillRect(image, x1: x1, y1: y1, x2: x2, y2: y2, color: img.ColorRgb8(0, 0, 0));
  Uint8List bytes(img.Image image) => Uint8List.fromList(img.encodePng(image));

  test('세로 이름 보기는 큰 글자만 위에서 아래로 쌓고 작은 독음은 뺀다', () {
    final image = blank();
    for (final y in [20, 85, 150]) {
      ink(image, 30, y, 69, y + 49);
    }
    ink(image, 38, 220, 57, 239); // 작은 한글 독음
    final original = bytes(image);
    final saved = Uint8List.fromList(original);
    final column = img.decodeImage(genealogyOcrNameColumn(original)!)!;
    expect((column.width, column.height), (100, 3 * 84 + 24));
    for (var i = 0; i < 3; i++) {
      expect(img.getLuminance(column.getPixel(50, 12 + i * 84 + 40)), lessThan(50));
    }
    expect(original, orderedEquals(saved));
  });

  test('큰 글자가 하나뿐이면 세로 이름 보기를 만들지 않는다', () {
    final image = blank();
    ink(image, 30, 20, 69, 69);
    expect(genealogyOcrNameColumn(bytes(image)), isNull);
  });

  group('dropReadingSuffix', () {
    test('재판독이 첫 판독에서 끝 1~2글자만 뺀 것이면 그것을 쓴다', () {
      expect(OcrService.dropReadingSuffix('子承烈信', '子承烈'), '子承烈');
      expect(OcrService.dropReadingSuffix('子光敏情人 字仲', '子光敏'), '子光敏 字仲');
      expect(OcrService.dropReadingSuffix('子承烈信\n字聖模', '子承烈'), '子承烈\n字聖模');
    });
    test('글자가 다르거나 3글자 이상 차이나면 첫 판독을 유지한다', () {
      expect(OcrService.dropReadingSuffix('子光溢人', '子光裕'), isNull);
      expect(OcrService.dropReadingSuffix('子格', '子格'), isNull);
      expect(OcrService.dropReadingSuffix('子甲乙丙丁', '子甲'), isNull);
    });
    test('납작한 글자나 기록 표지는 버리지 않는다', () {
      expect(OcrService.dropReadingSuffix('子顯一', '子顯'), isNull);
      expect(OcrService.dropReadingSuffix('子格生', '子格'), isNull);
    });
    test('표지가 없으면 바꾸지 않는다', () {
      expect(OcrService.dropReadingSuffix('紀旭已', '炳旭'), isNull);
    });
  });

  group('retryHeadingCandidate', () {
    test('재판독에 표지가 빠졌으면 같은 열 첫 판독의 표지만 빌린다', () {
      expect(OcrService.retryHeadingCandidate('子光敏情人', '光敏'), '子光敏');
      expect(OcrService.retryHeadingCandidate('女栓在欽', '女槍在欽'), '女槍在欽');
    });
    test('첫 판독에도 표지가 없으면 후보를 만들지 않는다', () {
      expect(OcrService.retryHeadingCandidate('紀旭已', '炳旭呈'), isNull);
    });
    test('기록 표지가 섞인 재판독은 이름 후보가 아니다', () {
      expect(OcrService.retryHeadingCandidate('子格', '格生'), isNull);
    });
  });
}
