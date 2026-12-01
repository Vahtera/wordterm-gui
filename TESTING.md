# Linux Testing Checklist

Run `flutter test`, `flutter analyze`, and `flutter build linux --release` before manual checks.

## Project loading

- [ ] Open a project folder containing exactly one `.json` file.
- [ ] Confirm chapters and scenes follow JSON order, including a `{ "name", "file" }` scene mapping.
- [ ] Confirm duplicate scene names in different chapters remain distinct.
- [ ] Confirm zero or multiple root `.json` files show a clear error.
- [ ] Confirm unknown JSON keys are ignored and a higher format version shows a warning.
- [ ] Confirm a missing listed scene opens as empty with a warning.
- [ ] Confirm a stale `last_opened_scene` falls back to the first scene.

## Reading and navigation

- [ ] Select and copy text containing `Ä Ö å ö` and other Unicode characters.
- [ ] Check scene, chapter, and project counts against whitespace-separated text, including Unicode whitespace.
- [ ] Change typeface, font size, wrapping, and appearance; restart and confirm preferences persist.
- [ ] Change the Navigator width and restart; confirm the width persists.
- [ ] Enable “Reopen last project on launch,” restart, and confirm the last project and scene reopen.
- [ ] Use Up/Down, Left/Right, Enter, and F3 in the Navigator.
- [ ] Enter and exit focus mode with F11 and its touch/UI control.
- [ ] Check the desktop divider can be resized and remains within its width bounds.

## Themes and config

- [ ] Check Default, High-contrast, Pastel, Sakura, and Ocean in light and dark appearance modes.
- [ ] Import a valid `theme.conf` with named colors, custom colors, hex colors, and `default` entries.
- [ ] Confirm invalid color entries fall back with a warning.
- [ ] Confirm Linux Wordterm `config.toml` values for `author_name`, `default_save_path`, `[keys]`, and theme are read.
- [ ] Confirm a neighboring Wordterm `theme.conf` is read when Wordterm selects `theme = "user"`.

## Read-only guarantee

- [ ] Record the project folder's files and modification times before opening it.
- [ ] Open scenes, change settings, import a theme, and close/reopen the project.
- [ ] Confirm no project file, directory, lock, temporary, or last-opened data was added or changed.
- [ ] Confirm app settings are stored outside the project folder.

## Android 10 emulator

- [ ] Install and launch the app on Android 10 (API 29) or newer.
- [ ] Choose a folder through the Storage Access Framework and read a project from app-accessible or cloud-backed storage in JSON order.
- [ ] Reopen the project after restarting the app and confirm persisted tree access remains available.
- [ ] Rotate between portrait and landscape; confirm the Navigator and Reader adapt without overflow.
- [ ] Open the Navigator drawer, switch scenes, and use the Reader back button.
- [ ] Change text size, typeface, theme, and wrapping; restart and confirm preferences persist.
- [ ] Confirm missing scene files show an empty scene with a warning.
- [ ] Confirm opening and reading a project creates or changes no files inside it.