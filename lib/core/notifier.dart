/// Minimal change notifier, so the editing logic stays plain Dart (testable
/// without Flutter). The UI subscribes with `NotifierBuilder`.
class Notifier {
  final List<void Function()> _listeners = [];

  void addListener(void Function() l) => _listeners.add(l);
  void removeListener(void Function() l) => _listeners.remove(l);

  void notify() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }
}
