import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;

import 'hanja_dict.dart';
import 'printed_hanja_forms.dart';

/// 한 글자의 판독과 모델이 준 확률.
typedef HanjaGlyph = ({String text, double score});

/// 모델 입력: 높이 48, 가로 [width]의 BGR 실수 배열(-1~1). [used]는 그중 사진이
/// 차지하는 비율이며 나머지는 채운 여백이다.
typedef HanjaInput = ({Float32List data, int width, double used});

/// 줄 안의 가로 위치 [at](0~1)에서 나온 후보. [first]는 새 글자의 1순위 판독이다.
typedef GlyphCandidate = ({String text, double score, double at, bool first});

/// 한 줄(또는 세로 한 열)을 읽은 결과.
class HanjaReading {
  final List<HanjaGlyph> glyphs;

  /// 글자마다 1순위에서 밀린 후보. [glyphs]와 차례가 같거나 비어 있다.
  final List<List<String>> others;
  /// 글자마다 줄 안에서 처음 나온 자리(0~1). [glyphs]와 차례가 같거나 비어 있다.
  final List<double> places;
  const HanjaReading(this.glyphs, [this.others = const [], this.places = const []]);

  /// 글자를 같은 간격으로 [cells]칸 늘어놓은 보기에서 한 칸만 읽지 못했으면 그 자리에
  /// □를 넣는다. 어느 칸이 비었는지 분명하지 않으면 그대로 돌려준다.
  HanjaReading withMissingCell(int cells) {
    if (glyphs.length != cells - 1 || places.length != glyphs.length) return this;
    // 보기의 폭은 칸마다 80, 양끝 여백 12씩이다.
    final taken = [for (final place in places)
      ((place * (cells * 80 + 24) - 12) / 80).floor().clamp(0, cells - 1)];
    if (taken.toSet().length != taken.length) return this;
    final empty = [for (var i = 0; i < cells; i++) if (!taken.contains(i)) i].single;
    return HanjaReading([...glyphs]..insert(empty, (text: '□', score: 0)),
        others.length == glyphs.length ? ([...others]..insert(empty, const [])) : others,
        [...places]..insert(empty, (empty * 80 + 52) / (cells * 80 + 24)));
  }

  /// 한자 옆에 인쇄된 한글 음 [sounds]로 자신 없는 글자를 가려낸다.
  ///
  /// 음과 한자의 수가 같고 글자 열에 일곱이 음과 맞을 때만 쓴다. 음이 어긋난 글자에
  /// 한해, 모델이 낸 다른 후보 가운데 음이 맞는 것이 하나뿐이면 그
  /// 후보로 바꾼다. 후보에 없는 글자를 만들어 내지 않는다.
  HanjaReading checkedBySounds(String sounds) {
    if (others.length != glyphs.length || sounds.length != glyphs.length ||
        glyphs.length < 2) {
      return this;
    }
    final dict = HanjaDict.instance;
    bool fits(String hanja, int at) => dict.readingsAll(hanja).any((reading) =>
        withoutInitialRule(reading) == withoutInitialRule(sounds[at]));
    var agreed = 0;
    for (var at = 0; at < glyphs.length; at++) {
      if (fits(glyphs[at].text, at)) agreed++;
    }
    if (agreed < glyphs.length * .7) return this;
    return HanjaReading([
      for (var at = 0; at < glyphs.length; at++)
        if (!fits(glyphs[at].text, at) &&
            others[at].where((other) => fits(other, at)).length == 1)
          (text: others[at].firstWhere((other) => fits(other, at)),
            // 사람이 다시 볼 글자로 남긴다.
            score: .75)
        else glyphs[at],
    ], others, places);
  }

  /// 글자마다 [고른 글자, 밀린 후보…].
  List<List<String>> get choices => [
    for (var at = 0; at < glyphs.length; at++)
      {glyphs[at].text, if (at < others.length) ...others[at]}.toList(),
  ];

  String get text => glyphs.map((glyph) => glyph.text).join();
  double get lowest => glyphs.isEmpty ? 0
      : glyphs.map((glyph) => glyph.score).reduce((a, b) => a < b ? a : b);
  double get average => glyphs.isEmpty ? 0
      : glyphs.fold<double>(0, (sum, glyph) => sum + glyph.score) / glyphs.length;

  static final _foreign = RegExp(r'[぀-ヿA-Za-z]');

  /// 모델 글자표에는 한글이 없다. 한글이 섞인 열은 가나·영문·낮은 확률로
  /// 나타나므로 그때는 기존 엔진의 판독을 쓴다.
  bool get reliable => average >= .9 && lowest >= .3 && !_foreign.hasMatch(text);

  /// 채택한 열에서도 사람이 다시 볼 글자.
  List<String> get doubtful =>
      [for (final glyph in glyphs) if (glyph.score < .8) glyph.text];
}

/// PP-OCRv6 인식 모델로 한문 열을 읽는다. 사진은 기기 밖으로 나가지 않는다.
class HanjaRecognizer {
  HanjaRecognizer._(this._session, this._characters);

