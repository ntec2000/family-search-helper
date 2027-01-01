import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/hanja_recognizer.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/ocr_regions.dart';
import 'package:family_search_helper/services/ocr_service.dart';
import 'package:family_search_helper/services/printed_hanja_forms.dart';

// 글자 모양만 흉내 낸 그림과 지어낸 이름만 쓴다. 실제 족보 자료는 넣지 않는다.
final black = img.ColorRgb8(0, 0, 0);

img.Image paper(int width, int height, [img.Color? color]) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: color ?? img.ColorRgb8(255, 255, 255));
  return image;
}

void box(img.Image image, int x, int y, int w, int h, [img.Color? color]) =>
    img.fillRect(image, x1: x, y1: y, x2: x + w - 1, y2: y + h - 1,
        color: color ?? black);

Uint8List png(img.Image image) => Uint8List.fromList(img.encodePng(image));

/// 괘선으로 나뉜 두 단에 세로 열 여섯 개가 있는 쪽.
img.Image page([img.Color? color]) {
  final image = paper(600, 800, color);
  for (final y in [40, 400, 760]) {
    box(image, 20, y, 560, 3);
  }
  for (final top in [60, 420]) {
    for (var column = 0; column < 6; column++) {
      for (var glyph = 0; glyph < 8; glyph++) {
        box(image, 60 + column * 85, top + glyph * 38, 26, 26);
      }
    }
  }
  return image;
}

int ink(List<GenealogyOcrRow> rows, bool Function(img.Pixel pixel) test) {
  var count = 0;
  for (final row in rows) {
    for (final pixel in img.decodeImage(row.body)!) {
      if (test(pixel)) count++;
    }
  }
  return count;
}

