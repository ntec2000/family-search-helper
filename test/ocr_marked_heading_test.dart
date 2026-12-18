import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:family_search_helper/services/ocr_regions.dart';
import 'package:family_search_helper/services/ocr_service.dart';

void main() {
  img.Image blank() => img.fill(img.Image(width: 120, height: 300),
      color: img.ColorRgb8(255, 255, 255));
  void ink(img.Image image, int x1, int y1, int x2, int y2) =>
      img.fillRect(image, x1: x1, y1: y1, x2: x2, y2: y2, color: img.ColorRgb8(0, 0, 0));
  Uint8List bytes(img.Image image) => Uint8List.fromList(img.encodePng(image));

  group('표시 줄을 살린 표제 보기', () {
    test('작은 「子 二」 줄을 글자별로 나누고 큰 이름 글자를 뒤에 쌓는다', () {
      final image = blank();
      ink(image, 25, 20, 44, 39); // 子
      ink(image, 65, 20, 84, 39); // 二
      ink(image, 30, 60, 79, 109); // 이름 1
      ink(image, 30, 125, 79, 174); // 이름 2
      ink(image, 75, 230, 84, 259); // 좁은 한글 독음
      final original = bytes(image);
      final saved = Uint8List.fromList(original);
      final view = genealogyOcrHeadingColumn(original)!;
      expect((view.markers, view.names), (2, 2));
      expect(view.namesImage, isNotNull);
      final column = img.decodeImage(view.image)!;
      expect(column.height, 4 * 84 + 24);
      expect(original, orderedEquals(saved));
      final strip = genealogyOcrHeadingStrip(original)!;
      expect((strip.markers, strip.names), (2, 2));
    });

    test('한 글자 이름도 표시 줄이 있으면 보기를 만든다', () {
      final image = blank();
      ink(image, 25, 20, 44, 39);
      ink(image, 30, 60, 79, 109);
      final view = genealogyOcrHeadingColumn(bytes(image))!;
      expect((view.markers, view.names), (1, 1));
      expect(view.namesImage, isNull);
    });

    test('표시 줄이 없거나 이름 글자가 잘려 좁으면 만들지 않는다', () {
      final noMarker = blank();
      ink(noMarker, 30, 20, 79, 69);
      ink(noMarker, 30, 85, 79, 134);
      expect(genealogyOcrHeadingColumn(bytes(noMarker)), isNull);
      final cut = blank();
      ink(cut, 25, 20, 44, 39);
      ink(cut, 30, 60, 55, 109); // 폭이 높이의 절반: 열 경계에서 잘린 글자
      expect(genealogyOcrHeadingColumn(bytes(cut)), isNull);
    });
  });

  group('structuredHeadingCandidate', () {
    test('글자 수가 맞고 첫 글자가 子/女/男이며 나머지 표시가 숫자일 때만', () {
      expect(OcrService.structuredHeadingCandidate('子\n二\n核', 2, 1), '子核');
      expect(OcrService.structuredHeadingCandidate('子二承勳', 2, 2), '子承勳');
      expect(OcrService.structuredHeadingCandidate('子彥璜', 1, 2), '子彥璜');
    });
    test('글자 수가 다르거나 표시가 맞지 않으면 null', () {
      expect(OcrService.structuredHeadingCandidate('子四有髮', 2, 1), isNull);
      expect(OcrService.structuredHeadingCandidate('予系儿琅', 1, 3), isNull);
      expect(OcrService.structuredHeadingCandidate('子甲核', 2, 1), isNull);
      expect(OcrService.structuredHeadingCandidate('子二生', 2, 1), isNull);
    });
  });

  test('namesAgree: 이름만 따로 읽은 결과와 절반 이상 같은 자리에서 일치해야 한다', () {
    expect(OcrService.namesAgree('子承勳', '承熏'), isTrue);
    expect(OcrService.namesAgree('子媚如', '媽旭'), isFalse);
    expect(OcrService.namesAgree('子光敏', '光'), isFalse);
  });

  group('applyStructuredHeading', () {
    test('첫 판독에 표제 이름이 없을 때만 쓴다', () {
      expect(OcrService.applyStructuredHeading('說', '子核'), '子核');
      expect(OcrService.applyStructuredHeading('~承千全', '子承勳'), '子承勳');
      expect(OcrService.applyStructuredHeading('子 e\n包捧', '子彥璜'), '子彥璜');
    });
    test('기록 표지가 있으면 원래 판독을 지우지 않고 이름 줄만 앞에 더한다', () {
      expect(OcrService.applyStructuredHeading('四 字良甫', '子昃'), '子昃\n四 字良甫');
    });
    test('이미 이름이 읽혔거나 후보가 없으면 바꾸지 않는다', () {
      expect(OcrService.applyStructuredHeading('子格', '子各'), isNull);
      expect(OcrService.applyStructuredHeading('子 對吉', '子炳吉'), isNull);
      expect(OcrService.applyStructuredHeading('說', null), isNull);
      // 표시 없이 같은 길이의 이름을 이미 읽었고 한 글자 이상 같으면
      // 첫 판독 이름을 그대로 두고 빠진 표시만 붙인다.
      expect(OcrService.applyStructuredHeading('『炳直=生', '子對直'), '子炳直=生');
    });
  });

  group('두 엔진 대조', () {
    HeadingReading line(String t) => (text: t, engine: 'line');
    HeadingReading vertical(String t) => (text: t, engine: 'vertical');

    test('웹에서는 가로·세로 두 모델이 똑같이 읽어야 고른다', () {
      expect(OcrService.chooseHeadingReading(
          [line('子核'), vertical('子核')], crossEngine: true), '子核');
      // 같은 모델이 두 보기에서 같은 오독을 반복해도 고르지 않는다.
      expect(OcrService.chooseHeadingReading(
          [line('子摧曬'), vertical('子丙呢'), line('子摧曬')],
          first: '丙曬', crossEngine: true), isNull);
      expect(OcrService.chooseHeadingReading(
          [line('子炳烈'), vertical('子媚列'), line('子炳烈'), vertical('子炳烈')],
          crossEngine: true), '子炳烈');
    });

    test('가로 모델과 첫 판독(세로 모델)이 같은 이름이면 고른다', () {
      expect(OcrService.chooseHeadingReading(
          [line('子炳直'), vertical('子對直')], first: '炳直', crossEngine: true),
          '子炳直');
    });

    test('Android(한 엔진)는 두 보기가 절반 이상 맞으면 고른다', () {
      expect(OcrService.chooseHeadingReading([line('子承勳'), line('子承熏')]), '子承勳');
      expect(OcrService.chooseHeadingReading([line('子媚如'), line('子媽旭')]), isNull);
    });

    test('replaceAgreedName은 같은 길이의 다른 이름만 바꾸고 나머지는 보존한다', () {
      expect(OcrService.replaceAgreedName('子對列  大', '子炳烈'), '子炳烈  大');
      expect(OcrService.replaceAgreedName('子格\n字君平', '子各'), '子各\n字君平');
      expect(OcrService.replaceAgreedName('子格', '子格'), isNull);
      expect(OcrService.replaceAgreedName('子承烈信', '子承烈'), isNull);
      expect(OcrService.replaceAgreedName('女權頭', '子權頭'), isNull);
    });

    test('표시 줄의 字 뒤에 숫자가 오면 子로 읽는다', () {
      expect(OcrService.structuredHeadingCandidate('字三炳烈', 2, 2), '子炳烈');
      expect(OcrService.structuredHeadingCandidate('字炳烈', 1, 2), isNull);
    });

    test('retryHeading: 두 모델이 같게 읽은 이름으로 첫 판독의 빈 이름을 채운다', () async {
      final image = img.fill(img.Image(width: 120, height: 300),
          color: img.ColorRgb8(255, 255, 255));
      void box(int x1, int y1, int x2, int y2) => img.fillRect(image,
          x1: x1, y1: y1, x2: x2, y2: y2, color: img.ColorRgb8(0, 0, 0));
      box(25, 20, 44, 39);
      box(65, 20, 84, 39);
      box(30, 60, 79, 109);
      final raws = <String>[];
      final result = await OcrService.retryHeading('說', bytes(image),
          (view, line) async => line ? '子二核' : '子\n二\n核',
          web: true, onRaw: raws.add);
      expect(result, '子核');
      expect(raws, hasLength(2));
      final disagree = await OcrService.retryHeading('說', bytes(image),
          (view, line) async => line ? '子二核' : '子二孩', web: true);
      expect(disagree, isNull);
    });
  });

  group('가로 모델 반복 판독 규칙', () {
    HeadingReading line(String t) => (text: t, engine: 'line');
    HeadingReading vertical(String t) => (text: t, engine: 'vertical');

    test('가로 모델이 두 보기에서 같게 읽고 세로 모델이 절반 이상 맞으면 고른다', () {
      expect(OcrService.chooseHeadingReading(
          [line('子炳旭'), vertical('子媚如'), line('子炳旭'), vertical('子媽旭')],
          crossEngine: true), '子炳旭');
    });
    test('세로 모델과 맞는 글자가 없으면 반복돼도 고르지 않는다', () {
      expect(OcrService.chooseHeadingReading(
          [line('子摧曬'), vertical('子丙呢'), line('子摧曬')], crossEngine: true),
          isNull);
    });
    test('세로 모델만 두 번 같게 읽은 경우는 이 규칙으로 고르지 않는다', () {
      expect(OcrService.chooseHeadingReading(
          [line('子必珍'), vertical('子儿珍'), vertical('子儿珍')], crossEngine: true),
          isNull);
    });
  });

  test('위아래로 떨어진 두 부분(吉 = 士 + 口)은 한 글자로 합친다', () {
    final image = blank();
    ink(image, 30, 20, 79, 75); // 큰 글자 1
    ink(image, 30, 90, 79, 145); // 큰 글자 2
    ink(image, 30, 160, 79, 190); // 士 부분
    ink(image, 35, 198, 74, 220); // 口 부분
    final tail = genealogyOcrNameStripTail(bytes(image))!;
    expect(tail.glyphs, 3);
    final narrow = blank();
    ink(narrow, 30, 20, 79, 75);
    ink(narrow, 30, 90, 79, 145);
    ink(narrow, 75, 160, 90, 185); // 좁은 작은 독음 두 글자
    ink(narrow, 75, 192, 90, 217);
    expect(genealogyOcrNameStripTail(bytes(narrow)), isNull);
  });
}
