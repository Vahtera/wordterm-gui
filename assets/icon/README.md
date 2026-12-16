# App icon

`source/wordterm-gui.png` is the master picture (1254 × 1254). Everything else is generated from it:

```sh
pip install pillow
python3 tool/make_icons.py            # or: python3 tool/make_icons.py path/to/other.png
```

| Output | Used for |
|---|---|
| `app_icon.png` (512 px, transparent corners) | the icon inside the app (welcome screen, About) and the Linux window icon |
| `android/app/src/main/res/mipmap-*` | Android launcher icon (adaptive: blurred background + icon, plus legacy) |
| `ios/Runner/Assets.xcassets/AppIcon.appiconset` | iOS / iPadOS (all sizes, opaque; the system rounds the corners) |
| `macos/Runner/Assets.xcassets/AppIcon.appiconset` | macOS (rounded, with the usual margin) |
| `linux/packaging/icons` | desktop entry (`linux/packaging/install-desktop-entry.sh`) |

The master may have a black or transparent background outside its rounded corners; the script cuts that out.
There is no `windows/` project yet; once there is (`flutter create --platforms=windows .`), an `.ico`
(16–256 px) made from `app_icon.png` goes to `windows/runner/resources/app_icon.ico`.