bool reddish(img.Pixel p) => p.r - math.max(p.g, p.b) > 60;
bool bluish(img.Pixel p) => p.b - math.max(p.r, p.g) > 60;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());

  group('쪽 정리', () {
    test('본문을 두른 색 표시선은 판독용 그림에서만 지운다', () {
      final image = page();
      for (final x in [50, 220]) {
        img.drawRect(image, x1: x, y1: 52, x2: x + 46, y2: 380,
            color: img.ColorRgb8(230, 20, 20), thickness: 3);
      }
      final bytes = png(image);
      final before = Uint8List.fromList(bytes);
      final plain = genealogyOcrRows(png(page()));
      final rows = genealogyOcrRows(bytes);
      expect(rows.length, plain.length);
      expect(ink(rows, reddish), 0);
      expect(ink(rows, (p) => p.r < 60 && p.g < 60),
          closeTo(ink(plain, (p) => p.r < 60 && p.g < 60), 200));
      expect(bytes, before);
    });

    test('파란 글씨는 지우지 않는다', () {
      final image = page();
      for (final x in [50, 220]) {
        img.drawRect(image, x1: x, y1: 52, x2: x + 46, y2: 380,
            color: img.ColorRgb8(20, 20, 230), thickness: 3);
      }
      expect(ink(genealogyOcrRows(png(image)), bluish), greaterThan(0));
    });

    test('누렇게 바랜 종이도 흰 종이와 같은 단으로 나눈다', () {
      final rows = genealogyOcrRows(png(page(img.ColorRgb8(214, 196, 160))));
      final plain = genealogyOcrRows(png(page()));
      expect(rows.length, plain.length);
      // 종이 색은 글자로 남지 않는다.
      final expected = ink(plain, (p) => p.luminance < 180);
      expect(ink(rows, (p) => p.luminance < 180), closeTo(expected, expected * .01));
    });
  });

  group('이름 아래 작은 글', () {
    /// 표시와 이름 [names]자 아래에 작은 글자를 두 줄로 적은 열.
    img.Image column({int names = 1, bool twoAcross = true, bool adopted = false}) {
      final image = paper(144, 700);
      if (adopted) {
        box(image, 18, 20, 44, 44);
        box(image, 80, 20, 44, 44);
      } else {
        box(image, 22, 20, 100, 100);
      }
      for (var i = 0; i < names; i++) {
        box(image, 22, 150 + i * 115, 100, 100);
      }
      for (var i = 0; i < 4; i++) {
        final y = 175 + names * 115 + i * 55;
        if (twoAcross) {
          box(image, 18, y, 44, 44);
          box(image, 80, y, 44, 44);
        } else {
          box(image, 50, y, 44, 44);
        }
      }
      return image;
    }

    test('두 줄로 나란한 작은 글 앞까지를 이름으로 센다', () {
      expect(genealogyOcrNoteStart(png(column())), 2);
      expect(genealogyOcrNoteStart(png(column(names: 2))), 3);
      expect(genealogyOcrNoteStart(png(column(adopted: true))), 3);
    });

    test('한 줄로 이어진 글은 나란한 글로 보지 않는다', () {
      expect(genealogyOcrNoteStart(png(column(twoAcross: false))), isNull);
    });

    test('이름과 두 줄 작은 글을 오른쪽 줄부터 따로 나눈다', () {
      final views = genealogyOcrNoteViews(png(column(names: 2)))!;
      expect((views.glyphs, views.marker.length, views.notes.length), (3, 0, 2));
      final adopted = genealogyOcrNoteViews(png(column(adopted: true)))!;
      // 系子처럼 나란히 적은 표시는 이름과 나눈다.
      expect((adopted.glyphs, adopted.marker.length, adopted.notes.length), (1, 2, 2));
      // 한 줄로만 적은 좁은 글도 이름과 나눈다.
      expect(genealogyOcrNoteViews(png(column(twoAcross: false)))!.notes, hasLength(1));
    });

    group('따로 읽은 이름과 작은 글', () {
      Future<({String text, String heading, String guess, List<String> doubtful,
          List<List<String>> choices})?> read(List<HanjaReading?> readings,
          {bool adopted = false, int names = 2}) {
        var at = 0;
        return OcrService.readNamedColumn(
            genealogyOcrNoteViews(png(column(names: names, adopted: adopted)))!,
            (_, _) async => readings[at++]);
      }
      HanjaReading line(String text, [Map<int, double> low = const {}]) => HanjaReading([
        for (var i = 0; i < text.length; i++) (text: text[i], score: low[i] ?? .99),
      ]);

      test('이름 뒤에 작은 글을 띄어 잇는다', () async {
        final result = await read([line('子遠明'), line('見上'), line('十三')]);
        expect((result!.text, result.heading), ('子遠明 見上十三', '子遠明'));
      });

      test('양자 표시를 오른쪽 글자부터 읽는다', () async {
        final result = await read([line('系'), line('子'), line('遠'),
          line('生父'), line('明之')], adopted: true, names: 1);
        expect(result!.text, '系子遠 生父明之');
      });

      test('못 읽은 이름과 줄은 □로 남기고 짐작은 후보로만 둔다', () async {
        final result = await read([line('子遠明', {2: .5}), line('見上'), line('')]);
        expect((result!.text, result.guess), ('子遠□ 見上□', '子遠明'));
      });

      test('표시가 불확실하거나 작은 글이 한자로 읽히지 않으면 쓰지 않는다', () async {
        expect(await read([line('子遠明', {0: .5}), line('見上'), line('十三')]), isNull);
        expect(await read([line('子遠'), line('見上'), line('十三')]), isNull);
        expect(await read([line('子遠明'), line('見上', {0: .3, 1: .3}), line('')]), isNull);
      });
    });

    test('이름과 작은 글을 띄우되 글자를 버리지 않는다', () {
      expect(OcrService.splitHeadingNote('子遠明見上', 3), '子遠明 見上');
      expect(OcrService.splitHeadingNote('子遠明', 3), '子遠明');
      expect(OcrService.splitHeadingNote('子遠明見上', null), '子遠明見上');
      // 一은 큰 글자로 세지 못했을 수 있어 그대로 둔다.
      expect(OcrService.splitHeadingNote('子遠一', 2), '子遠一');
      expect(OcrService.splitHeadingNote('子遠一三', 2, beside: true), '子遠 一三');
    });
  });

  group('사위와 양자 표제', () {
    test('婿 표제는 딸의 기록으로 적고 근거를 남긴다', () {
      final people = JokboParser.parse('婿金遠明 金海人');
      expect(people.single.spouseHanja, '金遠明');
      expect(people.single.gender, 'F');
      expect(people.single.note, contains('婿'));
    });

    test('系子 두 글자 표시를 이름과 나눈다', () {
      expect(OcrService.structuredHeadingCandidate('系子遠明', 2, 2), '系子遠明');
      expect(OcrService.structuredHeadingCandidate('子系遠明', 2, 2), '系子遠明');
    });
  });

  group('이체자와 한글 음', () {
    test('같은 글자의 두 자형으로 갈린 확률을 합친다', () {
      expect(printedHanjaForms['鎮'], '鎭');
      for (final order in [['鎭', '鎮'], ['鎮', '鎭']]) {
        final result = HanjaRecognizer.decode([.7, .25, .01], [1, 2, 3], [...order, '瞋']);
        expect(result.text, '鎭');
        expect(result.lowest, closeTo(.95, .001));
      }
    });

    test('둘 다 쓰이는 자형은 확률만 합치고 읽은 대로 둔다', () {
      for (final order in [['彦', '彥'], ['彥', '彦']]) {
        final result = HanjaRecognizer.decode([.7, .25, .01], [1, 2, 3], [...order, '瞋']);
        expect(result.text, order.first);
        expect(result.lowest, closeTo(.95, .001));
      }
    });

    test('서로 다른 글자의 확률은 합치지 않는다', () {
      final result = HanjaRecognizer.decode([.7, .25, .01], [1, 2, 3], ['卒', '辛', '率']);
      expect(result.text, '卒');
      expect(result.lowest, .7);
    });

    HanjaReading row(String text, Map<int, List<String>> others) => HanjaReading(
        [for (final glyph in text.split('')) (text: glyph, score: .99)],
        [for (var i = 0; i < text.length; i++) others[i] ?? const []]);

    test('옆의 한글 음과 어긋난 글자는 후보에서 고치고 확인 대상으로 남긴다', () {
      final result = row('庚子生卒丑卒', {3: ['辛', '率']}).checkedBySounds('경자생신축졸');
      expect(result.text, '庚子生辛丑卒');
      expect(result.glyphs[3].score, lessThan(.8));
    });

    test('후보에 없거나 음이 많이 어긋나면 고치지 않는다', () {
      expect(row('庚子生卒丑卒', {}).checkedBySounds('경자생신축졸').text, '庚子生卒丑卒');
      expect(row('庚子生卒丑卒', {3: ['辛']}).checkedBySounds('가나다신마바').text,
          '庚子生卒丑卒');
      expect(row('庚子生卒丑卒', {3: ['辛']}).checkedBySounds('경자생').text, '庚子生卒丑卒');
    });
  });
}
