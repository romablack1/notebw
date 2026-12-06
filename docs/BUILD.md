# Building NoteBW

## Requirements

- Flutter **3.50.1** (use the version pinned in the CI workflow).
- Git.
- Linux: CMake, Ninja, Clang, pkg-config, GTK 3 development packages, and libsecret development files.
- Windows: Windows 10/11 and Visual Studio 2022 with the **Desktop development with C++** workload.
- Android: Android SDK, Android SDK Platform and Build Tools, and JDK 17.

## Get the source

```bash
git clone https://github.com/romablack1/notebw.git
cd notebw
flutter pub get
flutter test
```

## Linux x86_64

On Ubuntu/Debian:

```bash
sudo apt-get update
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev
flutter build linux --release
```

The runnable bundle is located at `build/linux/x64/release/bundle/`. The executable is `notebw`. Keep the entire bundle directory when packaging the application.

On Arch Linux or CachyOS, install the equivalent packages with pacman, then run the same Flutter commands.

## Windows x86_64

Build on a Windows host with Visual Studio 2022 C++ build tools:

```powershell
flutter pub get
flutter test
flutter build windows --release
```

The distributable folder is `build/windows/x64/runner/Release/`. Package the complete folder, not only `notebw.exe`.

## Android

Install Android SDK Platform, Build Tools, command-line tools, and JDK 17:

```bash
flutter pub get
flutter test
flutter build apk --release
```

APK output: `build/app/outputs/flutter-apk/app-release.apk`.

For Google Play distribution, configure a private release keystore and build an Android App Bundle with `flutter build appbundle --release`. Never commit keystores or signing passwords to Git.

## Tests, formatting, and analysis

```bash
dart format lib test
flutter test
flutter analyze
```

Run the tests and a release build for each target before publishing a version. Test backup and restore with a separate sample database.

## GitHub Actions

The workflow at `.github/workflows/build-release.yml` builds Linux x86_64, Windows x86_64, and Android APK packages when a version tag matching `v*` is pushed. Pull requests and manual workflow runs also execute the build jobs.

A successful tag build publishes a GitHub Release with all three packages. Non-release pull request or manual workflow artifacts are available under **Actions → workflow run → Artifacts**.

For the current project version, create and push a tag such as:

```bash
git tag -a "v2.2.19+54" -m "NoteBW 2.2.19+54"
git push origin "v2.2.19+54"
```
