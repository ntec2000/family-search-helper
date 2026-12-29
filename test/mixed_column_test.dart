import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/hanja_recognizer.dart';
import 'package:family_search_helper/services/mixed_column.dart';

/// 이름과 기록은 모두 지어낸 예시다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());

  img.Image column() {
    final image = img.Image(width: 84, height: 420);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    return image;
  }
  void box(img.Image image, int x, int y, int w, int h, [int shade = 0]) =>
      img.fillRect(image, x1: x, y1: y, x2: x + w - 1, y2: y + h - 1,
          color: img.ColorRgb8(shade, shade, shade));
  void arc(img.Image image, int top, {required bool opening}) {
    for (var x = 0; x < 48; x++) {
      final depth = ((x - 23.5) * (x - 23.5) / 552 * 10).round();
      box(image, 18 + x, top + (opening ? depth : 10 - depth), 1, 3);
    }
  }
  ColumnLine layout(img.Image image) =>
      MixedColumn.layoutLine(Uint8List.fromList(img.encodePng(image)))!;

  CellEvidence cell({(String, double) hanja = ('', 0), (String, double) hangul = ('', 0),
      (String, double) digits = ('', 0)}) =>
      CellEvidence(hanja: hanja, hangul: hangul, digits: digits);
  String decided(List<CellEvidence> cells) =>
      MixedColumn(MixedColumn.decide(cells)).text;

  group('칸 나누기', () {
    test('끊긴 획은 한 글자로 묶고 구획선은 버린다', () {
      final image = column();
      box(image, 12, 13, 60, 3, 120); // 구획선
      box(image, 18, 60, 48, 44);
      box(image, 18, 120, 48, 8); // 三처럼 셋으로 끊긴 글자
      box(image, 18, 138, 48, 8);
      box(image, 18, 156, 48, 8);
      box(image, 18, 180, 48, 44);
      final line = layout(image);
      expect(line.cells.map((cell) => (cell.top, cell.bottom)),
          [(60, 104), (120, 164), (180, 224)]);
      expect(line.spans.length, 3);
    });

    test('굽은 줄만 괄호로 읽고 一은 글자로 남긴다', () {
      final image = column();
      box(image, 18, 40, 48, 44);
      arc(image, 100, opening: true);
      box(image, 18, 124, 48, 44);
      arc(image, 180, opening: false);
      box(image, 18, 230, 48, 6);
      final line = layout(image);
      expect(line.cells.map((cell) => cell.bracket), [null, '(', null, ')', null]);
      expect(line.spans.map((span) => span == null), [false, true, false, true, false]);
    });

    test('위아래로 붙은 두 글자를 나누고 네모 안 글자를 알아본다', () {
      final touching = column();
      box(touching, 18, 40, 48, 48);
      box(touching, 40, 88, 4, 4);
      box(touching, 18, 92, 48, 48);
      final parts = layout(touching).cells;
      expect(parts.length, 2);
      expect(parts.first.bottom, inInclusiveRange(86, 94));

      final framed = column();
      box(framed, 18, 40, 48, 48);
      box(framed, 21, 43, 42, 42, 255);
      box(framed, 32, 54, 20, 20);
      box(framed, 18, 110, 48, 48);
      box(framed, 18, 110, 20, 20, 255);
      expect(layout(framed).boxed, [0]);
    });

    test('빈 열은 null', () {
      expect(MixedColumn.layoutLine(Uint8List.fromList(img.encodePng(column()))), isNull);
    });
  });

  group('두 판독 견주기', () {
    test('칸마다 확률이 높은 쪽을 쓰고 못 읽은 칸은 □로 남긴다', () {
      expect(decided([
        cell(hanja: ('墓', .99)),
        cell(hanja: ('合', .7), hangul: ('승', .95)),
        const CellEvidence(bracket: '('),
        cell(hanja: ('丑', 1), hangul: ('표', .97)),
        const CellEvidence(bracket: ')'),
        cell(digits: ('18', .98)),
        cell(),
      ]), '墓승(丑)18□');
    });

    test('사전에 없는 한자와 한글 옆의 약한 한자는 한글에 양보한다', () {
      expect(decided([cell(hanja: ('卫', .96), hangul: ('고', .9)),
        cell(hanja: ('列', .47), hangul: ('씨', .1))]), '고씨');
      expect(decided([cell(hanja: ('高', .98)), cell(hanja: ('列', .47), hangul: ('씨', .1))]),
          '高列');
    });

    test('후보를 위치에 따라 칸에 나눠 담는다', () {
      final ColumnLine line = (image: Uint8List(0), boxed: const <int>[],
        cells: const [ColumnCell(0, 0, 9, 9), ColumnCell(0, 9, 9, 12, '('), ColumnCell(0, 12, 9, 21)],
        spans: const [(.1, .5), null, (.5, .9)]);
      final cells = MixedColumn.collect(line, [
        (text: '子', score: .9, at: .3, first: true),
      ], [
        (text: '1', score: .9, at: .6, first: true),
        (text: '1', score: .8, at: .65, first: false),
        (text: '8', score: .95, at: .7, first: true),
      ]);
      expect(cells[0].hanja, ('子', .9));
      expect(cells[1].bracket, '(');
      expect(cells[2].digits, ('18', .9));
    });

    test('CTC 후보에 위치와 새 글자 여부를 붙인다', () {
      final found = HanjaRecognizer.decodeCandidates(
          [.9, .05, .01, .9, .05, .01], [1, 2, 0, 1, 0, 0], ['가', '나'], used: .5);
      expect(found.map((c) => (c.text, c.first)), [('가', true), ('나', false), ('가', false)]);
      expect(found.first.at, .5);
    });
  });

  test('믿을 만한 열과 쓸 수 있는 열', () {
    MixedColumn read(Map<String, double> glyphs) => MixedColumn(
        [for (final MapEntry(:key, :value) in glyphs.entries) (text: key, score: value)]);
    expect(read({'享': .9, '年': .9, '세': .9}).reliable, isTrue);
    expect(read({'享': .9, '年': .7, '月': .8}).reliable, isFalse);
    final weak = read({'좌': .9, '강': .9, '左': .1, '岡': .5});
    expect((weak.reliable, weak.usable, weak.cautious), (false, true, '좌강□岡'));
    expect(read({'세': .99}).reliable, isFalse);
  });

  test('한자 옆에 작게 단 한글 음을 알아본다', () {
    expect(MixedColumn.isReadingOf('자사안', '字士安'), isTrue);
    expect(MixedColumn.isReadingOf('배광신김씨부정관', '配光山金氏父廷觀'), isTrue);
    expect(MixedColumn.isReadingOf('벼슬은신라조정', '配光山金氏父廷觀'), isFalse);
    expect(MixedColumn.isReadingOf('父는태사', '郡夫人氏'), isFalse);
    // 한글과 한자를 섞어 쓴 본문은 옆 열과 음이 같아도 남긴다.
    expect(MixedColumn.isReadingOf('우강(右岡)임좌', '(壬坐)'), isFalse);
    expect(MixedColumn.isReadingOf('벼슬은금성', '군(錦城君)에봉'), isFalse);
  });
}
