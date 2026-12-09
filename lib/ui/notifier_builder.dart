import 'package:flutter/widgets.dart';

import '../core/notifier.dart';

/// Rebuilds [builder] whenever one of [notifiers] fires.
class NotifierBuilder extends StatefulWidget {
  const NotifierBuilder({required this.notifiers, required this.builder, super.key});

  final List<Notifier> notifiers;
  final WidgetBuilder builder;

  @override
  State<NotifierBuilder> createState() => _NotifierBuilderState();
}

class _NotifierBuilderState extends State<NotifierBuilder> {
  @override
  void initState() {
    super.initState();
    for (final n in widget.notifiers) {
      n.addListener(_changed);
    }
  }

  @override
  void didUpdateWidget(NotifierBuilder old) {
    super.didUpdateWidget(old);
    final same = old.notifiers.length == widget.notifiers.length &&
        [for (var i = 0; i < old.notifiers.length; i++) identical(old.notifiers[i], widget.notifiers[i])]
            .every((e) => e);
    if (same) return;
    for (final n in old.notifiers) {
      n.removeListener(_changed);
    }
    for (final n in widget.notifiers) {
      n.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final n in widget.notifiers) {
      n.removeListener(_changed);
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
