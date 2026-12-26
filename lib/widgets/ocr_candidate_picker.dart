import 'package:flutter/material.dart';
import '../services/hanja_dict.dart';
import '../theme/traditional_theme.dart';

/// OCR 인식 결과 한자의 다중 후보를 선택할 수 있는 위젯.
/// 필사본·초서 등 인식이 불확실한 경우 사용자가 직접 수정 가능.
class OcrCandidatePicker extends StatefulWidget {
  final String original;
  final ValueChanged<String> onChanged;
  const OcrCandidatePicker(
      {super.key, required this.original, required this.onChanged});

  @override
  State<OcrCandidatePicker> createState() => _State();
}

class _State extends State<OcrCandidatePicker> {
  late TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.original);
  }

  // 한자가 시각적으로 유사한 후보를 표시 (족보에서 자주 혼동되는 짝, v3.1 확장)
  static const Map<String, List<String>> _confused = {
    '己': ['已', '巳'],
    '已': ['己', '巳'],
    '巳': ['己', '已'],
    '戌': ['戊', '戍'],
    '戊': ['戌', '戍'],
    '戍': ['戌', '戊'],
    '日': ['曰', '目'],
    '曰': ['日'],
    '土': ['士'],
    '士': ['土'],
    '末': ['未'],
    '未': ['末'],
    '太': ['大', '夫'],
    '大': ['太', '犬'],
    '王': ['玉', '主'],
    '玉': ['王', '主'],
    '子': ['字', '孑'],
    '字': ['子'],
    '女': ['母'],
    '母': ['女', '毋'],
    '氏': ['民', '氐'],
    '民': ['氏'],
    '生': ['主', '牛'],
    '卒': ['率', '辛'],
    '墓': ['幕', '慕'],
    '配': ['妃'],
    '父': ['交', '文'],
    '祖': ['租', '組'],
    '曾': ['僧', '增'],
    '外': ['處'],
    '顯': ['濕'],
    '賢': ['腎'],
    '東': ['柬'],
    '炳': ['丙', '柄'],
    '丙': ['炳', '病'],
    '承': ['丞'],
    '烈': ['裂'],
    '勳': ['動'],
    '吉': ['古', '告'],
    '直': ['真', '植'],
    '核': ['該'],
    '格': ['客'],
    '斗': ['頭', '升'],
    '淳': ['醇', '諄'],
    '源': ['原', '湲'],
    '在': ['存'],
    '英': ['映', '央'],
    '俊': ['峻', '駿'],
    '鉉': ['弦', '絃'],
    '萬': ['万'],
    '慶': ['廣'],
    '州': ['洲'],
    '郡': ['群'],
    '面': ['而'],
    '里': ['理', '野'],
    '洞': ['同'],
    '山': ['出'],
    '向': ['何'],
    '坐': ['座'],
  };

  List<String> _candidates(String ch) {
    if (ch.isEmpty) return [];
    return _confused[ch] ?? [];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _ctrl,
          style: const TextStyle(fontSize: 22, letterSpacing: 4),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: '한자 (수정 가능)',
          ),
          onChanged: (v) {
            widget.onChanged(v);
            setState(() {});
          },
        ),
        const SizedBox(height: 8),
        Text('한글 음: ${HanjaDict.instance.toHangul(_ctrl.text)}',
            style: const TextStyle(color: HanjiColors.cheong, fontSize: 14)),
        // v3.1 — 이름이 여러 글자여도 글자마다 혼동 후보를 보여준다.
        for (var i = 0; i < _ctrl.text.runes.length; i++) ...[
          if (_candidates(
                  String.fromCharCode(_ctrl.text.runes.elementAt(i)))
              .isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
                '혼동 가능 후보 (${String.fromCharCode(_ctrl.text.runes.elementAt(i))}):',
                style: const TextStyle(
                    fontSize: 12, color: HanjiColors.mukSoft)),
            Wrap(
              spacing: 8,
              children: _candidates(
                      String.fromCharCode(_ctrl.text.runes.elementAt(i)))
                  .map((c) => ActionChip(
                        label: Text(c, style: const TextStyle(fontSize: 18)),
                        onPressed: () {
                          final chars = _ctrl.text.runes
                              .map(String.fromCharCode)
                              .toList();
                          chars[i] = c;
                          _ctrl.text = chars.join();
                          widget.onChanged(_ctrl.text);
                          setState(() {});
                        },
                      ))
                  .toList(),
            ),
          ],
        ],
      ],
    );
  }
}
