import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfx/pdfx.dart';
import '../models/person.dart';
import '../models/source_evidence.dart';
import '../services/ocr_service.dart';
import '../services/image_store.dart';
import '../services/pdf_import.dart';
import '../widgets/source_image.dart';
import '../services/hanja_recognizer.dart';
import '../services/jokbo_parser.dart';
import '../services/genealogy.dart';
import '../services/surname_review.dart';
import '../widgets/surname_input_dialog.dart';
import '../theme/traditional_theme.dart';
import 'result_screen.dart';
import 'crop_screen.dart';

/// 백그라운드 아이솔레이트에서 실행되는 이미지 전처리.
/// 메인(UI) 스레드를 막지 않도록 compute() 로 분리한다. (ANR 방지)
/// 디코드 실패 시 빈 바이트를 반환하여 호출부에서 예외 처리한다.
Uint8List _processImageBytes(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return Uint8List(0);
  img.Image work = img.bakeOrientation(decoded);
  // v2.9 #3 — '이미지 준비 중' 지연 최소화.
  //  · 느린 cubic 업스케일을 제거(소형 이미지를 키워도 OCR 정확도 향상은 미미하고
  //    처리시간만 크게 늘어남). 큰 이미지만 빠른 선형 보간으로 다운스케일한다.
  //  · 무거운 adjustColor(행렬 연산) 대신 가벼운 grayscale 로 대비를 확보한다.
  final w = work.width;
  if (w > 2400) {
    work = img.copyResize(work,
        width: 2400, interpolation: img.Interpolation.linear);
  } else if (w > 0 && w < 2000) {
    // v3.2 — 작은 사진은 키워 글자 획을 또렷하게 한다.
    // v3.4 — 족보 한 면은 글자가 촘촘해 너비 2000px 미만이면
    // 2000px까지(최대 2배) 키운다. 작은 글자 뭉개짐이 이름 오인식
    // (炳→妖, 東→束 등)의 주요 원인으로 보였다. 실기기 확인 필요.
    final target = w * 2 < 2000 ? w * 2 : 2000;
    work = img.copyResize(work,
        width: target, interpolation: img.Interpolation.cubic);
  }
  try {
    work = img.grayscale(work);
    // v3.1 — 대비 스트레칭: 흐린 인쇄·사진의 밝기 범위를 0~255로 펴서
    // 글자와 배경의 구분을 또렷하게 한다(OCR 정확도 향상).
    // v3.2 — 극단값(먼지·반사광) 한 점에 끌려가지 않게 밝기 히스토그램의
    // 아래·위 0.5% 지점을 기준으로 편다.
    final hist = List<int>.filled(256, 0);
    var total = 0;
    for (final px in work) {
      hist[px.r.toInt().clamp(0, 255)]++;
      total++;
    }
    var lo = 0, hi = 255, acc = 0;
    final cut = total ~/ 200; // 0.5%
    for (var i = 0; i < 256; i++) {
      acc += hist[i];
      if (acc > cut) {
        lo = i;
        break;
      }
    }
    acc = 0;
    for (var i = 255; i >= 0; i--) {
      acc += hist[i];
      if (acc > cut) {
        hi = i;
        break;
      }
    }
    if (hi > lo && (lo > 8 || hi < 247)) {
      final scale = 255.0 / (hi - lo);
      for (final px in work) {
        final v = ((px.r.toInt() - lo) * scale).clamp(0, 255).toInt();
        px.r = v;
        px.g = v;
        px.b = v;
      }
    }
    // v3.2 — 가벼운 샤프닝으로 획 경계를 살린다.
    // v3.4 — 기존 커널(중심 5)은 가는 획을 끊어 오인식을 늘릴 수 있어
    // 중심 3·이웃 -0.5로 약하게 한다.
    work = img.convolution(work,
        filter: const [0, -0.5, 0, -0.5, 3, -0.5, 0, -0.5, 0], div: 1);
  } catch (_) {}
  // v3.4 — JPEG 압축 자국이 획 주변에 남지 않게 PNG로 넘긴다.
  return Uint8List.fromList(img.encodePng(work));
}

class CaptureScreen extends StatefulWidget {
  final String? imagePath;

  /// Optional picker injection for testing cancellation and platform errors.
  final Future<FilePickerResult?> Function()? pdfPicker;

