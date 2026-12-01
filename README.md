# wordterm-gui

A read-only graphical companion for Wordterm projects, built with Flutter.

## Development

Install the Flutter SDK and the platform prerequisites listed in the [Flutter Linux setup guide](https://docs.flutter.dev/platform-integration/linux/install-linux). Then fetch dependencies and run the app:

```sh
flutter pub get
flutter run -d linux
```

Run the checks with:

```sh
flutter analyze
flutter test
```

The Linux release opens project folders read-only, follows JSON chapter and scene order, and displays selectable scene text with scene, chapter, and project word counts. Missing scene files appear empty with a warning. Desktop has a resizable Navigator/Reader split, arrow/Enter navigation, configurable Wordterm F3/F11 bindings, and focus mode. Reader preferences include serif/monospace type, text size, wrapping, light/dark/system appearance, Wordterm's built-in themes, and optional reopening of the last project. Import a `theme.conf` from Reading preferences.

Linux release artifacts for x86_64 and arm64 are produced by GitHub Actions. The app reads only `author_name`, `default_save_path`, `theme`, its `[themes]` overrides, and `[keys]` from Linux Wordterm config; it can also import the adjacent Wordterm `theme.conf`. See [TESTING.md](TESTING.md) for the manual Linux checklist. Recent folders, last scene, layout width, theme, and reader preferences are stored in app settings; the app never writes to the project folder or Wordterm's `config.toml`/`theme.conf`.
