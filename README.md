<p align="center"><img src="assets/icon/app_icon.png" width="128" alt="Wordterm GUI icon"></p>

# Wordterm GUI

A graphical editor for [Wordterm](https://github.com/Vahtera/wordterm) projects. It reads and writes the
same project folders as the terminal app (chapters, nested chapters and scenes as plain `.txt` files plus one
`.json` file), so you can switch between the two at will, on the same files.

Built with Flutter. One code base for Linux, macOS, Windows, Android and iOS/iPadOS.

## Status

| Platform | State |
|---|---|
| Linux (x64) | used daily |
| macOS (Apple silicon) | works |
| Android 10+ | works (tested on a tablet) |
| iPadOS / iOS | works; Nextcloud via the built-in WebDAV connection |
| Linux arm64 | built in CI, not run by the author |
| Windows | not started: no `windows/` project yet ([docs/PLATFORMS.md](docs/PLATFORMS.md#windows)) |
| Web | not started (see [docs/ROADMAP.md](docs/ROADMAP.md)) |

## Features

- Chapters, **nested chapters** and scenes; add, rename, delete, move up/down, indent/outdent.
  All chapters start collapsed.
- A real text editor: undo/redo, live word counts (scene, chapter, project), configurable font, size,
  line spacing and text width. Six fonts are bundled; any installed font can be used by name.
- **Focus mode**: just the text, in a column, with the line you are writing on kept in the vertical middle
  (typewriter scrolling) and no scrollbars.
- **Safe saving.** You edit a local working copy; *Save* writes it back (after asking, like terminal
  Wordterm). If the project changed on disk in the meantime (Nextcloud sync, the terminal app, another
  device), you are asked before anything is overwritten.
- **Crash recovery.** If the app dies with unsaved changes, the next start offers to restore them.
- **Nextcloud over WebDAV** on every platform, using an app password kept in the system keychain.
- Uses Wordterm's own `config.toml` (where there is one) for author name, default folder, theme and key
  bindings. Author name, the default folder for new projects and the key bindings can also be set inside the
  app, which is how it works on phones and tablets.
- Touch friendly: the navigator becomes a drawer on narrow screens, large rows, toolbar buttons for every
  structural action.

## Getting started

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel, Dart 3.5 or newer).

```sh
git clone https://github.com/Vahtera/wordterm-gui
cd wordterm-gui
flutter pub get
flutter run -d linux        # or: macos, windows, or a connected device (flutter devices)
```

Per-platform notes (Linux packages, Xcode signing, Android, iPad) are in
[docs/PLATFORMS.md](docs/PLATFORMS.md).

## Opening a project

| Where the project is | How |
|---|---|
| A normal folder (Linux, macOS, Windows) | *File → Open project…* and pick the project folder |
| A folder on Android | *Open project…* → pick the folder in the system picker |
| "On My iPad" or iCloud Drive | *Open project…* → pick the folder in Files |
| Nextcloud (any platform, and the only way for Nextcloud on iOS) | *File → Open from Nextcloud…* |

A project folder contains exactly one `.json` file; scenes are `.txt` files in folders named after the
chapters. See Wordterm's documentation for the format. Both format versions are understood (version 1:
chapters hold scenes; version 2: chapters may hold chapters). A project is only written as version 2
once you actually nest a chapter, so older Wordterm builds keep working.

Details on Nextcloud: [docs/NEXTCLOUD.md](docs/NEXTCLOUD.md).

**Names.** Scene and chapter *names* are only displayed, so they can contain any printable characters
(`What?`, `"Quotes"`, `Why? Because: reasons`; a chapter name just cannot contain `/`). The file or folder name is
derived by dropping the characters file systems do not allow and stored next to the name (`file` for scenes, `dir`
for chapters). A project that has a chapter with its own `dir` is saved as format version 3; terminal Wordterm
must support that version before it can open such a project. See [docs/FORMAT.md](docs/FORMAT.md).

## Keys

Defaults (the same as Wordterm's; change them in *Settings → Key bindings…* or in `config.toml`):

| | |
|---|---|
| Save | `Ctrl+S` |
| Switch navigator / editor | `Tab` |
| Focus mode | `Ctrl+0` (leave with `Esc`) |
| Help / key list | `Ctrl+H` |
| Quit | `Ctrl+Q` |
| In the navigator: rename | `Ctrl+R` |
| Move up / down | `Ctrl+↑` / `Ctrl+↓` |
| Indent / outdent | `Ctrl+→` / `Ctrl+←` |
| Add scene / add chapter | `Ctrl++` / `Ctrl+Shift++` |
| Delete | `Ctrl+-` or `Del` |

Also: `Ctrl+O` open, `Ctrl+N` new project, `F9` reload from disk. On macOS `Cmd` acts as `Ctrl`.
Bindings changed in the app are stored in the app only; Wordterm's `config.toml` is never modified.

## Versions

`VERSION` holds `x.y.z`. Build with `./build.sh linux` (or `macos`, `apk`, `ios --no-codesign`, ...): you change
`x` and `y` yourself, and every build of changed source raises `z` by one. `VERSION=1.0.0 ./build.sh apk` sets a
version explicitly. Details in [docs/VERSIONING.md](docs/VERSIONING.md).

## Development

```sh
flutter analyze
flutter test                  # settings and config parsing
tool/run_core_tests.sh        # the project/storage logic, plain Dart, fast
```

The core logic (`lib/core`) has no Flutter dependency; its tests run against the projects in
`test/fixtures`, including a fake WebDAV server. More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```
lib/core   project model and operations, working-copy session, storage (folder, WebDAV), workspace state
lib/app    platform glue: key bindings, folder pickers (Android/iOS bridge), Nextcloud account, fonts
lib/ui     screens and dialogs
lib/settings  app settings, Wordterm config.toml and theme parsing
android/ ios/ macos/ linux/   native projects (the Android and iOS folder bridges live here)
tool/      test runner and the core test suites
docs/      architecture, platforms, Nextcloud, roadmap
```

## License

GNU General Public License v3.0, see [LICENSE](LICENSE).

The bundled fonts (Literata, Lora, EB Garamond, Atkinson Hyperlegible, Courier Prime, JetBrains Mono) are
licensed under the SIL Open Font License 1.1; see [assets/fonts/README.md](assets/fonts/README.md).

## Import and export (desktop)

**File > Import** makes a new project from a Markdown file (`#` project, `##` chapter, `###` scene) or an ePub
without DRM. **File > Export** writes the project, or the selected chapter, as Markdown or ePub. Both follow
terminal Wordterm. The ePub language comes from `language` in Wordterm's `config.toml` (default `en`).
Scrivener import is only in the terminal app.
