import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/jokbo_reading.dart';

void main() {
  group('date', () {
    test('간지·월·일·사건을 한글로 풀어 쓴다', () {
      expect(JokboReading.date('庚申八月三日卒'), '경신년 8월 3일 사망');
      expect(JokboReading.date('甲子十月二十八日卒'), '갑자년 10월 28일 사망');
      expect(JokboReading.date('丁未生'), '정미년 출생');
      expect(JokboReading.date('甲子 生'), '갑자년 출생');
      expect(JokboReading.date('癸巳年正月十五日生'), '계사년 1월 15일 출생');
      expect(JokboReading.date('閏三月初五日卒'), '윤3월 5일 사망');
      expect(JokboReading.date('忌四月十三'), '기일 4월 13일');
      expect(JokboReading.date('四月十三日忌'), '기일 4월 13일');
      expect(JokboReading.date('臘月廿九日卒'), '12월 29일 사망');
    });
    test('끝까지 읽을 수 없으면 추측하지 않는다', () {
      expect(JokboReading.date('甲丑生'), isNull); // 짝이 맞지 않는 간지
      expect(JokboReading.date('三日卒'), isNull); // 월 없는 일
      expect(JokboReading.date('十三月卒'), isNull);
      expect(JokboReading.date('八月三十五日'), isNull);
      expect(JokboReading.date('庚申八月三日卒 墓'), isNull);
      expect(JokboReading.date('卒'), isNull);
      expect(JokboReading.date(''), isNull);
      expect(JokboReading.date(null), isNull);
    });
  });

  group('orientation', () {
    test('좌향을 읽고 방위를 덧붙인다', () {
      expect(JokboReading.orientation('子坐午向'), '자좌오향 (북쪽을 등지고 남쪽을 향함)');
      expect(JokboReading.orientation('卯坐酉向'), '묘좌유향 (동쪽을 등지고 서쪽을 향함)');
      expect(JokboReading.orientation('坤坐'), '곤좌 (남서쪽을 등짐)');
      expect(JokboReading.orientation('辛坐乙向'), '신좌을향 (서쪽을 등지고 동쪽을 향함)');
    });
    test('마주 보지 않는 좌향이나 다른 글자는 null', () {
      expect(JokboReading.orientation('子坐卯向'), isNull);
      expect(JokboReading.orientation('木坐'), isNull);
      expect(JokboReading.orientation('子'), isNull);
    });
  });

  test('any: 매장지 끝의 좌향도 읽는다', () {
    expect(JokboReading.any('墓 蕉洞 子坐'), '자좌 (북쪽을 등짐)');
    expect(JokboReading.any('庚申八月三日卒'), '경신년 8월 3일 사망');
    expect(JokboReading.any('蕉洞'), isNull);
  });
}
