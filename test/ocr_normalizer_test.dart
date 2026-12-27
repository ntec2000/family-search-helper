import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/ocr_text_normalizer.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/name_list_export.dart';
import 'package:family_search_helper/models/person.dart';

void main() {
  group('OCR 텍스트 정규화 (v3.1)', () {
    test('간체자 → 번체자 (號·顯·慶·東)', () {
      expect(OcrTextNormalizer.normalize('号显庆东'), '號顯慶東');
    });

    test('뜻이 갈리는 글자는 바꾸지 않는다 (后·干)', () {
      expect(OcrTextNormalizer.normalize('出系顯龍后 干支'), '出系顯龍后 干支');
    });

    test('干支 자리 혼동 보정 (己已 → 己巳, 庚戍 → 庚戌)', () {
      expect(OcrTextNormalizer.normalize('己已生 庚戍卒'), '己巳生 庚戌卒');
    });

    test('天干 자리 혼동 보정 (戍子 → 戊子)', () {
      expect(OcrTextNormalizer.normalize('戍子生'), '戊子生');
    });

    test('날짜 자리 혼동 보정 (十月曰 → 十月日)', () {
      expect(OcrTextNormalizer.normalize('己巳十月七曰生'), '己巳十月七日生');
    });

    test('구두점·장식 잡음 제거, 한글 유지', () {
      expect(OcrTextNormalizer.normalize('子海斗。字光顯·최해두'), '子海斗 字光顯 최해두');
    });

    test('간체자로 인식된 족보도 파서가 읽는다', () {
      // 號→号, 顯→显, 慶→庆 으로 인식된 경우
      final list = JokboParser.parse('子海斗 号光显 己已十月初七日生 配庆州金氏');
      expect(list.length, 1);
      final p = list.first;
      expect(p.nameHanja, '海斗');
      expect(p.ho, '光顯');
      expect(p.birthDateLunar, contains('己巳'));
      expect(p.spouseHanja, contains('金氏'));
    });
  });

  group('이름 목록 CSV 내보내기 (v3.1)', () {
    test('헤더와 인물 행, 딸은 ○씨 표기', () {
      final csv = NameListExport.toCsv([
        Person(
          id: '1',
          nameHanja: '海斗',
          nameHangul: '해두',
          surnameHanja: '崔',
          surnameHangul: '최',
          gender: 'M',
          sega: 25,
          relation: '첫째아들',
        ),
        Person(
          id: '2',
          gender: 'F',
          surnameHanja: '李',
          surnameHangul: '이',
          relation: '첫째딸',
          spouseHanja: '權頭',
          spouseHangul: '권두',
        ),
      ]);
      final lines = csv.trim().split('\n');
      expect(lines.length, 3);
      expect(lines[0], contains('이름(한글)'));
      expect(lines[1], contains('최'));
      expect(lines[1], contains('해두'));
      expect(lines[2], contains('이씨'));
      expect(lines[2], contains('권두'));
    });

    test('쉼표가 든 메모는 따옴표로 감싼다', () {
      final csv = NameListExport.toCsv([
        Person(id: '1', gender: 'M', note: '출계, 양자'),
      ]);
      expect(csv, contains('"출계, 양자"'));
    });
  });
}
