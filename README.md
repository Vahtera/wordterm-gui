# wordterm-gui

A read-only graphical companion for Wordterm projects, built with Flutter.

## Development

Install the Flutter SDK and the platform prerequisites listed in the [Flutter Linux setup guide](https://docs.flutter.dev/platform-integration/linux/install-linux). Then enable Linux desktop support and run the app:

```sh
flutter config --enable-linux-desktop
flutter create --platforms=linux .
flutter pub get
flutter run -d linux
```

Run the checks with:

```sh
flutter analyze
flutter test
```

The app is read-only by design. Project loading and the reader will be added in later phases.
