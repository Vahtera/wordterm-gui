# Versioning

The version is `x.y.z`, kept in the file `VERSION` at the top of the repository.

* **You** edit `x` and `y` when you decide it is time (a new feature set, a release).
* **The build** raises `z` by one every time it builds source that differs from the previous build, and keeps
  the version when you build the same source again.

```sh
./build.sh linux                  # flutter build linux, with the version applied
./build.sh apk
./build.sh appbundle
./build.sh macos
./build.sh ios --no-codesign
VERSION=1.0.0 ./build.sh apk      # exactly this version; it is also written to VERSION
./build.sh run -d linux           # other flutter commands are passed through, the version is not touched
```

What the script does, in order:

1. Reads `VERSION` and `.version-built` (the version of the last build and a fingerprint of the source).
2. Decides the version: first build, or `x.y` edited in `VERSION` → as written; same source → same version;
   changed source → `z + 1` (if you raised `z` yourself, it continues from the higher number).
3. Writes it to `pubspec.yaml` (`version: x.y.z+N`), to `lib/app/version.dart` (the About dialog) and passes it
   to `flutter build` as `--build-name` / `--build-number`.
4. After a successful build, saves it in `VERSION` and `.version-built`. A failed build does not use up a number.

`N`, the build number (Android versionCode, iOS build number), is `x * 1000000 + y * 1000 + z`, so it always rises
when the version does. `y` and `z` must stay below 1000.

The fingerprint covers `lib/`, `assets/`, the platform folders and `pubspec.yaml` (without its version line), and
leaves out generated and local files (`build/`, `Pods/`, `local.properties`, the version files). Commit `VERSION`,
`.version-built`, `pubspec.yaml` and `lib/app/version.dart` with the build, so every machine continues from the
same number. `build.sh` is a bash script: use WSL or Git Bash on Windows (there is no Windows project yet).

A plain `flutter run` does not change the version; the app then shows the version of the last `./build.sh`.

## Releases from CI

`.github/workflows/ci-and-release.yml` builds Linux (x86_64 and arm64: tarball, .deb, AppImage) and Android for
every pull request, and for every pushed tag `vX.Y.Z` it also publishes a GitHub release. In a tag build the version
comes from the tag, not from `VERSION`: the first step runs `VERSION=X.Y.Z DRY_RUN=1 ./build.sh linux`, which writes
the version into `pubspec.yaml` and `lib/app/version.dart` (in the CI checkout only) before the real build, so the
packages, the APK and the About dialog all show X.Y.Z. The tag must be exactly `v` + three numbers.
Make the tag match the `VERSION` you built locally: `git tag v$(cat VERSION) && git push origin v$(cat VERSION)`.