  /// v2.7 — [족보작성] 흐름에서 미리 입력받은 성씨(姓).
  final String? surnameHanja;
  final String? surnameHangul;

  const CaptureScreen({
    super.key,
    this.imagePath,
    this.pdfPicker,
    this.surnameHanja,
    this.surnameHangul,
  });

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

enum _Mode { select, camera }

class _CaptureScreenState extends State<CaptureScreen> {
  CameraController? _camera;
  bool _busy = false;
  String _status = '';

  /// v2.8 — 입력 소스 선택 모드. 진입 시에는 카메라를 자동으로 켜지 않고
  /// [카메라]/[갤러리] 선택 화면을 보여준다. (자동 카메라 구동으로 인한
  /// 화면 멈춤·ANR 방지 + 사용자가 명시적으로 선택)
  _Mode _mode = _Mode.select;

  /// 미리보기로 표시 중인 (촬영·선택한) 이미지 경로.
  String? _previewPath;
  String? _sourcePath;

  /// 판독할 부분이 원본 사진에서 차지하는 자리. 자르지 않았으면 전체다.
  static const _whole = [0.0, 0.0, 1.0, 1.0];
  List<double> _cropArea = _whole;
  String? _sourceDocumentPath;
  int? _sourcePageNumber;
  String? _sourceLabel;
  String _surnameHanja = '';
  String _surnameHangul = '';
  bool _surnameConfirmed = false;

  bool get _hasPresetSurname =>
      _surnameHangul.isNotEmpty || _surnameHanja.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _surnameHanja = (widget.surnameHanja ?? '').trim();
    _surnameHangul = SurnameReview.normalizeHangul(widget.surnameHangul);
    if (_surnameHangul.isEmpty && (widget.surnameHangul ?? '').trim().isEmpty) {
      _surnameHangul = Genealogy.surnameHanjaToHangul[_surnameHanja] ?? '';
    }
    _surnameConfirmed = _surnameHangul.isNotEmpty;
    // 홈에서 이미지를 들고 진입한 경우(레거시)는 바로 미리보기.
    if (widget.imagePath != null) {
      _previewPath = widget.imagePath;
      _sourcePath = widget.imagePath;
    }
    // 그 외에는 선택 화면(_Mode.select)으로 시작 — 카메라 자동 구동 안 함.
  }

  Future<bool> _chooseWorkingSurname({(String, String)? detected}) async {
    final hasCurrent = _surnameHangul.isNotEmpty;
    final selected = await showSurnameInputDialog(context,
        forAnalysis: true,
        initialHangul: hasCurrent ? _surnameHangul : (detected?.$2 ?? ''),
        initialHanja: hasCurrent ? _surnameHanja : (detected?.$1 ?? _surnameHanja));
    if (selected == null || !mounted) return false;
    setState(() {
      _surnameHanja = selected.$1;
      _surnameHangul = selected.$2;
      _surnameConfirmed = true;
    });
    return true;
  }

