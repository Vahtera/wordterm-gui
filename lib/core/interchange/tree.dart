/// The source-neutral description of a manuscript that the readers (Markdown,
/// ePub) produce and the import writer turns into a project.
/// Port of Wordterm's internal/importer/tree.
class TreeNode {
  TreeNode(this.title, {this.folder = false, this.text = '', List<TreeNode>? children})
      : children = children ?? [];
  String title;
  final bool folder; // chapter
  final String text; // scenes only
  final List<TreeNode> children;
}

class Manuscript {
  Manuscript(this.root, {this.author = '', this.keepLayout = false});
  final TreeNode root;
  String author;

  /// Scene text is stored as given, not re-flowed into paragraphs.
  final bool keepLayout;
  final List<String> warnings = [];
}

final _defaultTitle = RegExp(
    r'^\s*(untitled( (document|folder|text))?|new (folder|text|document))?( \d+)?\s*$',
    caseSensitive: false);

bool isDefaultTitle(String title) => _defaultTitle.hasMatch(title);
