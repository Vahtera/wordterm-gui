> **Historical.** This is the original specification of the first, read-only version. It is kept for reference
> only; the current design is described in [../ARCHITECTURE.md](../ARCHITECTURE.md).

# wordterm-gui: Project Spec

A Flutter (Dart) companion app for Wordterm. This spec is written as a prompt for GitHub Copilot, in phases, like the Wordterm spec. Working title: wordterm-gui. License: GPLv3, same as Wordterm.

## 1. Goal

A graphical app that opens Wordterm projects, for people who dislike terminals or use platforms without one. The first version is **read-only**. The long-term goal is **100% feature parity with Wordterm**, added in later phases (section 9).

One codebase must build for:

- macOS: arm64 only
- Linux: x86\_64 and arm64
- Windows: x86\_64 and arm64
- iPadOS (priority) and iOS
- Android (minimum Android 10 must work)

Development happens in VS Code with the Flutter and Dart extensions. Linux desktop is the primary day-to-day test target.

## 2. Non-negotiable rules

1. **Never write to a project folder** in the read-only versions. No temp files, lock files, or "last opened" updates inside the project. Remembering the last scene is stored in the app's own settings, not in the project JSON.
2. **Be tolerant.** Ignore unknown JSON keys. A missing `.txt` file for a listed scene shows an empty scene with a small warning, not a crash.
3. **Trust the JSON for names and order**, never the folder listing.
4. All file access goes through a storage interface (section 5), so mobile folder access can be swapped in without touching the UI.
5. Plain-text content is UTF-8. Treat CRLF and LF both as line breaks when reading.
6. Keep the UI simple, quiet and distraction-free, in the spirit of Wordterm.

## 3. Wordterm project format (as read by this app)

A project is a folder containing **exactly one `.json` file**:

```
Example/
├── Example.json
├── Chapter1/
│   ├── Scene1.txt
│   └── Test.txt
└── Chapter II/
    ├── Test_2.txt
    └── Test2.txt
```

Sample metadata file:

```json
{
  "format_version": 1,
  "name": "Example",
  "author": "...",
  "author_info": "",
  "last_opened_scene": { "chapter": "Chapter C", "scene": "NextCloud" },
  "chapters": [
    { "name": "Chapter1", "scenes": ["Scene1", "Test"] },
    { "name": "Chapter II",
      "scenes": [ { "name": "Test", "file": "Test_2" }, "Test2" ] }
  ]
}
```

Rules:

- `format_version` is an integer. This app understands version 1. For a higher version, still try to open the project but show a clear warning.
- `chapters` is an ordered list. Each chapter has a `name` and an ordered `scenes` list.
- A scene is either a **string** (display name, and the file is `<name>.txt`) or an **object** `{ "name": ..., "file": ... }` where `file` is the file name without `.txt`. Always display `name`, always read `file`.
- Scene names are only unique within a chapter. The same scene name can appear in different chapters.
- `last_opened_scene` refers to a chapter and scene by name. It may refer to something that no longer exists, so fall back to the first scene.
- Scene files are in the chapter's folder, which is assumed to have the same name as the chapter. **To confirm against Wordterm's source:** whether chapter folder names can ever differ from the chapter name, and how characters that are illegal in file names are handled.
- If the folder has zero or more than one `.json` file, show a clear error explaining that.

## 4. Architecture

Suggested layout:

```
lib/
  main.dart
  models/        Project, Chapter, Scene (immutable), parsing
  storage/       ProjectSource interface + implementations
  state/         app state (use Riverpod or Provider, keep it small)
  ui/            screens and widgets, adaptive layout helpers
  settings/      app settings, themes
test/            unit tests for parsing and word counts
```

Key points:

- `models` is pure Dart with no Flutter or `dart:io` imports, fully unit tested, including both scene forms, unknown keys, missing fields and a bad `format_version`.
- `ProjectSource` is an abstract interface: list files in a folder, read a file as text, find the single `.json`. The first implementation uses `dart:io` (desktop, and iOS or Android app-local folders). **Android Storage Access Framework and iOS security-scoped bookmarks do not work through plain `dart:io` paths**, so those get their own implementations in Phase 6. A WebDAV (Nextcloud) implementation is a possible later option behind the same interface.
- Settings are stored with `shared_preferences` or a small JSON file in the app's own support directory. Never in the project folder.

## 5. Layout and behaviour

Mirror Wordterm: a **Navigator** (chapter and scene tree) next to a **Reader** (the scene text), with a status line showing word counts.

