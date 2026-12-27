import 'dart:io';
import 'dart:ui' show Rect;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'jokbo_rules.dart';

/// Google ML Kit 기반 한자 OCR (온디바이스 · 무료)
///
/// v3.2 — 세로쓰기 읽기 순서를 블록 단위가 아니라 요소(글자/단어 상자)
/// 단위로 다시 정렬한다. 족보는 가장 오른쪽 열부터 읽고, 열 안에서는
/// 위→아래로 읽는다. ML Kit이 돌려주는 블록 순서는 가로쓰기 기준이라
/// 세로 족보에서는 인물 순서가 섞일 수 있었다.
class OcrService {
  static final TextRecognizer _recognizer =
      TextRecognizer(script: TextRecognitionScript.chinese);

  /// 이미지 경로에서 한자 텍스트 추출(세로쓰기 읽기 순서).
  static Future<OcrResult> recognize(String imagePath) async {
    final input = InputImage.fromFile(File(imagePath));
    final result = await _recognizer.processImage(input);

    final elements = <_BoxedText>[];
    for (final block in result.blocks) {
      for (final line in block.lines) {
        for (final element in line.elements) {
          final text = element.text.trim();
          if (text.isEmpty) continue;
          elements.add(_BoxedText(text, element.boundingBox));
        }
      }
    }

    final String text;
    if (elements.isEmpty) {
      text = result.blocks.map((b) => b.text).join('\n');
    } else {
      final ordered = JokboRules.sortVertical<_BoxedText>(
        elements,
        left: (e) => e.box.left,
        top: (e) => e.box.top,
        width: (e) => e.box.width,
        height: (e) => e.box.height,
      );
      final buf = StringBuffer();
      double? prevCenterX;
      for (final e in ordered) {
        final cx = e.box.left + e.box.width / 2;
        if (prevCenterX != null && (prevCenterX - cx).abs() > e.box.width) {
          buf.writeln();
        }
        buf.write(e.text);
        prevCenterX = cx;
      }
      text = buf.toString();
    }

    return OcrResult(text: text, rawBlocks: result.blocks);
  }

  static Future<void> dispose() async {
    await _recognizer.close();
  }
}

class _BoxedText {
  final String text;
  final Rect box;
  const _BoxedText(this.text, this.box);
}

class OcrResult {
  final String text;
  final List<TextBlock> rawBlocks;
  OcrResult({required this.text, required this.rawBlocks});
}
