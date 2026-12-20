# Architecture

## Layers

```
lib/ui        widgets: welcome screen, navigator, editor, dialogs
lib/app       platform glue (key chords, folder pickers, Nextcloud account, fonts)
lib/core      everything about projects; plain Dart (dart:io only), no Flutter
```

`lib/core` is a port of Wordterm's Go packages `internal/project` and `internal/storage`, so both apps follow
the same rules. Because it has no Flutter dependency it is tested with plain `dart run` (see
`tool/run_core_tests.sh`).

## The working copy

The app never edits a project in place. Opening a project copies it into a local working copy (a folder in the
app's support directory, so it is always an ordinary file system, whatever the original is). All editing, and
all structural operations (rename, move, delete, ...), happen on that copy and change files and metadata
together, rolling back if anything fails. *Save* synchronises the copy back to the original.

* `Session` owns the working copy and the "baseline": the original as it was at the last sync. Before saving it
  compares the original with the baseline; if they differ, the save is refused (`OriginalChangedException`) and
  the UI asks: Overwrite, Reload, or Cancel.
* Saving writes new and changed files first, then removes stale `.txt` files and emptied folders. Files that
  are not part of the project are never deleted.
* `Workspace` is the state the UI binds to: the project, the current scene's text (flushed to the working copy
  shortly after typing), dirty tracking, word counts, and the operations.
* `Project` holds the operations (add/rename/delete/move/step/indent/outdent) and the format rules (see
  [FORMAT.md](FORMAT.md): display names vs file/folder names, unique names, depth limit 5). A chapter is
  identified by the *names* along its path (`SceneRef.chapter`, "/"-separated); its folder is looked up through the
  tree (`Meta.dirPath`), because folder names can differ from names.

## Stores

A `ProjectStore` is the original: five dumb operations (`list`, `read`, `write`, `mkdir`, `delete`). A session
only needs these, so supporting a new place means implementing one class.

| Store | Where | Notes |
|---|---|---|
| `DirStore` | a normal folder | desktop |
| `SafStore` | Android SAF folder, iOS security-scoped folder | `lib/app/saf_store.dart`; native bridge in `MainActivity.kt` and `AppDelegate.swift` (same channel name and calls on both) |
| `WebDavStore` / `NextcloudStore` | a WebDAV server | PROPFIND depth 1, GET, PUT, MKCOL, DELETE; ETags let a save skip files that did not change; retries transient errors; never deletes non-empty folders |

`list()` may return a *fingerprint* per file (the ETag). The session reuses its cached copy of a file when the
fingerprint is unchanged, which makes saving over a network fast.

A recent-projects entry is a *descriptor* string: a plain path, `saf:<base64>` or `dav:<base64>`; the platform
layer turns it back into a store.

## Crash recovery

Next to the working copy the session keeps `baseline/` (a mirror of the original at the last sync) and
`session.json` (descriptor of the original, project name, ETags). At start-up `Session.findRecoverable` lists
leftover sessions that still have unsaved changes; the user can recover or discard each. Because the baseline
survives, a conflict with outside changes is still detected after recovery. A normal close deletes all of it.

## Editor

* One `TextEditingController` for the whole session; a new scene is loaded into it when `textRevision`
  changes, and the field is re-keyed so undo history never crosses scenes.
* Focus mode puts the text in a scroll view with half a screen of padding above and below. After each edit
  or caret move the view is scrolled (using the caret rectangle from `RenderEditable`) so the caret's line
  sits in the middle. When the mode is toggled the editor is rebuilt, so focus is released first; otherwise
  the new field would not open its text-input connection.
* Fonts: `lib/app/fonts.dart` lists the bundled fonts; settings hold the font id, size, line spacing, width.

## Key bindings

`lib/app/keymap.dart` is a port of Wordterm's `internal/settings` (actions, defaults, legacy defaults that
migrate, reserved keys, conflict rules). `chords.dart` parses chord strings; `lib/ui/key_utils.dart` matches
them against Flutter key events. All shortcuts go through a global `HardwareKeyboard` handler, so they work
whatever has the focus, except while a dialog is open.