  /// 사용자가 [카메라로 촬영] 을 선택했을 때만 카메라를 초기화한다.
  Future<void> _useCamera() async {
    if (kIsWeb) {
      await _pickFromGallery(source: ImageSource.camera);
      return;
    }
    setState(() {
      _mode = _Mode.camera;
      _status = '카메라 준비 중...';
    });
    try {
      final perm = await Permission.camera.request();
      if (!perm.isGranted) {
        if (mounted) {
          setState(() =>
              _status = '카메라 권한이 없습니다. [갤러리에서 선택] 을 이용해 주세요.');
        }
        return;
      }
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) {
          setState(() =>
              _status = '사용 가능한 카메라가 없습니다. [갤러리에서 선택] 을 이용해 주세요.');
        }
        return;
      }
      final camera = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final c = CameraController(camera, ResolutionPreset.veryHigh,
          enableAudio: false);
      await c.initialize();
      if (!mounted) return;
      setState(() {
        _camera = c;
        _status = '';
      });
    } catch (e) {
      if (mounted) {
        setState(() => _status = '카메라 초기화 오류: $e\n[갤러리에서 선택] 을 이용해 주세요.');
      }
    }
  }

  Future<void> _shoot() async {
    if (_camera == null) return;
    setState(() => _busy = true);
    try {
      final f = await _camera!.takePicture();
      final source = await persistSourceImage(f.path);
      if (!mounted) return;
      setState(() {
        _previewPath = source;
        _sourcePath = source;
        _cropArea = _whole;
        _sourceDocumentPath = null;
        _sourcePageNumber = null;
        _sourceLabel = '카메라 촬영';
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '촬영 오류: $e';
        });
      }
    }
  }

  /// 갤러리 이미지 선택. 선택하면 미리보기로 표시.
  Future<void> _pickFromGallery({ImageSource source = ImageSource.gallery}) async {
    if (_busy) return;
    try {
      final x = await ImagePicker().pickImage(
        source: source,
      );
      if (x != null && mounted) {
        final sourcePath = await persistSourceImage(x.path);
        if (!mounted) return;
        setState(() {
          _previewPath = sourcePath;
          _sourcePath = sourcePath;
          _cropArea = _whole;
          _sourceDocumentPath = null;
          _sourcePageNumber = null;
          _sourceLabel = x.name;
          _status = '';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _status = '이미지를 불러오지 못했습니다: $e');
      }
    }
  }

  Future<void> _cropImage() async {
    final path = _previewPath;
    if (path == null || _busy) return;
    var chosen = _whole;
    final cropped = await Navigator.push<String?>(
      context,
      MaterialPageRoute(builder: (_) => CropScreen(imagePath: path,
          onArea: (area) => chosen = area)),
    );
    if (cropped != null && cropped.isNotEmpty && mounted) {
      setState(() {
        _previewPath = cropped;
        // 자른 것을 다시 자를 수 있으므로 원본 기준으로 이어서 계산한다.
        _cropArea = SourceEvidence.within(_cropArea, chosen);
      });
    }
  }

  Future<void> _readGlyph() async {
    final path = _previewPath;
    if (path == null || _busy) return;
    final cropped = await Navigator.push<String?>(
      context, MaterialPageRoute(builder: (_) => CropScreen(imagePath: path)));
    if (cropped == null || cropped.isEmpty || !mounted) return;
    setState(() { _busy = true; _status = '선택한 글자 판독 중...'; });
    try {
      final candidate = (await OcrService.recognizeGlyph(cropped)).trim();
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('한 글자 재판독 후보'),
        content: SelectableText(candidate.isEmpty
            ? '글자를 읽지 못했습니다. 획 전체가 포함되도록 영역을 다시 선택하세요.'
            : '$candidate\n\n원본과 대조한 뒤 필요한 글자를 복사해 검수 화면에 입력하세요.'),
        actions: [
          if (candidate.isNotEmpty)
            TextButton(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: candidate));
              if (ctx.mounted) Navigator.pop(ctx);
            }, child: const Text('후보 복사')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('닫기')),
        ],
      ));
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('재판독 실패'),
        content: Text('$error'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('확인'))],
      ));
    } finally {
      if (mounted) setState(() { _busy = false; _status = ''; });
    }
  }

  Future<void> _pickPdf() async {
    if (_busy) return;
    setState(() { _busy = true; _status = 'PDF 파일 선택 중...'; });
    PdfDocument? document;
    try {
      // Keep the picker inside the guarded operation: web/plugin errors must
      // release the busy state and leave the previous source untouched.
      final selection = await (widget.pdfPicker?.call() ??
          FilePicker.platform.pickFiles(type: FileType.custom,
              allowedExtensions: ['pdf'], withData: true));
      if (!mounted) return;
      if (selection == null) {
        setState(() => _status = '');
        return;
      }
      final file = selection.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _status = 'PDF 파일을 읽을 수 없습니다. 다른 파일을 선택하세요.');
        return;
      }
      setState(() => _status = 'PDF 페이지 준비 중...');
      document = await PdfDocument.openData(bytes);
      if (!mounted) return;
      var selectedPage = 1;
      final pageNumber = await showDialog<int>(context: context, builder: (ctx) =>
          StatefulBuilder(builder: (ctx, update) => AlertDialog(
            title: const Text('분석할 PDF 페이지'),
            content: DropdownButton<int>(value: selectedPage,
              items: [for (var i = 1; i <= document!.pagesCount; i++)
                DropdownMenuItem(value: i, child: Text('$i / ${document.pagesCount}쪽'))],
              onChanged: (value) => update(() => selectedPage = value ?? 1)),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
              FilledButton(onPressed: () => Navigator.pop(ctx, selectedPage), child: const Text('페이지 선택'))],
          )));
      if (pageNumber == null) {
        if (mounted) setState(() => _status = '');
        return;
      }
      final rendered = await renderPdfPage(document, pageNumber);
      final original = await storeImageBytes(bytes, temporary: false, extension: 'pdf');
      final image = await storeImageBytes(rendered, temporary: false, extension: 'png');
      if (mounted) {
        setState(() {
          _previewPath = image; _sourcePath = image; _cropArea = _whole;
          _sourceDocumentPath = original; _sourcePageNumber = pageNumber;
          _sourceLabel = '${file.name} · $pageNumber쪽'; _status = '';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'PDF를 불러오지 못했습니다. 파일 선택 권한·암호·손상 여부를 확인하세요.\n$error');
    } finally {
      try {
        await document?.close();
      } catch (_) {
        // Cleanup must not hide an import error or leave input locked.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// ML Kit 네이티브 디코더 크래시 방지 + 인식 정확도 향상 전처리.
  /// v2.8 — 무거운 디코드/리사이즈/색보정은 백그라운드 아이솔레이트(compute)에서
  /// 수행하여 UI 스레드 멈춤(ANR)을 막는다.
  Future<String> _normalizeImage(String path) async {
    final bytes = await readImageBytes(path);
    final jpg = await compute(_processImageBytes, bytes);
    if (jpg.isEmpty) {
      throw Exception('지원하지 않는 이미지 형식이거나 파일이 손상되었습니다');
    }
    return storeImageBytes(jpg);
  }

  /// 사용자가 명시적으로 "한자 인식 시작" 을 눌렀을 때만 호출.
  Future<void> _runOcr() async {
    final path = _previewPath;
    if (path == null || _busy) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _status = '이미지 준비 중...';
    });
    try {
      final safePath = await _normalizeImage(path);

      if (!mounted) return;
      setState(() => _status = '한자 인식 중...');
      final ocr = await OcrService.recognizeBest(
        safePath,
        originalPath: path,
        onProgress: (status) {
          if (mounted) setState(() => _status = status);
        },
      );

      if (!mounted) return;
      if (!_surnameConfirmed) {
        setState(() => _status = '작업할 족보 성씨 확인 중...');
        final detected = JokboParser.detectWorkingSurname([ocr.text, ...ocr.alternatives]);
        if (!await _chooseWorkingSurname(detected: detected)) {
          if (mounted) {
            setState(() { _busy = false; _status = '성씨를 확인한 뒤 다시 분석하세요.'; });
          }
          return;
        }
      }
      if (!mounted) return;
      setState(() => _status = '족보 정보 분석 중...');
      final regions = ocr.regionTexts.isEmpty ? [ocr.text] : ocr.regionTexts;
      final unparsedRegions = JokboParser.unparsedRegions(regions);
      final persons = JokboParser.parseRegions(
        regions,
        // OCR 전처리본은 인식용이고, 결과가 가리키는 출처는 사용자의 원본이다.
        sourceImagePath: _sourcePath ?? path,
        clanHanjaOverride: _surnameHanja,
        clanHangulOverride: _surnameHangul,
        generationLabels: ocr.generationLabels,
        evidence: ocr.evidence,
      );
      for (final person in persons) {
        final area = person.sourceArea;
        if (area != null) person.sourceArea = SourceEvidence.within(_cropArea, area);
      }
      final comparisonNames = JokboParser.reviewAlternativeNames(
          ocr.wholePageAlternatives, persons,
          clanHanja: _surnameHanja, clanHangul: _surnameHangul);
      for (final person in persons) {
        person.sourceDocumentPath = _sourceDocumentPath;
        person.sourcePageNumber = _sourcePageNumber;
        person.reasonStatement = '출처: ${_sourceLabel ?? '선택한 족보 이미지'}. '
            '작업 성씨: $_surnameHangul. OCR 후보 · 원문 대조 필요.';
      }

      // OCR 후보는 검토 전 데이터베이스에 자동 저장하지 않습니다.
      // 사용자가 결과 화면에서 인물 후보를 확인하고 저장합니다.

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ResultScreen(
              rawText: [ocr.text, ...ocr.alternatives.map((text) =>
                  '\n[OCR 비교 결과 · 전체/세로 열]\n$text')].join('\n'),
              persons: persons, unparsedRegions: unparsedRegions,
              comparisonNames: comparisonNames,
              imagePath: _sourcePath ?? path,
              engineProblem: HanjaRecognizer.problem,
              unreadRows: ocr.unreadRows,
              sourceDocumentPath: _sourceDocumentPath,
              sourcePageNumber: _sourcePageNumber),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '';
      });
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('인식 오류'),
          content: Text('이미지를 처리하는 중 문제가 발생했습니다.\n'
              '다른 사진으로 다시 시도하거나, 직접 입력을 이용해 주세요.\n\n[$e]'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('확인'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _manualEntry() async {
    if (_busy) return;
    if (!_surnameConfirmed && !await _chooseWorkingSurname()) return;
    if (!mounted) return;
    var draft = '';
    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (_, refresh) => AlertDialog(
        title: const Text('족보 판독문 직접 입력'),
        content: SizedBox(width: 540, child: TextField(
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(
            labelText: '판독문',
            hintText: '한 사람씩 한 줄에 입력하세요. 예: 子格 21世 壬辰生',
          ),
          onChanged: (value) => refresh(() => draft = value),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('한 사람 직접 입력')),
          FilledButton(
            onPressed: draft.trim().isEmpty ? null : () => Navigator.pop(ctx, draft),
            child: const Text('판독문 검토'),
          ),
        ],
      )),
    );
    if (input == null || !mounted) return;
    final imagePath = _sourcePath ?? _previewPath;
    final lines = input.split(RegExp(r'\r?\n')).where((line) => line.trim().isNotEmpty).toList();
    final persons = input.isEmpty
        ? [Person(id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
            surnameHanja: _surnameHanja.isEmpty ? null : _surnameHanja,
            surnameHangul: _surnameHangul, sourceImagePath: imagePath)]
        : JokboParser.parseRegions(lines, sourceImagePath: imagePath,
            clanHanjaOverride: _surnameHanja, clanHangulOverride: _surnameHangul);
    for (final person in persons) {
      person.sourceDocumentPath = _sourceDocumentPath;
      person.sourcePageNumber = _sourcePageNumber;
      if (input.isNotEmpty) {
        person.reasonStatement = [
          if (_sourceLabel != null) '출처: $_sourceLabel',
          '사용자 입력 판독문 · 원본 대조 필요',
        ].join(' · ');
      }
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ResultScreen(
        rawText: input, persons: persons, imagePath: imagePath ?? '',
        unparsedRegions: JokboParser.unparsedRegions(lines),
        sourceDocumentPath: _sourceDocumentPath, sourcePageNumber: _sourcePageNumber)));
  }

  /// 다시 선택: 미리보기를 지우고 소스 선택 화면으로 되돌린다.
  void _retake() {
    if (widget.imagePath != null) {
      Navigator.pop(context);
      return;
    }
    _camera?.dispose();
    setState(() {
      _previewPath = null;
      _cropArea = _whole;
      _sourcePath = null;
      _sourceDocumentPath = null;
      _sourcePageNumber = null;
      _sourceLabel = null;
      _camera = null;
      _status = '';
      _mode = _Mode.select;
    });
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasPreview = _previewPath != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(hasPreview ? '이미지 확인' : '족보 이미지 입력'),
        actions: [
          if (!hasPreview)
            IconButton(tooltip: '직접 입력', icon: const Icon(Icons.edit),
                onPressed: _busy ? null : _manualEntry),
          TextButton.icon(
          onPressed: _busy ? null : () => _chooseWorkingSurname(),
          icon: const Icon(Icons.drive_file_rename_outline),
          label: Text(_surnameConfirmed ? '성씨: $_surnameHangul' : '성씨 입력'),
        )],
      ),
      body: Stack(
        children: [
          if (hasPreview)
            Positioned.fill(
              child: Container(
                color: Colors.black,
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 6.0,
                  panEnabled: true,
                  child: SourceImage(_previewPath!),
                ),
              ),
            )
          else if (_mode == _Mode.camera &&
              _camera != null &&
              _camera!.value.isInitialized)
            Positioned.fill(child: CameraPreview(_camera!))
          else if (_mode == _Mode.camera)
            // 카메라 준비 중 / 오류 — 안내 + 갤러리 폴백
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_status.isNotEmpty) ...[
                      const Icon(Icons.photo_camera_outlined,
                          size: 64, color: HanjiColors.mukSoft),
                      const SizedBox(height: 12),
                      Text(_status, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _pickFromGallery,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('갤러리에서 선택'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () =>
                            setState(() => _mode = _Mode.select),
                        child: const Text('처음으로'),
                      ),
                    ] else
                      const CircularProgressIndicator(),
                  ],
                ),
              ),
            )
          else
            // v2.8 — 입력 소스 선택 화면 (카메라 / 갤러리)
            _SourceSelect(
              presetLine: _hasPresetSurname
                  ? '적용 성씨: '
                      '${_surnameHanja.isNotEmpty ? '$_surnameHanja ' : ''}'
                      '$_surnameHangul'
                  : null,
              onCamera: _useCamera,
              onGallery: _pickFromGallery,
              onPdf: _pickPdf,
              status: _status,
            ),

          // 미리보기 상태의 하단 동작 버튼
          if (hasPreview && !_busy)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                color: Colors.black.withValues(alpha: 0.55),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_hasPresetSurname)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '적용 성씨: ${_surnameHanja.isNotEmpty ? '$_surnameHanja ' : ''}$_surnameHangul',
                          style: const TextStyle(
                              color: HanjiColors.hanji, fontSize: 13),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _cropImage,
                            icon: const Icon(Icons.crop,
                                color: HanjiColors.hanji),
                            label: const Text('영역 선택 (자르기)',
                                style: TextStyle(color: HanjiColors.hanji)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: OutlinedButton.icon(
                      onPressed: _readGlyph,
                      icon: const Icon(Icons.find_in_page_outlined, color: HanjiColors.hanji),
                      label: const Text('한 글자 영역 재판독',
                          style: TextStyle(color: HanjiColors.hanji)),
                    )),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _runOcr,
                        icon: const Icon(Icons.text_fields),
                        label: const Text('한자 인식 시작',
                            style: TextStyle(fontSize: 16)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _retake,
                            icon: const Icon(Icons.refresh,
                                color: HanjiColors.hanji),
                            label: const Text('다시 선택',
                                style: TextStyle(color: HanjiColors.hanji)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _manualEntry,
                            icon: const Icon(Icons.edit,
                                color: HanjiColors.hanji),
                            label: const Text('직접 입력',
                                style: TextStyle(color: HanjiColors.hanji)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          if (_busy)
            Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: HanjiColors.hanji),
                    const SizedBox(height: 16),
                    Text(_status,
                        style: const TextStyle(
                            color: HanjiColors.hanji, fontSize: 16)),
                  ],
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: (_mode == _Mode.camera &&
              !hasPreview &&
              _camera != null &&
              _camera!.value.isInitialized &&
              !_busy)
          ? FloatingActionButton.large(
              onPressed: _shoot,
              child: const Icon(Icons.camera_alt, size: 32),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}

/// 입력 소스(카메라/갤러리) 선택 화면.
class _SourceSelect extends StatelessWidget {
  final String status;
  final String? presetLine;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onPdf;
  const _SourceSelect({
    required this.presetLine,
    required this.onCamera,
    required this.onGallery,
    required this.onPdf,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.menu_book, size: 72, color: HanjiColors.muk),
            const SizedBox(height: 12),
            const Text('족보 이미지 입력',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: HanjiColors.muk)),
            const SizedBox(height: 6),
            const Text('이미지·PDF를 선택하거나 카메라로 촬영하세요.\n분석 후 내용과 가족관계를 검토하고 저장합니다.',
                textAlign: TextAlign.center,
                style: TextStyle(color: HanjiColors.mukSoft)),
            if (presetLine != null) ...[
              const SizedBox(height: 10),
              Text(presetLine!,
                  style: const TextStyle(
                      color: HanjiColors.ju, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 28),
            if (status.isNotEmpty) Text(status, textAlign: TextAlign.center),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onCamera,
                icon: const Icon(Icons.photo_camera, size: 24),
                label: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('카메라로 촬영', style: TextStyle(fontSize: 17)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onGallery,
                icon: const Icon(Icons.photo_library_outlined, size: 24),
                label: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('갤러리에서 선택', style: TextStyle(fontSize: 17)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: onPdf, icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Padding(padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('PDF에서 페이지 선택', style: TextStyle(fontSize: 17))))),
          ],
        ),
      )),
    );
  }
}

