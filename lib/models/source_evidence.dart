/// 인물 후보가 원본 사진의 어디에서 어떤 판독으로 나왔는지. 사람이 확정한 값과 섞지 않는다.
class SourceEvidence {
  /// 원본 사진에서 차지하는 자리: 왼쪽, 위, 오른쪽, 아래(0~1).
  final List<double>? area;

  /// 표제 열의 판독들. 글자마다 [고른 글자, 밀린 후보…] 순서다.
  final List<List<List<String>>> readings;
  const SourceEvidence({this.area, this.readings = const []});

  /// [name]의 글자마다 인식 모델이 낸 후보. 같은 자리의 판독을 찾지 못하면 비어 있다.
  /// 이름의 □는 확실하지 않아 비워 둔 글자이므로 어떤 판독과도 맞는 것으로 본다.
  List<List<String>> candidatesFor(String name) {
    if (name.isEmpty) return const [];
    final unread = !name.contains(RegExp(r'[^□]'));
    for (final reading in readings) {
      // 한 글자도 확실하지 않으면 자리를 맞출 수 없으므로, 표시(子 二)와 이름만 있는
      // 짧은 판독의 끝 글자들만 쓴다.
      if (unread && reading.length > name.length + 3) continue;
      for (var from = reading.length - name.length; from >= 0; from--) {
        var fits = true;
        for (var at = 0; at < name.length && fits; at++) {
          fits = name[at] == '□' || reading[from + at].first == name[at];
        }
        if (fits) {
          return [for (var at = 0; at < name.length; at++) reading[from + at]];
        }
      }
    }
    return const [];
  }

  /// 사진의 일부([crop])만 읽었을 때 그 안의 자리를 원본 사진의 자리로 옮긴다.
  static List<double> within(List<double> crop, List<double> area) {
    final width = crop[2] - crop[0], height = crop[3] - crop[1];
    return [crop[0] + area[0] * width, crop[1] + area[1] * height,
      crop[0] + area[2] * width, crop[1] + area[3] * height];
  }
}
