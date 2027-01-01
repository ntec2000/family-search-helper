import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/hanja_recognizer.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/ocr_regions.dart';
import 'package:family_search_helper/services/ocr_service.dart';
import 'package:family_search_helper/services/review_queue.dart';

HanjaReading reading(String text, [Map<int, double> low = const {}]) =>
    HanjaReading([for (var i = 0; i < text.length; i++)
      (text: text[i], score: low[i] ?? .99)]);

img.Image white(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(255, 255, 255));
  return image;
}

void box(img.Image image, int x, int y, int w, int h) => img.fillRect(image,
    x1: x, y1: y, x2: x + w - 1, y2: y + h - 1, color: img.ColorRgb8(0, 0, 0));

Uint8List png(img.Image image) => Uint8List.fromList(img.encodePng(image));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());

  test('CTC 해독: 빈칸을 빼고 연속한 같은 번호는 한 글자로 읽는다', () {
    const characters = ['子', '遠', '勲', '勳'];
    List<double> steps(List<List<double>> rows) => [for (final row in rows) ...row];
    final result = HanjaRecognizer.decode(
        steps([[.9, 0, 0], [.9, 0, 0], [.8, 0, 0], [.9, 0, 0], [.6, .3, 0], [.9, 0, 0]]),
        steps([[1, 0, 0], [1, 0, 0], [0, 0, 0], [1, 0, 0], [3, 4, 0], [5, 0, 0]]),
        characters);
    // 후보에 인쇄 자형 勳이 있으므로 약자 勲 대신 쓰고, 5번(띄어쓰기)은 버린다.
    expect(result.text, '子子勳');
    // 같은 글자의 두 자형에 갈린 확률 .6과 .3은 합쳐서 본다.
    expect(result.glyphs.last.score, closeTo(.9, .001));
  });

  test('후보에 인쇄 자형이 없으면 읽은 글자를 바꾸지 않는다', () {
    expect(HanjaRecognizer.decode([.9, .05, .01], [1, 2, 0], ['真', '直']).text, '真');
  });

  test('한글이 섞여 흔들린 판독은 기존 엔진에 맡긴다', () {
    expect(reading('字良甫丁未生庚').reliable, isTrue);
    expect(reading('(太和)品す').reliable, isFalse);
    expect(reading('卫有碣塑', {0: .5, 3: .4}).reliable, isFalse);
    expect(const HanjaReading([]).reliable, isFalse);
  });

  test('열 끝의 구획선은 지우고 글자 一은 남긴다', () {
    double darkest(img.Image image) => HanjaRecognizer.prepareVertical(png(image))
        .data.reduce((a, b) => a < b ? a : b);
    final ruled = white(84, 400);
    box(ruled, 12, 13, 60, 2);
    expect(darkest(ruled), greaterThan(.9));
    final one = white(84, 400);
    box(one, 22, 14, 40, 5);
    expect(darkest(one), lessThan(0));
  });

  test('한 글자만 있는 열을 세워 읽을 보기로 만든다', () {
    final single = white(84, 400);
    box(single, 20, 60, 40, 40);
    expect(genealogyOcrSingleGlyph(png(single)), isNotNull);
    box(single, 20, 160, 40, 40);
    expect(genealogyOcrSingleGlyph(png(single)), isNull);
    expect(genealogyOcrSingleGlyph(png(white(84, 400))), isNull);
  });

  group('표제 이름', () {
    Uint8List heading(int glyphs) {
      final image = white(130, 420);
      for (var i = 0; i < glyphs; i++) {
        box(image, 30, 24 + i * 80, 60, 60);
      }
      return png(image);
    }

    test('글자 수가 보기와 같고 확실하면 그대로 쓴다', () async {
      final result = await OcrService.readHeading(
          heading(3), (_) async => reading('子明遠'));
      expect(result!.text, '子明遠');
      expect(result.doubtful, isEmpty);
    });

    test('확실하지 않은 글자는 짐작 대신 □로 남기고 후보로만 보인다', () async {
      final result = await OcrService.readHeading(
          heading(3), (_) async => reading('子明遠', {2: .5}));
      expect((result!.text, result.guess), ('子明□', '子明遠'));
    });

    test('글자 수가 다르거나 표지·이름이 불확실하면 쓰지 않는다', () async {
      expect(await OcrService.readHeading(heading(3), (_) async => reading('子遠')), isNull);
      expect(await OcrService.readHeading(
          heading(3), (_) async => reading('子明遠', {0: .5})), isNull);
      expect(await OcrService.readHeading(
          heading(3), (_) async => reading('子明遠', {1: .5, 2: .5})), isNull);
    });

    test('한 글자만 읽지 못했으면 자리를 보고 □를 넣는다', () async {
      HanjaReading at(String text, List<double> places) =>
          HanjaReading(reading(text).glyphs, const [], places);
      // 세 칸짜리 보기의 폭은 264이고 칸 가운데는 52, 132, 212다.
      final last = await OcrService.readHeading(
          heading(3), (_) async => at('子明', [40 / 264, 120 / 264]));
      expect((last!.text, last.guess), ('子明□', '子明□'));
      final middle = await OcrService.readHeading(
          heading(3), (_) async => at('子遠', [40 / 264, 200 / 264]));
      expect(middle!.text, '子□遠');
      // 표지를 읽지 못했거나 두 글자가 한 칸에 몰렸으면 짐작하지 않는다.
      expect(await OcrService.readHeading(
          heading(3), (_) async => at('明遠', [120 / 264, 200 / 264])), isNull);
      expect(await OcrService.readHeading(
          heading(3), (_) async => at('子明', [30 / 264, 60 / 264])), isNull);
    });

    test('이름 옆 독음은 버리고, 기록이 이어진 불확실한 열은 넘긴다', () {
      const name = (text: '子明遠', guess: '子明遠', doubtful: <String>[]);
      expect(OcrService.columnFromReading(
          reading('子明遠号習', {3: .3, 4: .2}), name), '子明遠');
      expect(OcrService.columnFromReading(reading('子明遠字士安'), name), '子明遠 字士安');
      expect(OcrService.columnFromReading(
          reading('子明遠字士安甲', {1: .2, 4: .2}), name), isNull);
    });
  });

  test('□가 든 이름도 인물로 만들고 확인 필요로 알린다', () {
    final people = JokboParser.parseRegions(['子□ 字士安丁未生', '女金□秀 安東人'],
        clanHanjaOverride: '李', clanHangulOverride: '이');
    expect(people.map((p) => p.nameHanja), ['□', '']);
    expect(people.first.ja, '士安');
    expect(people.last.spouseHanja, '金□秀');
    for (final person in people) {
      expect(ReviewQueue.flagsFor(person, people).map((f) => f.kind), contains('unread_glyph'));
    }
  });
}