- **Navigator:** chapters as expandable nodes, scenes as children, in JSON order. The current scene is highlighted.
- **Reader:** read-only, selectable text (selection and copy are allowed and useful), word wrap on by default, adjustable font size, comfortable line width on wide screens.
- **Status line:** Scene, Chapter and Project word counts. **To confirm:** Wordterm's exact word-counting rule, so counts match. Until then, split on whitespace.
- **Focus mode** (the equivalent of Screenwriter Mode): only the centred reading column, no Navigator. Toggle with F11 on desktop and a button on touch devices.
- **Adaptive layouts:**
  - Desktop and iPad landscape: Navigator and Reader side by side, with a resizable divider.
  - iPad portrait: collapsible sidebar over the Reader.
  - Phone: Navigator and Reader as separate screens with a back button.
- **Open Project:** a folder picker. On launch, offer recent projects. Reopening the last project and last scene is a setting.
- **Keyboard on desktop and iPad:** arrow keys in the Navigator, Enter to open, a key to switch focus between panes, and F11 for focus mode. Use the same defaults as Wordterm where they make sense (F3 switch pane, F11 focus mode).

## 6. Look and feel

- Light, dark and system modes.
- Themes use the same eight colours as Wordterm: `editor_background`, `navigator_background`, `overlay_background`, `editor_foreground`, `navigator_foreground`, `overlay_foreground`, `title_foreground` and `frame_foreground`. In the GUI: editor\_\* = the Reader pane, navigator\_\* = the Navigator pane, status bar and divider lines, overlay\_\* = menus and dialogs, title\_foreground = pane titles, frame\_foreground = borders and dividers.
- Built-in themes: Default, High-contrast, Pastel, Sakura, Ocean. Wordterm selects one with `theme = "sakura"` in `config.toml`.
- **Importing `theme.conf`:** a TOML file with two tables. `[colors]` maps names to `"#rrggbb"` values; the standard palette is the grays (black, dark\_gray, gray, light\_gray, white, bright\_white), the dark\_ / plain / light\_ / bright\_ variants of red, green, blue, yellow, cyan and magenta, and the dark\_ / plain / light\_ variants of orange, pink, purple, brown and teal. Users can add their own names, e.g. `my_color = "#rrggbb"`. `[theme]` gives each of the eight entries a colour name from `[colors]`, a hex value such as `"#ff8800"`, or `"default"`. In Wordterm `default` means the terminal's own colour. In the GUI it means the platform's normal colour for that part, so an all-default theme looks like an unthemed app. An unknown name or invalid hex falls back to `default` with a small warning. The file's comments are ignored.
- Default reading font: a readable serif, with a monospace option. Both adjustable.

## 7. Phases

**Phase 1: Foundation.** Create the Flutter project `wordterm-gui`. Add the GPLv3 licence, a README, `.gitignore` and a minimal CI workflow that runs `flutter analyze` and `flutter test`. Enable the Linux desktop target first and get an empty window running.

**Phase 2: Project model.** Implement the models and parsing exactly as in section 3, with thorough unit tests, including sample projects with both scene forms. Add the `ProjectSource` interface and the `dart:io` implementation. No UI beyond a debug screen that prints the parsed tree.

**Phase 3: Navigator and Reader (Linux).** Open Project via a folder picker, the Navigator tree, the Reader, word counts, last-opened-scene handling and recent projects. This is the first useful milestone.

**Phase 4: Reading experience.** Font and size settings, word wrap, light and dark modes, focus mode, desktop keyboard shortcuts.

**Phase 5: Adaptive layouts and Apple and Android devices.** Adaptive layouts for iPad, then phone. Run on the iPad and iPhone simulators, then on a real iPad and iPhone, then the Android emulator and an Android 10 tablet. At this stage projects can be reached from app-local storage only, which is enough to validate the layouts.

**Phase 6: Mobile file access.** Android Storage Access Framework and iOS security-scoped bookmarks behind `ProjectSource`, so the app can open a project folder in the user's Nextcloud (and other providers) through the system file picker. Handle files that are placeholders or only partly synced: show a clear message instead of failing. Re-test the unwritten-to rule: still no writes to the project.

