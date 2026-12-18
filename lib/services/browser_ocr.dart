import 'dart:js_interop';

@JS('jokboRecognize')
external JSPromise<JSString> _recognize(JSString path, JSBoolean singleColumn);

Future<String> recognizeInBrowser(String path, {bool singleColumn = false}) async =>
    (await _recognize(path.toJS, singleColumn.toJS).toDart).toDart;


@JS('jokboRecognizeGlyph')
external JSPromise<JSString> _recognizeGlyph(JSString path);

Future<String> recognizeGlyphInBrowser(String path) async =>
    (await _recognizeGlyph(path.toJS).toDart).toDart;


@JS('jokboRecognizeLine')
external JSPromise<JSString> _recognizeLine(JSString path);

/// One horizontal line, read with the horizontal chi_tra model.
Future<String> recognizeLineInBrowser(String path) async =>
    (await _recognizeLine(path.toJS).toDart).toDart;
