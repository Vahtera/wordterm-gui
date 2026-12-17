# Roadmap and known gaps

Ideas, roughly in the order they are likely to be done:

* New project directly on Nextcloud (today: create the folder there first, or start locally and copy).
* Nextcloud sign-in through the browser (Login Flow v2) instead of an app password.
* **Web version.** The WebDAV store already works over `package:http`, which runs in a browser. Needed:
  an in-memory working copy instead of `dart:io` files, the Nextcloud server must allow the web app's origin
  (CORS), and a plan for credentials in the browser.
* Chapter names with characters like `?` or `:` are impossible because the name *is* the folder name.
  A `dir` field for chapters, like the `file` field of scenes, would fix that, but it is a format change that
  both Wordterm and this app would have to make together.
* Word wrap off. The setting exists but the editor always wraps, so the switch is hidden.
* Windows: try it.
* Mac App Store: App Sandbox plus security-scoped bookmarks (the iOS bridge is the template).
* Creating projects on Android/iOS folders that are not empty is refused; there is no "import" yet.

## Flutter's Material split

Flutter 3.50 moves Material into the separate `material_ui` package, so `package:flutter/material.dart` is
reported as deprecated (info level; it still works). Migration is mechanical:

```sh
dart fix --apply --code=migrate_design_widgets
flutter pub get
```

It adds `material_ui` and rewrites the imports. Do it once the Flutter version used in CI (and by anyone
building the app) is new enough for `material_ui`; before that the new dependency would not resolve.
