import 'dart:collection';

import '../models/person.dart';
import 'genealogy.dart';

/// 가계도에 그릴 한 사람과 그 아래 자손.
class TreeNode {
  TreeNode(this.person);
  final Person person;

  /// 같은 자녀에게 부모로 연결된 다른 인물(자녀의 어머니·아버지).
  final List<Person> coParents = [];
  final List<TreeNode> children = [];

  /// 세대 수나 인원 제한 때문에 그리지 않은 자녀 수.
  int hiddenChildren = 0;
}

class TreeAncestor {
  const TreeAncestor(this.person, this.coParent, this.label);
  final Person person;
  final Person? coParent;
  final String label;
}

class FamilyTreeData {
  const FamilyTreeData(
      {required this.ancestors, required this.root, required this.hasMoreAncestors});

  /// 가장 윗대가 먼저 온다.
  final List<TreeAncestor> ancestors;
  final TreeNode root;
  final bool hasMoreAncestors;
}

/// 사람이 검토해 연결한 관계(fatherId·motherId·childrenIds)만으로 가계도를 만든다.
/// 이름이 같다는 이유로 연결하거나 형제 순서를 추정하지 않는다.
class FamilyTreeBuilder {
  /// [persons]는 기록한 순서로 넣는다. 출생 연도를 모두 알 때만 연도순으로 바꾼다.
  FamilyTreeBuilder(Iterable<Person> persons) {
    for (final p in persons) {
      _byId[p.id] = p;
    }
    for (final p in _byId.values) {
      for (final parentId in {_clean(p.fatherId), _clean(p.motherId)}) {
        if (parentId != null) _link(parentId, p);
      }
    }
    // 부모 쪽에만 남은 연결은 자녀의 같은 자리가 비어 있을 때만 쓴다.
    for (final parent in _byId.values) {
      for (final raw in parent.childrenIds) {
        final child = _byId[raw.trim()];
        if (child == null) continue;
        final slot = switch (parent.gender) {
          'M' => _clean(child.fatherId),
          'F' => _clean(child.motherId),
          _ => _clean(child.fatherId) ?? _clean(child.motherId),
        };
        if (slot == null) {
          _link(parent.id, child);
          _reverse.putIfAbsent(child.id, () => []).add(parent);
        }
      }
    }
    for (final list in _children.values) {
      _sortByKnownBirth(list);
    }
  }

  static const maxPeople = 300;

  final _byId = <String, Person>{}; // 넣은 순서 유지
  final _children = <String, List<Person>>{};
  final _reverse = <String, List<Person>>{};

  static String? _clean(String? id) {
    final value = id?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  void _link(String parentId, Person child) {
    if (parentId == child.id || !_byId.containsKey(parentId)) return;
    final list = _children.putIfAbsent(parentId, () => []);
    if (!list.any((p) => p.id == child.id)) list.add(child);
  }

  static void _sortByKnownBirth(List<Person> list) {
    if (list.any((p) => Genealogy.yearOf(p.birthDateSolar) == null)) return;
    final order = {for (var i = 0; i < list.length; i++) list[i].id: i};
    list.sort((a, b) {
      final byYear = Genealogy.yearOf(a.birthDateSolar)!
          .compareTo(Genealogy.yearOf(b.birthDateSolar)!);
      return byYear != 0 ? byYear : order[a.id]!.compareTo(order[b.id]!);
    });
  }

  List<Person> childrenOf(String id) => _children[id] ?? const [];

  Person? _parent(Person p, {required bool father}) {
    final linked = _byId[_clean(father ? p.fatherId : p.motherId)];
    if (linked != null && linked.id != p.id) return linked;
    for (final parent in _reverse[p.id] ?? const <Person>[]) {
      if (father ? parent.gender != 'F' : parent.gender == 'F') return parent;
    }
    return null;
  }

  int _descendantCount(String id) {
    final seen = {id};
    final queue = Queue<String>()..add(id);
    while (queue.isNotEmpty) {
      for (final child in childrenOf(queue.removeFirst())) {
        if (seen.add(child.id)) queue.add(child.id);
      }
    }
    return seen.length - 1;
  }

  /// 처음 보여 줄 인물: 부모 연결이 없는 사람 가운데 자손이 가장 많은 사람.
  /// 연결이 하나도 없으면 null.
  Person? defaultFocus() {
    Person? best;
    var bestCount = 0;
    for (final p in _byId.values) {
      if (childrenOf(p.id).isEmpty) continue;
      if (_parent(p, father: true) != null || _parent(p, father: false) != null) {
        continue;
      }
      final count = _descendantCount(p.id);
      if (count > bestCount) {
        best = p;
        bestCount = count;
      }
    }
    return best;
  }

  /// [up]대 위, [down]대 아래까지 만든다.
  FamilyTreeData build(Person focus, {required int up, required int down}) {
    final drawn = <String>{focus.id};

    final ancestors = <TreeAncestor>[];
    var current = focus;
    var paternal = true;
    var hasMore = false;
    for (var level = 1; ; level++) {
      final father = _parent(current, father: true);
      final mother = _parent(current, father: false);
      final next = father ?? mother;
      if (next == null || drawn.contains(next.id)) break;
      if (level > up) {
        hasMore = true;
        break;
      }
      if (father == null) paternal = false;
      final other = father != null && mother?.id != father.id ? mother : null;
      drawn.add(next.id);
      final shownOther = other != null && drawn.add(other.id) ? other : null;
      ancestors.insert(0, TreeAncestor(next, shownOther,
          _ancestorLabel(level, paternal)));
      current = next;
    }

    final root = TreeNode(focus);
    final queue = Queue<(TreeNode, int)>()..add((root, 0));
    while (queue.isNotEmpty) {
      final (node, depth) = queue.removeFirst();
      final children = childrenOf(node.person.id);
      if (depth >= down) {
        node.hiddenChildren =
            children.where((c) => !drawn.contains(c.id)).length;
        continue;
      }
      for (final child in children) {
        if (drawn.contains(child.id)) continue; // 잘못된 순환 연결 방지
        if (drawn.length >= maxPeople) {
          node.hiddenChildren++;
          continue;
        }
        drawn.add(child.id);
        final childNode = TreeNode(child);
        node.children.add(childNode);
        queue.add((childNode, depth + 1));
        for (final father in const [true, false]) {
          final other = _parent(child, father: father);
          if (other != null && other.id != node.person.id &&
              !node.coParents.any((p) => p.id == other.id)) {
            node.coParents.add(other);
          }
        }
      }
    }
    return FamilyTreeData(
        ancestors: ancestors, root: root, hasMoreAncestors: hasMore);
  }

  static String _ancestorLabel(int level, bool paternal) {
    if (!paternal) return level == 1 ? '어머니' : '$level대 위';
    return switch (level) {
      1 => '아버지',
      2 => '할아버지',
      3 => '증조부',
      4 => '고조부',
      _ => '$level대 위',
    };
  }
}
