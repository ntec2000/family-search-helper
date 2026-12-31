import 'package:flutter/material.dart';
import '../services/hanja_dict.dart';

/// 이름 글자마다 인식 모델이 낸 후보를 늘어놓는다. 사람이 고른 글자만 입력칸에 넣는다.
class GlyphChoices extends StatelessWidget {
  final TextEditingController controller;
  final List<List<String>> choices;
  const GlyphChoices({super.key, required this.controller, required this.choices});

  /// 음을 모르는 글자는 글자만 보인다.
  static String _label(String glyph) {
    final sound = HanjaDict.instance.toHangul(glyph);
    return sound == glyph ? glyph : '$glyph $sound';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) {
          final name = value.text;
          // 글자 수가 달라지면 어느 자리의 후보인지 알 수 없다.
          if (choices.isEmpty || name.length != choices.length) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('원본과 맞는 글자를 고르세요. 읽을 수 없으면 □를 고릅니다.'),
              for (var at = 0; at < choices.length; at++)
                Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${at + 1}번째 글자'),
                  for (final glyph in {...choices[at], name[at], '□'})
                    ChoiceChip(
                      label: Text(glyph == '□' ? '□ 불명' : _label(glyph),
                          style: const TextStyle(fontSize: 20)),
                      selected: name[at] == glyph,
                      onSelected: (_) => controller.text = name.replaceRange(at, at + 1, glyph),
                    ),
                ]),
            ]),
          );
        },
      );
}
