# Wordterm GUI – rebuild notes (desktop first)

Architecture
- `lib/core/`   plain Dart, no Flutter: project model (nested chapters, format 1/2),
                all structural operations, working-copy `Session`, `Workspace` (editing state).
                Port of Wordterm's Go `internal/project` and `internal/storage`.
- `lib/app/`    key-binding parsing, tree flattening, platform helpers.
- `lib/ui/`     thin Flutter layer (welcome screen, navigator, editor, dialogs).
- `legacy/`     the previous read-only implementation, kept for porting the Android/iOS stores.

Edits happen on a local working copy; Save syncs it to the original (refuses if the
original changed outside the app, unless you choose Overwrite).

Tests of the core (no Flutter needed, only a Dart SDK):
    dart run tool/core_tests/core_test.dart      <path to Examples>
    dart run tool/core_tests/workspace_test.dart <path to Examples>
Flutter tests:  flutter test      Static check:  flutter analyze

Not done yet: iOS store, crash recovery of abandoned working copies, typewriter scrolling in focus mode, word-wrap-off option.
abandoned working copies, typewriter scrolling in focus mode, word-wrap-off option.

Android (first version)
- `android/.../MainActivity.kt` is a small SAF bridge: pickProjectFolder, list, read, write (truncating),
  mkdir, delete. `lib/app/saf_store.dart` wraps it as a `ProjectStore`; the same Session/Workspace
  logic as on desktop does the rest (copy to app cache, edit, sync back on Save).
- Narrow screens (< 720 dp) show the navigator in a drawer; rows are larger on touch devices.
- Android back button asks before discarding unsaved changes; going to the background flushes
  the working copy (it is not saved to the original until you press Save).