  static Future<HanjaRecognizer?>? _shared;
  static Future<HanjaRecognizer?>? _plain;
  static Future<HanjaRecognizer?>? _korean;

  /// 이 기기에서 새 엔진을 쓰지 못한 까닭. 문제가 없으면 null이다. 옛 엔진으로만
  /// 읽으면 훨씬 많이 틀리므로 조용히 넘기지 않고 결과 화면에 알린다.
  static String? get problem => _loadProblem ?? _runProblem;
  static String? _loadProblem;
  static String? _runProblem;

  /// 앞서 읽은 쪽의 계산 실패를 새 쪽의 문제로 알리지 않는다.
  static void startPage() => _loadProblem = _runProblem = null;

  final OrtSession _session;
  final List<String> _characters;

  /// 족보 활자를 흉내 낸 그림으로 더 가르친 모델(tools/hanja_training).
  /// 모델을 쓸 수 없는 기기·브라우저에서는 null이며 기존 엔진만 쓴다.
  /// 잠깐의 메모리 부족으로 실패했을 수 있으므로 다음 쪽에서 다시 연다.
  static Future<HanjaRecognizer?> load() async {
    final loaded = await (_shared ??=
        _load('assets/ocr/ppocrv6_small_jokbo_top3_f32.onnx', 'assets/ocr/ppocrv6_characters.txt'));
    if (loaded == null) _shared = null;
    return loaded;
  }

  /// 더 가르치기 전의 모델. 더 가르친 모델은 한글 사이에 낀 한자를 놓치므로
  /// [MixedColumn]의 글자 칸은 이 모델로 읽는다. 그런 열을 만났을 때만 연다.
  static Future<HanjaRecognizer?> loadPlain() async {
    final loaded = await (_plain ??=
        _load('assets/ocr/ppocrv6_small_top3_f32.onnx', 'assets/ocr/ppocrv6_characters.txt'));
    if (loaded == null) _plain = null;
    return loaded;
  }

  /// 한글·숫자를 읽는 모델. 글자표에 한자가 없어 [MixedColumn]에서 함께 쓴다.
  static Future<HanjaRecognizer?> loadKorean() async {
    final loaded = await (_korean ??=
        _load('assets/ocr/korean_top3_f32.onnx', 'assets/ocr/korean_characters.txt'));
    if (loaded == null) _korean = null;
    return loaded;
  }

  static Future<HanjaRecognizer?> _load(String model, String characterList) async {
    try {
      final characters = (await rootBundle.loadString(characterList)).split('\n');
      return HanjaRecognizer._(
          // 웹 플러그인은 이 값을 주소로 쓰므로 빌드 결과의 실제 경로를 넘긴다.
          await OnnxRuntime().createSessionFromAsset(kIsWeb ? 'assets/$model' : model),
          characters);
    } catch (error) {
      _loadProblem = '$model: $error';
      debugPrint('한자 인식 모델을 열지 못함 · $problem');
      return null;
    }
  }

  /// 세로 열은 왼쪽으로 눕혀 위→아래가 왼쪽→오른쪽이 되게 읽는다.
  Future<HanjaReading?> read(Uint8List image, {required bool vertical}) =>
      _run(image, vertical, (output) =>
          decode(output.scores, output.indices, _characters, used: output.used));

  /// 가로 한 줄에서 위치마다 나온 후보 글자를 모두 돌려준다.
  Future<List<GlyphCandidate>?> candidates(Uint8List image) =>
      _run(image, false, (output) => decodeCandidates(
          output.scores, output.indices, _characters, used: output.used));

  Future<T?> _run<T>(Uint8List image, bool vertical,
      T Function(({List<double> scores, List<double> indices, double used})) use) async {
    OrtValue? input;
    var outputs = <String, OrtValue>{};
    try {
      final prepared = await compute(
          vertical ? prepareVertical : prepareHorizontal, image);
      input = await OrtValue.fromList(prepared.data, [1, 3, 48, prepared.width]);
      outputs = await _session.run({_session.inputNames.first: input});
      return use((
        scores: _numbers(await outputs['scores']!.asFlattenedList()),
        indices: _numbers(await outputs['indices']!.asFlattenedList()),
        used: prepared.used,
      ));
    } catch (error) {
      _runProblem = '$error';
      debugPrint('한자 인식 모델 계산 실패 · $problem');
      return null;
    } finally {
      await input?.dispose();
      for (final value in outputs.values) {
        await value.dispose();
      }
    }
  }

  static List<double> _numbers(List<dynamic> values) =>
      [for (final value in values) (value as num).toDouble()];

  static HanjaInput prepareVertical(Uint8List bytes) => _prepare(bytes, true);
  static HanjaInput prepareHorizontal(Uint8List bytes) => _prepare(bytes, false);

