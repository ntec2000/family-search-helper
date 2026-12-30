import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/family_tree_builder.dart';
import 'package:flutter_test/flutter_test.dart';

Person p(String id, {String g = 'M', String? f, String? m, String? birth,
        List<String>? kids}) =>
    Person(id: id, gender: g, fatherId: f, motherId: m,
        birthDateSolar: birth, childrenIds: kids);

List<String> ids(TreeNode n) => [for (final c in n.children) c.person.id];

void main() {
  test('위아래 세대 수만큼 만들고 남은 세대를 알린다', () {
    final people = [
      p('a'), p('m', g: 'F'), p('b', f: 'a', m: 'm'), p('c', f: 'b'), p('d', f: 'c'),
    ];
    final builder = FamilyTreeBuilder(people);
    expect(builder.defaultFocus()!.id, 'a');
    final data = builder.build(people[3], up: 2, down: 1);
    expect([for (final a in data.ancestors) (a.person.id, a.coParent?.id, a.label)],
        [('a', 'm', '할아버지'), ('b', null, '아버지')]);
    expect(data.hasMoreAncestors, isFalse);
    expect(ids(data.root), ['d']);
    final short = builder.build(people[3], up: 1, down: 1);
    expect(short.hasMoreAncestors, isTrue);
    final top = builder.build(people[0], up: 1, down: 1);
    expect(top.root.coParents.single.id, 'm');
    expect(top.root.children.single.hiddenChildren, 1);
  });

  test('자녀는 기록 순서이고 출생 연도를 모두 알 때만 연도순이다', () {
    final f = p('f');
    expect(ids(FamilyTreeBuilder([f, p('x', f: 'f', birth: '1920'), p('y', f: 'f')])
        .build(f, up: 0, down: 1).root), ['x', 'y']);
    expect(ids(FamilyTreeBuilder([f, p('x', f: 'f', birth: '1920'), p('y', f: 'f', birth: '1910')])
        .build(f, up: 0, down: 1).root), ['y', 'x']);
  });

  test('부모 쪽 연결은 자녀의 같은 자리가 비었을 때만 쓴다', () {
    final a = p('a', kids: ['x', 'y', '없는 사람']);
    final b = p('b');
    final x = p('x');
    final builder = FamilyTreeBuilder([a, b, x, p('y', f: 'b')]);
    expect(ids(builder.build(a, up: 0, down: 1).root), ['x']);
    expect(ids(builder.build(b, up: 0, down: 1).root), ['y']);
    expect(builder.build(x, up: 1, down: 1).ancestors.single.person.id, 'a');
  });

  test('순환 연결과 많은 인물에서도 멈추지 않는다', () {
    final a = p('a', f: 'b');
    final data = FamilyTreeBuilder([a, p('b', f: 'a')]).build(a, up: 5, down: 5);
    expect(data.ancestors.length + data.root.children.length, 1);
    final top = p('top');
    final many = FamilyTreeBuilder([top, for (var i = 0; i < 400; i++) p('$i', f: 'top')])
        .build(top, up: 0, down: 5);
    expect(many.root.children.length, FamilyTreeBuilder.maxPeople - 1);
    expect(many.root.hiddenChildren, 400 - many.root.children.length);
  });

  test('연결이 없으면 중심 인물을 추정하지 않는다', () {
    expect(FamilyTreeBuilder([p('a'), p('b')]).defaultFocus(), isNull);
  });
}
