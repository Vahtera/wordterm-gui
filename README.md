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

The current Linux milestone opens a project folder read-only, follows the JSON chapter and scene order, and displays scene text with scene, chapter, and project word counts. Missing scene files appear empty with a warning. Recent folders and the last scene are stored in app preferences, never in the project.