  /// 열 위·아래 끝에 남은 구획선은 一로 읽힌다. 열 폭을 거의 다 채우는 줄만
  /// 지우며, 양옆에 여백이 있는 글자 一은 남긴다.
  static void _eraseRules(img.Image image) {
    const pad = 12; // 열 이미지를 만들 때 더한 여백
    final inner = image.width - pad * 2;
    if (inner < 8 || image.height < 60) return;
    bool ruled(int y) {
      var dark = 0;
      for (var x = pad; x < pad + inner; x++) {
        if (img.getLuminance(image.getPixel(x, y)) < 215) dark++;
      }
      return dark >= inner * .92;
    }
    void erase(Iterable<int> edge) {
      final found = edge.where(ruled).toList();
      for (final y in found) {
        for (final row in [y - 1, y, y + 1]) {
          for (var x = 0; x < image.width; x++) {
            image.setPixelRgb(x, row, 255, 255, 255);
          }
        }
      }
    }
    erase([for (var y = pad - 2; y < pad + 8; y++) y]);
    erase([for (var y = image.height - pad - 8; y < image.height - pad + 2; y++) y]);
  }

  static HanjaInput _prepare(Uint8List bytes, bool vertical) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('열 이미지를 해독할 수 없습니다.');
    if (vertical) _eraseRules(decoded);
    final upright = vertical ? img.copyRotate(decoded, angle: -90) : decoded;
    final width = (upright.width * 48 / upright.height).round().clamp(16, 3200);
    final line = img.copyResize(upright, width: width, height: 48,
        interpolation: upright.height > 48
            ? img.Interpolation.average : img.Interpolation.linear);
    // 짧은 줄은 오른쪽을 중간값(0)으로 채운다.
    final padded = width < 160 ? 160 : width;
    final data = Float32List(3 * 48 * padded);
    const plane = 48;
    for (var y = 0; y < 48; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = line.getPixel(x, y);
        final at = y * padded + x;
        data[at] = pixel.b / 127.5 - 1;
        data[plane * padded + at] = pixel.g / 127.5 - 1;
        data[2 * plane * padded + at] = pixel.r / 127.5 - 1;
      }
    }
    return (data: data, width: padded, used: width / padded);
  }


  /// 모델은 일본식 약자를 먼저 고르는 일이 있다. 족보 인쇄 자형이 후보에 함께
  /// 있을 때만 그 자형을 쓴다. 후보에 없으면 바꾸지 않는다.
  ///
  /// CTC 해독: 0번은 빈칸, 마지막 번호는 띄어쓰기이며 연속한 같은 번호는 한 글자다.
  static HanjaReading decode(
      List<double> scores, List<double> indices, List<String> characters,
      {double used = 1}) {
    const top = 3;
    final places = <double>[];
    final glyphs = <HanjaGlyph>[];
    final others = <List<String>>[];
    var previous = 0;
    for (var at = 0; at + top <= indices.length; at += top) {
      final index = indices[at].toInt();
      if (index != 0 && index != previous && index <= characters.length) {
        var text = characters[index - 1];
        var score = scores[at];
        // 鎮과 鎭은 같은 글자의 두 자형이다. 확률이 둘로 갈려 확실한 글자까지 □로
        // 비우지 않도록 합쳐서 본다.
        for (var other = at + 1; other < at + top; other++) {
          final candidate = indices[other].toInt();
          if (candidate <= 0 || candidate > characters.length ||
              scores[other] < .03) {
            continue;
          }
          final form = characters[candidate - 1];
          if (printedHanjaForms[text] == form) {
            text = form;
          } else if (printedHanjaForms[form] != text &&
              twinHanjaForms[text] != form && twinHanjaForms[form] != text) {
            continue;
          }
          score = math.min(1, score + scores[other]);
        }
        glyphs.add((text: text, score: score));
        places.add((at / top + .5) / (indices.length ~/ top) / used);
        others.add([
          for (var other = at + 1; other < at + top; other++)
            if (indices[other] > 0 && indices[other] <= characters.length &&
                scores[other] >= .005) characters[indices[other].toInt() - 1],
        ]);
      }
      previous = index;
    }
    return HanjaReading(glyphs, others, places);
  }

  /// 칸별로 두 모델을 견주려면 1순위에서 밀린 글자와 위치도 필요하다.
  static List<GlyphCandidate> decodeCandidates(
      List<double> scores, List<double> indices, List<String> characters,
      {double used = 1}) {
    const top = 3;
    final result = <GlyphCandidate>[];
    final steps = indices.length ~/ top;
    var previous = 0;
    for (var step = 0; step < steps; step++) {
      final position = (step + .5) / steps / used;
      for (var rank = 0; rank < top; rank++) {
        final index = indices[step * top + rank].toInt();
        final score = scores[step * top + rank];
        if (index > 0 && index <= characters.length && score > .02) {
          result.add((text: characters[index - 1], score: score, at: position,
              first: rank == 0 && index != previous));
        }
      }
      previous = indices[step * top].toInt();
    }
    return result;
  }
}
