# Platform notes

## Linux
```sh
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev libjsoncpp-dev
flutter run -d linux
```
`libsecret` and `libjsoncpp` are needed by the secure-storage plugin (Nextcloud app password). The password is
kept by the desktop's secret service (KDE Wallet, GNOME Keyring); one must be running.

**Icon in the menu and task bar.** The window icon is set from the bundled image, which is enough on X11. On
Wayland (KDE Plasma 6 default) the shell takes it from a desktop entry; install one for your user with
`flutter build linux && linux/packaging/install-desktop-entry.sh`.

## macOS
```sh
flutter run -d macos
```
* The app runs **without the App Sandbox** (`macos/Runner/*.entitlements`). That lets a recent project be reopened
  after a restart without security-scoped bookmarks. A Mac App Store build would need the sandbox plus bookmarks.
* The Nextcloud password goes into the login keychain (`usesDataProtectionKeychain: false`); the default
  "data protection" keychain needs a provisioning profile (error `-34018`).
* Set your team in Xcode (Runner target → Signing & Capabilities) if signing complains.

## Android
```sh
flutter run -d <device>
```
Folders are opened through the system folder picker (Storage Access Framework). The native bridge is
`android/app/src/main/kotlin/.../MainActivity.kt`. Minimum Android 10 (API 29). On Android 10 the picker cannot
select the storage root, only a folder inside it.

## iOS / iPadOS
1. Open `ios/Runner.xcworkspace` in Xcode, select the Runner target → Signing & Capabilities, choose your team
   and change the bundle identifier (`com.example.wordterm_gui`) to a unique one.
2. Switch on Developer Mode on the device and trust your developer profile.
3. `flutter run -d <device name>` (a cable is more reliable than wireless debugging).

Folders are chosen in the Files app and remembered as bookmarks (`ios/Runner/AppDelegate.swift`).

**Limits:** folders of cloud providers that use the File Provider API (Nextcloud, Dropbox, ...) can be *picked*
but not *read as a folder* by another app; iOS only exposes a stub path. Use *Open from Nextcloud…* (WebDAV)
instead. iCloud Drive folders may contain files that are not downloaded yet; keep the project downloaded.

Debug runs print lots of `TUIPredictionViewCell` layout warnings from the system keyboard; they are harmless and
absent in `--release`.

## Windows
The repository has no `windows/` project yet. On a Windows machine with Flutter and Visual Studio
("Desktop development with C++"):

```sh
flutter create --platforms=windows .
python3 tool/make_icons.py        # writes windows/runner/resources/app_icon.ico (needs Pillow)
flutter run -d windows
```

Nothing in the app is Windows-specific: project paths use the platform separator, names are validated for
Windows rules, and the Nextcloud password goes into Credential Manager. It has never been run there, so expect
to fix small things.

## Changing the app id
`com.example.wordterm_gui` is a placeholder: `android/app/build.gradle` (`applicationId`, `namespace`),
the Kotlin package folder, and the bundle identifiers in the Xcode projects.
