import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/person.dart';
import '../services/image_store.dart';
import '../theme/traditional_theme.dart';

/// 원본 사진에서 인물의 기록이 있는 자리만 크게 보여 준다. 누르면 전체 사진에 자리를
/// 표시한다. 자리는 OCR이 읽은 열의 범위이므로 옆 기록이 조금 함께 보일 수 있다.
class SourceSnippet extends StatefulWidget {
  final Person person;
  final double height;
  const SourceSnippet({super.key, required this.person, this.height = 220});

  static bool available(Person person) =>
      person.sourceArea?.length == 4 && (person.sourceImagePath ?? '').isNotEmpty;

  /// 전체 사진을 열고 [person]의 자리를 붉은 네모로 표시한다.
  static Future<void> showWhole(BuildContext context, Person person) => showDialog<void>(
        context: context,
        builder: (context) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(title: Text('원본 위치 · ${person.displayName}')),
            body: _Loaded(path: person.sourceImagePath!, builder: (image) => InteractiveViewer(
              maxScale: 10,
              child: Center(child: AspectRatio(
                aspectRatio: image.width / image.height,
                child: CustomPaint(size: Size.infinite, painter: _AreaPainter(
                    image, const Rect.fromLTRB(0, 0, 1, 1), person.sourceArea)),
              )),
            )),
          ),
        ),
      );

  @override
  State<SourceSnippet> createState() => _SourceSnippetState();
}

class _SourceSnippetState extends State<SourceSnippet> {
  @override
  Widget build(BuildContext context) {
    final area = widget.person.sourceArea!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        height: widget.height,
        width: double.infinity,
        color: Colors.white,
        child: _Loaded(path: widget.person.sourceImagePath!, builder: (image) {
          const margin = .008;
          final part = Rect.fromLTRB(
              (area[0] - margin).clamp(0, 1), (area[1] - margin).clamp(0, 1),
              (area[2] + margin).clamp(0, 1), (area[3] + margin).clamp(0, 1));
          final aspect = part.width * image.width / (part.height * image.height);
          return InteractiveViewer(maxScale: 6, child: Center(child: AspectRatio(
            aspectRatio: aspect.isFinite && aspect > 0 ? aspect : 1,
            child: Semantics(label: '원본 사진에서 이 인물의 기록이 있는 부분', image: true,
              child: CustomPaint(size: Size.infinite, painter: _AreaPainter(image, part, null))),
          )));
        }),
      ),
      TextButton.icon(
        onPressed: () => SourceSnippet.showWhole(context, widget.person),
        icon: const Icon(Icons.zoom_out_map),
        label: const Text('전체 사진에서 위치 보기'),
      ),
    ]);
  }
}

/// 사진을 한 번만 풀어 여러 곳에서 함께 쓴다.
class _Loaded extends StatefulWidget {
  final String path;
  final Widget Function(ui.Image image) builder;
  const _Loaded({required this.path, required this.builder});
  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  static String? _path;
  static Future<ui.Image>? _shared;
  late Future<ui.Image> _image;

  static Future<ui.Image> _load(String path) {
    if (_path == path && _shared != null) return _shared!;
    _path = path;
    return _shared = () async {
      try {
        final codec = await ui.instantiateImageCodec(await readImageBytes(path));
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } catch (_) {
        // 다음에 다시 열 수 있게 실패한 결과를 남기지 않는다.
        if (_path == path) _path = null;
        rethrow;
      }
    }();
  }

  @override
  void initState() {
    super.initState();
    _image = _load(widget.path);
  }

  @override
  void didUpdateWidget(_Loaded old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _image = _load(widget.path);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ui.Image>(
        future: _image,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('원본 이미지를 읽을 수 없습니다.'));
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          return widget.builder(snapshot.data!);
        },
      );
}

class _AreaPainter extends CustomPainter {
  final ui.Image image;
  final Rect part;
  final List<double>? mark;
  const _AreaPainter(this.image, this.part, this.mark);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(image,
        Rect.fromLTRB(part.left * image.width, part.top * image.height,
            part.right * image.width, part.bottom * image.height),
        Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final box = mark;
    if (box == null) return;
    canvas.drawRect(
        Rect.fromLTRB(box[0] * size.width, box[1] * size.height,
            box[2] * size.width, box[3] * size.height).inflate(3),
        Paint()
          ..color = HanjiColors.ju
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_AreaPainter old) =>
      old.image != image || old.part != part || old.mark != mark;
}
