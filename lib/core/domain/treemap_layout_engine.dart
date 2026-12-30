import 'dart:ui';

class TreemapNode {
  const TreemapNode({
    required this.id,
    required this.label,
    required this.value,
    required this.avoidableValue,
  });

  final String id;
  final String label;
  final double value;
  final double avoidableValue;
}

class TreemapTile {
  const TreemapTile({
    required this.node,
    required this.rect,
  });

  final TreemapNode node;
  final Rect rect;
}

/// Area-conserving strict linear Treemap layout (Area_i ∝ Amount_i).
class TreemapLayoutEngine {
  const TreemapLayoutEngine._();

  static List<TreemapTile> layout(List<TreemapNode> nodes, Rect bounds) {
    final valid = nodes.where((n) => n.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (valid.isEmpty || bounds.width <= 0 || bounds.height <= 0) {
      return const [];
    }
    return _split(valid, bounds);
  }

  static List<TreemapTile> _split(List<TreemapNode> items, Rect rect) {
    if (items.length == 1) {
      return [TreemapTile(node: items.first, rect: rect)];
    }
    final total = items.fold<double>(0, (s, n) => s + n.value);
    var acc = 0.0;
    var splitIndex = 1;
    for (var i = 0; i < items.length - 1; i++) {
      acc += items[i].value;
      splitIndex = i + 1;
      if (acc >= total * 0.48) break;
    }

    final left = items.sublist(0, splitIndex);
    final right = items.sublist(splitIndex);
    final leftSum = left.fold<double>(0, (s, n) => s + n.value);
    final ratio = total > 0 ? leftSum / total : 0.5;

    if (rect.width >= rect.height) {
      final lw = rect.width * ratio;
      return [
        ..._split(left, Rect.fromLTWH(rect.left, rect.top, lw, rect.height)),
        ..._split(
          right,
          Rect.fromLTWH(rect.left + lw, rect.top, rect.width - lw, rect.height),
        ),
      ];
    } else {
      final lh = rect.height * ratio;
      return [
        ..._split(left, Rect.fromLTWH(rect.left, rect.top, rect.width, lh)),
        ..._split(
          right,
          Rect.fromLTWH(rect.left, rect.top + lh, rect.width, rect.height - lh),
        ),
      ];
    }
  }
}
