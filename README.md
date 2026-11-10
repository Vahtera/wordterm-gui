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

The current milestone opens a project folder read-only, follows the JSON chapter and scene order, and displays scene text with scene, chapter, and project word counts. Missing scene files appear empty with a warning. Wide layouts show the Navigator and Reader side by side, portrait tablets open the Navigator in a drawer, and phones use separate Navigator and Reader screens. Recent folders, the last scene, theme mode, and reader preferences are stored in app settings, never in the project. Reader preferences include serif/monospace type, text size, word wrap, and focus mode (F11); F3 switches keyboard focus between panes.