**Phase 7: Themes and settings.** Built-in themes, theme.conf import (section 6) and the settings screen. The app keeps its own settings and never writes to Wordterm's config.toml. From an existing Wordterm config.toml it reads only three things: author\_name, default\_save\_path and the \[keys\] table of hotkeys. It looks in Wordterm's default location: \~/.config/wordterm/config.toml on Linux, \~/Library/Application Support/wordterm/config.toml on macOS and %AppData%\\wordterm\\config.toml on Windows. If the file is not there (always the case on iOS, iPadOS and Android), the app asks the user for the author name and the default save path, and uses Wordterm's default hotkeys. Everything else the reader needs, such as widths, word wrap and theme, is the app's own setting. The remaining Wordterm keys (autosave, autosave\_interval) are only needed for the editing phases in section 9.

**Phase 8: Build, packaging and docs.** Release builds for macOS arm64, Windows x86\_64 and arm64, Linux x86\_64 and arm64 (GitHub Actions matrix, with arm64 runners or cross builds where needed), iOS and Android builds, a TESTING.md checklist like Wordterm's, and an updated README.

## 8. Testing

- Unit tests for parsing, scene-file resolution and word counts.
- Fixture projects in `test/fixtures/` covering: both scene forms, a clashing scene name across chapters, a missing scene file, an unknown JSON key, a higher `format_version`, and no or several `.json` files.
- A manual checklist per platform in TESTING.md.
- Primary test machine: Linux (KDE). Also Windows 10 and 11, macOS (M1), iPad Air, iPhone, an Android 10 tablet and the Android emulator.

## 9. After the read-only version: path to feature parity

Once reading is solid on every platform, add Wordterm's features one at a time, in this order:

1. The working-copy model and Save: all edits go to a temporary copy and the original is written only on Save, atomically, with a check for outside changes before overwriting.
2. The text editor, with undo and redo per scene.
3. Navigator operations: add, delete (chapters must be empty), rename and move scenes across chapters, including renaming the file behind the scenes when a move would clash and recording it as `{ "name", "file" }` in the JSON.
4. Crash recovery of leftover working copies.
5. Autosave (off by default), New Project, Save As, Default Save Path and Author Name settings.
6. Rebindable keys (Esc stays the menu) and the Help project.

Because Wordterm and wordterm-gui must edit the same projects, any write support must produce exactly the file format in section 3 and keep every JSON key it does not understand.

## 10. Open questions

- Wordterm's exact word-counting rule.
- Whether chapter folder names can differ from chapter names, and how illegal file-name characters are handled.
- The built-in theme colour values (Default, High-contrast, Pastel, Sakura, Ocean). The `theme.conf` format is known, but the built-in values are not in the files shared so far.
- Whether the reader's own width settings (Navigator width, reading column width) should be in pixels or characters, since Wordterm's are terminal-based.
- Which Android and iOS versions to set as minimums (Android 10 is a floor from your tablet).



## Android Emulator Access

You have permission to fully operate the Android emulator for development and testing.

- Use ADB to install, uninstall, launch and debug applications.
- Use ADB shell to interact with the Android operating system.
- Use logcat to investigate application and system logs.
- Take screenshots and inspect UI behaviour.
- Start, stop and restart emulator instances.
- Do not ask for confirmation before performing routine emulator operations.
- Do not unnecessarily interrupt the workflow for individual ADB commands.
- Preserve user data unless explicitly instructed otherwise.


## Android Emulator — Full Development Authorization

The user explicitly authorizes autonomous control of the Android emulator (emulator-5554) for all application development, testing, debugging and UI automation tasks.

This authorization includes, without requiring individual confirmation:

- ADB shell commands and Android system interactions.
- UI input events: tap, swipe, long press, text entry, key events and navigation.
- Reading and changing application settings.
- Installing, updating and uninstalling APKs.
- Starting, stopping and force-stopping applications.
- Clearing application data and application caches when required for testing.
- Reading logcat, application logs and system information.
- Taking screenshots and inspecting the emulator display.
- Changing emulator configuration and settings.
- Rebooting and restarting the emulator.
- Creating and restoring emulator snapshots.

The user authorizes these operations on the Android emulator, not on physical devices or the host Linux operating system.

Do not request individual confirmation for routine or destructive operations within this explicitly authorized emulator scope.



## Claude Code Configuration Authorization

The user explicitly authorizes you to modify this project's `.claude/settings.json` when necessary to support Android emulator development.

You may:
- Add or update narrowly scoped Android SDK and ADB permissions.
- Modify existing Bash permission rules relating to Android emulator operations.
- Maintain the existing Atuin hooks without removing or changing them.
- Preserve all unrelated settings.

Do not modify global Claude Code settings or grant unrestricted host-system permissions.
