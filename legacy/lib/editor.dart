import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../settings/app_settings.dart';

/// A text reader widget that displays scene content in read-only mode
Widget buildTextReader({
  required String text,
  required double fontSize,
  required ReaderTypeface typeface,
  required bool wordWrap,
  required bool focusMode,
}) {
  return Expanded(
    child: SelectionArea(
      child: Text(
        text,
        softWrap: wordWrap,
        style: TextStyle(
          fontFamily: typeface == ReaderTypeface.serif
              ? 'Noto Serif'
              : 'monospace',
          fontFamilyFallback: typeface == ReaderTypeface.serif
              ? const ['serif']
              : const ['monospace'],
          fontSize: fontSize,
          height: 1.65,
        ),
      ),
    ),
  );
}

/// A text editor widget that displays and allows editing of scene content
Widget buildTextEditor({
  required String text,
  required double fontSize,
  required ReaderTypeface typeface,
  required bool wordWrap,
  required bool focusMode,
  required ValueChanged<String>? onChanged,
  FocusNode? focusNode,
}) {
  return Expanded(
    child: SelectionArea(
      child: TextField(
        focusNode: focusNode,
        onChanged: onChanged,
        maxLines: null,
        expands: true,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(
          fontFamily: typeface == ReaderTypeface.serif
              ? 'Noto Serif'
              : 'monospace',
          fontFamilyFallback: typeface == ReaderTypeface.serif
              ? const ['serif']
              : const ['monospace'],
          fontSize: fontSize,
          height: 1.65,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.zero,
        ),
        controller: TextEditingController(text: text),
        textAlignVertical: TextAlignVertical.top,
      ),
    ),
  );
}

/// A focus mode editor that centers the cursor line in the viewport.
class FocusModeEditor extends StatefulWidget {
  const FocusModeEditor({
    super.key,
    required this.text,
    required this.fontSize,
    required this.typeface,
    required this.wordWrap,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  final String text;
  final double fontSize;
  final ReaderTypeface typeface;
  final bool wordWrap;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  @override
  State<FocusModeEditor> createState() => _FocusModeEditorState();
}

class _FocusModeEditorState extends State<FocusModeEditor> {
  late final ScrollController _scrollController;
  late TextStyle _textStyle;
  double _viewportHeight = 0;
  double _viewportWidth = 0;
  int _lastCursorPosition = 0;
  String _lastText = '';

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _textStyle = TextStyle(
      fontFamily: widget.typeface == ReaderTypeface.serif
          ? 'Noto Serif'
          : 'monospace',
      fontFamilyFallback: widget.typeface == ReaderTypeface.serif
          ? const ['serif']
          : const ['monospace'],
      fontSize: widget.fontSize,
      height: 1.65,
    );
    _lastText = '';
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _updateFromController();
        // Scroll after the TextField is laid out
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _scrollToCursor();
          }
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant FocusModeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Handle programmatic text changes (scene navigation)
    if (oldWidget.controller.text != widget.controller.text) {
      _updateFromController();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _scrollToCursor();
        }
      });
    }
  }

  void _updateFromController() {
    _lastText = widget.controller.text;
    _lastCursorPosition = widget.controller.selection.baseOffset;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final newText = widget.controller.text;
    final newSelection = widget.controller.selection;

    final textChanged = _lastText != newText;
    final cursorMoved = _lastCursorPosition != newSelection.baseOffset;

    _lastText = newText;
    _lastCursorPosition = newSelection.baseOffset;

    if (textChanged || cursorMoved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _viewportHeight > 0 && _viewportWidth > 0) {
          if (textChanged) {
            widget.onChanged(newText);
          }
          _scrollToCursor();
        }
      });
    }
  }

  void _scrollToCursor() {
    if (_viewportHeight <= 0 || _viewportWidth <= 0) return;

    final text = widget.controller.text;
    final cursorPosition = _lastCursorPosition;

    if (text.isEmpty) {
      // Scroll to top if text is empty
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.ease,
        );
      }
      return;
    }

    final lineHeight = widget.fontSize * 1.65;

    // Calculate the visual line index where the cursor is
    final cursorLineIndex = _calculateCursorLineIndex(cursorPosition, text, _viewportWidth);

    // Calculate the Y position of that line
    final cursorLineY = cursorLineIndex * lineHeight;

    // Calculate the target scroll position to center the line
    final centerOffset = _viewportHeight / 2;
    final padding = 10.0;
    final targetOffset = cursorLineY - centerOffset + padding;

    // Calculate max scroll based on actual text height
    final totalLines = _calculateLineCount(text, _viewportWidth);
    final maxTextHeight = math.max(totalLines * lineHeight, _viewportHeight);
    final maxOffset = math.max(maxTextHeight - _viewportHeight, 0.0);

    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        targetOffset.clamp(0.0, maxOffset),
        duration: const Duration(milliseconds: 150),
        curve: Curves.ease,
      );
    }
  }

  /// Calculate the visual line index (accounting for word wrap) where the cursor is
  int _calculateCursorLineIndex(int cursorPosition, String text, double viewportWidth) {
    if (cursorPosition <= 0) return 0;
    if (text.isEmpty) return 0;

    // Estimate average character width based on font size
    final avgCharWidth = widget.fontSize * 0.6;
    final charsPerLine = (viewportWidth / avgCharWidth).floor();

    int lineIndex = 0;
    int charIndex = 0;

    for (int i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '\n') {
        lineIndex++;
        charIndex = 0;
      } else {
        charIndex++;
        if (charIndex > charsPerLine) {
          lineIndex++;
          charIndex = 1;
        }
      }

      if (i >= cursorPosition - 1) {
        return math.max(0, lineIndex);
      }
    }

    return math.max(0, lineIndex);
  }

  /// Calculate total number of visual lines (accounting for word wrap)
  int _calculateLineCount(String text, double viewportWidth) {
    if (text.isEmpty) return 1;

    final avgCharWidth = widget.fontSize * 0.6;
    final charsPerLine = (viewportWidth / avgCharWidth).floor();

    int lineCount = 0;
    int charsInCurrentLine = 0;

    for (final char in text.split('')) {
      if (char == '\n') {
        lineCount++;
        charsInCurrentLine = 0;
      } else {
        charsInCurrentLine++;
        if (charsInCurrentLine > charsPerLine) {
          lineCount++;
          charsInCurrentLine = 1;
        }
      }
    }

    return math.max(1, lineCount + 1);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportHeight = constraints.maxHeight;
        _viewportWidth = constraints.maxWidth;

        // Calculate content height based on estimated line count
        final estimatedLines = _calculateLineCount(widget.controller.text, _viewportWidth);
        final lineHeight = widget.fontSize * 1.65;
        final estimatedContentHeight = estimatedLines * lineHeight + 40; // Add padding top/bottom

        // Create a large enough container to allow scrolling
        final contentHeight = math.max(estimatedContentHeight, _viewportHeight);

        return Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: SizedBox(
            height: _viewportHeight,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                height: contentHeight,
                child: TextField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: _textStyle,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.only(top: 20, bottom: 20),
                  ),
                  textAlignVertical: TextAlignVertical.top,
                  readOnly: false,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}