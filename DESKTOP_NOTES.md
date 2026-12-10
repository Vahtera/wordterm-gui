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

macOS / iOS / iPadOS (first version, untested)
- macOS: the app runs *unsandboxed* (entitlements: app-sandbox = false) so a recent project can be
  reopened after a restart without security-scoped bookmarks. A Mac App Store build would need the
  sandbox plus bookmarks (the iOS bridge shows how). Cmd acts as Ctrl for the key bindings.
- iOS/iPadOS: `ios/Runner/AppDelegate.swift` is the same small bridge as on Android (pick a folder in
  Files, list/read/write/mkdir/delete through NSFileCoordinator, folder remembered as a bookmark).
  Dart channel name for both: wordterm_gui/folder_store.
- Needs signing set up in Xcode: open ios/Runner.xcworkspace (or macos/Runner.xcworkspace), select the
  Runner target > Signing & Capabilities, choose your Team and use a unique bundle identifier.
  The iPad needs Developer Mode switched on. Then: flutter run -d macos / flutter run -d <iPad name>.

Nextcloud / WebDAV
- `lib/core/webdav_store.dart` (pure Dart): PROPFIND Depth 1, GET, PUT, MKCOL, DELETE. Uses ETags so a save
  only downloads/uploads what changed. Never deletes a non-empty folder (WebDAV DELETE is recursive).
- `lib/core/dav_transport.dart`: tiny HTTP interface. App: `lib/app/http_dav_transport.dart` (package:http,
  also works in a browser). Tests: `tool/core_tests/fake_dav.dart` is a fake server.
- `lib/app/nextcloud.dart`: app password in secure storage (Keychain/Keystore/libsecret).
  Linux build needs:  sudo apt install libsecret-1-dev libjsoncpp-dev
- Run the tests:  dart run tool/core_tests/webdav_test.dart <Examples>   (also dav_account_test.dart)
- Not done: creating a *new* project on Nextcloud, Nextcloud Login Flow v2 (sign in through the browser).

Web version (idea, not started)
- The WebDAV store already works over package:http, which runs in a browser.
- Blockers: (1) core uses dart:io for the working copy (needs an in-memory file system on web),
  (2) the Nextcloud server must send CORS headers for the web app's address, (3) credentials in the browser.
