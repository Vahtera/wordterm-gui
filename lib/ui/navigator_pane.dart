import 'package:material_ui/material_ui.dart';

import '../app/tree_rows.dart';
import '../core/model.dart';
import '../settings/wordterm_theme.dart';

/// The chapter/scene tree. Selection and collapsing are owned by the parent;
/// this widget only draws and reports taps.
class NavigatorPane extends StatefulWidget {
  const NavigatorPane({
    required this.rows,
    required this.selected,
    required this.current,
    required this.expanded,
    required this.focusNode,
    required this.onKeyEvent,
    required this.onTap,
    required this.onMenu,
    this.rowHeight = 30,
    super.key,
  });

  final List<TreeRow> rows;
  final SceneRef? selected;
  final SceneRef? current;
  final Set<String> expanded;
  final FocusNode focusNode;
  final KeyEventResult Function(FocusNode, KeyEvent) onKeyEvent;
  final void Function(TreeRow row) onTap;
  final void Function(TreeRow row, Offset globalPosition) onMenu;
  final double rowHeight;

  @override
  State<NavigatorPane> createState() => _NavigatorPaneState();
}

class _NavigatorPaneState extends State<NavigatorPane> {
  double get _rowHeight => widget.rowHeight;
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(NavigatorPane old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
    }
  }

  void _ensureVisible() {
    if (!mounted || !_scroll.hasClients) return;
    final i = widget.rows.indexWhere((r) => r.ref == widget.selected);
    if (i < 0) return;
    final top = i * _rowHeight;
    final bottom = top + _rowHeight;
    final pos = _scroll.position;
    if (top < pos.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _scroll.jumpTo(bottom - pos.viewportDimension);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<WordtermThemeColors>();
    final bg = colors?.navigatorBackground == null
        ? theme.colorScheme.surfaceContainerLow
        : Color(colors!.navigatorBackground!);
    final fg = colors?.navigatorForeground == null
        ? theme.colorScheme.onSurface
        : Color(colors!.navigatorForeground!);

    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: widget.onKeyEvent,
      child: Container(
        color: bg,
        child: widget.rows.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'This project is empty.\nUse + to add a chapter.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: fg.withValues(alpha: 0.7)),
                  ),
                ),
              )
            : ListView.builder(
                controller: _scroll,
                itemExtent: _rowHeight,
                itemCount: widget.rows.length,
                itemBuilder: (context, i) => _buildRow(context, widget.rows[i], fg, theme),
              ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, TreeRow row, Color fg, ThemeData theme) {
    final isChapter = row.node.isChapter;
    final selected = row.ref == widget.selected;
    final isCurrent = !isChapter && row.ref == widget.current;
    final hasFocus = widget.focusNode.hasFocus;
    final highlight = theme.colorScheme.primary.withValues(alpha: hasFocus ? 0.28 : 0.14);
    final collapsed = isChapter && !widget.expanded.contains(row.ref.chapter);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        widget.focusNode.requestFocus();
        widget.onTap(row);
      },
      onSecondaryTapDown: (d) {
        widget.focusNode.requestFocus();
        widget.onMenu(row, d.globalPosition);
      },
      onLongPressStart: (d) => widget.onMenu(row, d.globalPosition),
      child: Container(
        color: selected ? highlight : null,
        padding: EdgeInsets.only(left: 8.0 + row.depth * 16.0, right: 8),
        child: Row(
          children: [
            Icon(
              isChapter
                  ? (collapsed ? Icons.chevron_right : Icons.expand_more)
                  : Icons.description_outlined,
              size: 18,
              color: fg.withValues(alpha: 0.8),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                row.node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontWeight: (isChapter || isCurrent) ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            if (isCurrent) Icon(Icons.edit_outlined, size: 14, color: fg.withValues(alpha: 0.7)),
          ],
        ),
      ),
    );
  }
}
