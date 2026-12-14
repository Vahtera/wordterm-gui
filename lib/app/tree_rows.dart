import '../core/model.dart';

/// One visible line of the navigator tree.
class TreeRow {
  const TreeRow(this.ref, this.node, this.depth);
  final SceneRef ref; // a chapter ref (scene empty) or a scene ref
  final Node node;
  final int depth;
}

/// Flattens the project tree into the rows that are currently visible
/// (children of chapters that are not in [expanded] are left out; chapters
/// start collapsed).
List<TreeRow> flattenTree(List<Node> chapters, Set<String> expanded) {
  final out = <TreeRow>[];
  void walk(List<Node> kids, String path, int depth) {
    for (final n in kids) {
      if (n.isChapter) {
        final p = joinPath(path, n.name);
        out.add(TreeRow(SceneRef(p), n, depth));
        if (expanded.contains(p)) walk(n.kids, p, depth + 1);
      } else {
        out.add(TreeRow(SceneRef(path, n.file), n, depth));
      }
    }
  }

  walk(chapters, '', 0);
  return out;
}
